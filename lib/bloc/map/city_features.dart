import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:steriaf/bloc/house/house.dart';

class CityFeature {
  const CityFeature({
    required this.id,
    required this.name,
    required this.source,
    required this.hasInfo,
    required this.rings,
    this.point,
    this.address = '',
  });

  final String id, name, address, source;
  final bool hasInfo;
  // Multipolygon parts, each with outer ring followed by any holes.
  final List<List<List<LatLng>>> rings;
  final LatLng? point;

  static LatLng _point(dynamic raw) {
    final items = raw as List;
    final lon = (items[0] as num).toDouble();
    final lat = (items[1] as num).toDouble();
    if (!lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180) {
      throw const FormatException('invalid coordinate');
    }
    return LatLng(lat, lon);
  }

  factory CityFeature.fromJson(Map<String, dynamic> json) {
    final geometry = json['geometry'] as Map;
    final props = json['properties'] as Map;
    final coords = geometry['coordinates'] as List;
    List<List<LatLng>> polygon(dynamic part) {
      final rings = [
        for (final ring in part as List)
          [for (final point in ring as List) _point(point)],
      ];
      if (rings.isEmpty || rings.any((ring) => ring.length < 4)) {
        throw const FormatException('invalid polygon');
      }
      return rings;
    }

    final type = geometry['type'];
    if (!['Point', 'Polygon', 'MultiPolygon'].contains(type)) {
      throw const FormatException('unsupported geometry');
    }
    return CityFeature(
      id: json['id'].toString(),
      name: props['name'] as String? ?? '',
      address: props['address'] as String? ?? '',
      source: props['source'] as String? ?? '',
      hasInfo: props['has_info'] == true,
      point: type == 'Point' ? _point(coords) : null,
      rings: switch (type) {
        'Polygon' => [polygon(coords)],
        'MultiPolygon' => [for (final part in coords) polygon(part)],
        _ => [],
      },
    );
  }
}

class FeaturePage {
  const FeaturePage(this.features, this.truncated);
  final List<CityFeature> features;
  final bool truncated;
}

class FeatureDetail {
  const FeatureDetail(this.json);
  final Map<String, dynamic> json;
  String get status => json['status'] as String? ?? 'failed';
  String get name => json['name'] as String? ?? '';
  String get address => json['address'] as String? ?? '';
  String get reason => json['reason'] as String? ?? '';
  HouseData? get house => switch (json['house']) {
    final Map<String, dynamic> data => HouseData.fromJson(
      data,
      cityId: json['city'] as String? ?? 'spb',
    ),
    _ => null,
  };
  List<Map<String, dynamic>> get sources => [
    for (final value in json['sources'] as List? ?? [])
      if (value is Map<String, dynamic>) value,
  ];
}

class CityFeatureRepository {
  Uri _uri(String path, Map<String, String> query) =>
      Uri.parse(HouseRepository.baseUrl)
          .resolve(path)
          .replace(queryParameters: query);

  Future<FeaturePage> features(
    String city,
    List<double> bounds,
    int zoom,
  ) async {
    final response = await http
        .get(
          _uri('/v1/map/features', {
            'city': city,
            'bbox': bounds.map((it) => it.toStringAsFixed(5)).join(','),
            'zoom': '$zoom',
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) throw StateError('map unavailable');
    final jsonValue = json.decode(utf8.decode(response.bodyBytes)) as Map;
    final features = <CityFeature>[];
    for (final element in jsonValue['features'] as List) {
      try {
        features.add(CityFeature.fromJson(element as Map<String, dynamic>));
        if (features.length >= 500) break;
      } catch (_) {
        // An invalid geometry must not hide all the other features.
      }
    }
    return FeaturePage(
      features,
      jsonValue['truncated'] == true || features.length >= 500,
    );
  }

  Future<FeatureDetail> detail(
    String city,
    String id, {
    String? session,
  }) async {
    final path = '/v1/feature/${Uri.encodeComponent(id)}';
    final uri = _uri(session == null ? path : '$path/research', {'city': city});
    final response =
        await (session == null
                ? http.get(uri)
                : http.post(uri, headers: {'Authorization': 'Bearer $session'}))
            .timeout(const Duration(seconds: 15));
    if (![200, 202, 404].contains(response.statusCode)) {
      throw StateError('feature unavailable');
    }
    final data =
        json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (data['city'] != city || data['id'] != id) {
      throw const FormatException('feature identity mismatch');
    }
    return FeatureDetail(data);
  }
}
