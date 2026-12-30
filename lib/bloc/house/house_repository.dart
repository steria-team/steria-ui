import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'house_data.dart';

class HouseRepository {
  /// For a local backend, run with
  /// `--dart-define=STERIA_API_URL=http://127.0.0.1:5000`.
  static const String baseUrl = String.fromEnvironment(
    'STERIA_API_URL',
    defaultValue: 'https://steria-production.up.railway.app',
  );

  Future<HouseData> search(String address) async {
    // Backend route: GET /v1/house?address=<address> (query param, not path).
    final uri = Uri.parse('$baseUrl/v1/house?address=${Uri.encodeQueryComponent(address.trim())}');
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('house not found');
    }
    // 200 response is a flat JSON object of columns (not wrapped in "message").
    return HouseData.fromJson(json.decode(res.body) as Map<String, dynamic>);
  }

  /// The drawing at [path]. The first request makes the backend draw it.
  Future<IllustrationAnswer> illustration(String path) async {
    final uri = Uri.parse(baseUrl).resolve(path);
    final res = await http.get(uri).timeout(const Duration(seconds: 20));
    return switch (res.statusCode) {
      200 => IllustrationAnswer(IllustrationStatus.ready, res.bodyBytes),
      202 => const IllustrationAnswer(IllustrationStatus.drawing),
      404 => const IllustrationAnswer(IllustrationStatus.unknown),
      429 => const IllustrationAnswer(IllustrationStatus.limited),
      _ => const IllustrationAnswer(IllustrationStatus.failed),
    };
  }

  Future<HouseSurroundings> surroundings(HouseData house) async {
    final uri = Uri.parse('$baseUrl/v1/house/nearby').replace(
      queryParameters: {
        'address': house.fullAddress,
        // Several buildings can share an address.
        if ((house.lat, house.lon) case (final lat?, final lon?)) ...{
          'lat': '$lat',
          'lon': '$lon',
        },
      },
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('no buildings nearby: ${res.statusCode}');
    }
    final body = json.decode(res.body) as Map<String, dynamic>;
    return HouseSurroundings(
      house: HouseData.fromJson(body['house'] as Map<String, dynamic>),
      nearby: [
        for (final item
            in (body['nearby'] as List).cast<Map<String, dynamic>>())
          NearbyHouse(
            house: HouseData.fromJson(item),
            distance: item['distance_m'] as int,
          ),
      ],
    );
  }
}
