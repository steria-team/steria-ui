import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:steriaf/api/owner_http.dart' as http;
import 'package:steriaf/bloc/house/house_repository.dart';

typedef _Json = Map<String, dynamic>;
String _s(Object? v) => v is String ? v.trim() : '';
double _d(Object? v) => v is num && v.isFinite ? v.toDouble() : 0;
// An absent axis cannot be substituted with a real point on the equator.
double _coordinate(Object? v) => v is num ? v.toDouble() : double.nan;
String _https(Object? v) {
  final u = Uri.tryParse(_s(v));
  return u != null &&
          u.scheme == 'https' &&
          u.host.isNotEmpty &&
          u.userInfo.isEmpty
      ? u.toString()
      : '';
}

List<T> _list<T>(dynamic raw, T Function(_Json) parse) => [
  for (final item in raw is List ? raw : [raw])
    if (item is _Json) parse(item),
];

/// Wall clock in Thailand, independent of the user's device time zone.
DateTime? birdDate(Object? raw) {
  final s = _s(raw);
  if (s.isEmpty) return null;
  final absolute = s.endsWith('Z') || RegExp(r'[+-]\d\d:?\d\d$').hasMatch(s);
  final date = DateTime.tryParse(
    absolute
        ? s
        : s.length == 10
        ? '${s}T00:00:00+07:00'
        : '$s+07:00',
  );
  return date?.toUtc().add(const Duration(hours: 7));
}

DateTime get birdToday => DateTime.now().toUtc().add(const Duration(hours: 7));

class BirdMedia {
  const BirdMedia({
    this.url = '',
    this.thumbnailUrl = '',
    this.author = '',
    this.license = '',
    this.licenseUrl = '',
    this.source = '',
    this.sourceUrl = '',
    this.type = '',
    this.duration = 0,
    this.quality = '',
  });
  final String url,
      thumbnailUrl,
      author,
      license,
      licenseUrl,
      source,
      sourceUrl,
      type,
      quality;
  final int duration;
  factory BirdMedia.fromJson(_Json j) => BirdMedia(
    url: _https(j['url']),
    thumbnailUrl: _https(j['thumbnail_url']),
    author: _s(j['author']),
    license: _s(j['license']),
    licenseUrl: _https(j['license_url']),
    source: _s(j['source']),
    sourceUrl: _https(j['source_url']),
    type: _s(j['type']),
    quality: _s(j['quality']),
    duration: _d(j['duration']).toInt(),
  );
  static final _ccLicense = RegExp(
    r'^CC(?:0| BY(?:-NC)?(?:-ND|-SA)?(?: [1-4]\.[05])?)$',
  );
  bool get credited =>
      url.isNotEmpty &&
      author.isNotEmpty &&
      _ccLicense.hasMatch(license) &&
      source.isNotEmpty &&
      sourceUrl.isNotEmpty &&
      licenseUrl.isNotEmpty;
  String get preview => thumbnailUrl.isEmpty ? url : thumbnailUrl;
}

class BirdSpecies {
  const BirdSpecies({
    required this.code,
    required this.name,
    this.nameSource = '',
    this.scientific = '',
    this.english = '',
    this.family = '',
    this.order = '',
    this.frequency = 0,
    this.lastSeen,
    this.location = '',
    this.hasAudio = false,
    this.iconUrl = '',
    this.photos = const [],
    this.recordings = const [],
  });
  final String code,
      name,
      nameSource,
      scientific,
      english,
      family,
      order,
      location,
      iconUrl;
  final int frequency;
  final bool hasAudio;
  final DateTime? lastSeen;
  final List<BirdMedia> photos, recordings;
  bool get translated => nameSource != 'en' && nameSource != 'scientific';
  static String _norm(String v) => v.trim().toLowerCase().replaceAll('ё', 'е');
  bool matches(String query) =>
      [name, english, scientific].any((v) => _norm(v).contains(_norm(query)));
  factory BirdSpecies.fromJson(_Json j) {
    List<BirdMedia> media(String key) => _list(
      j[key],
      BirdMedia.fromJson,
    ).where((v) => v.credited).take(5).toList();
    final audio = media('recordings');
    return BirdSpecies(
      code: _s(j['code']),
      name: _s(j['name']),
      nameSource: _s(j['name_source']),
      scientific: _s(j['scientific']),
      english: _s(j['english']),
      family: _s(j['family']),
      order: _s(j['order']),
      frequency: _d(j['frequency']).toInt(),
      lastSeen: birdDate(j['last_seen']),
      location: _s(j['location']),
      hasAudio: j['has_audio'] == true || audio.isNotEmpty,
      iconUrl: _https(j['icon_url']),
      photos: media('photos'),
      recordings: audio,
    );
  }
}

class BirdRegion {
  const BirdRegion({required this.code, required this.name});
  final String code, name;
  factory BirdRegion.fromJson(_Json j) =>
      BirdRegion(code: _s(j['code']), name: _s(j['name']));
}

class BirdPlace {
  const BirdPlace({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    this.region = '',
    this.speciesCount = 0,
    this.lastSeen,
    this.distanceKm = 0,
    this.topSpecies = '',
  });
  final String id, name, region, topSpecies;
  final double lat, lng, distanceKm;
  final DateTime? lastSeen;
  final int speciesCount;
  factory BirdPlace.fromJson(_Json j) => BirdPlace(
    id: _s(j['id']),
    name: _s(j['name']),
    lat: _coordinate(j['lat']),
    lng: _coordinate(j['lng']),
    region: _s(j['region']),
    speciesCount: _d(j['species_count']).toInt(),
    lastSeen: birdDate(j['last_seen']),
    distanceKm: _d(j['distance_km']),
    topSpecies: _s(j['top_species']),
  );
}

class BirdObservation {
  const BirdObservation({
    required this.code,
    required this.lat,
    required this.lng,
    this.locationId = '',
    this.location = '',
    this.observedAt,
    this.count = 0,
    this.notable = false,
    this.valid = false,
  });
  final String code, locationId, location;
  final double lat, lng;
  final DateTime? observedAt;
  final int count;
  final bool notable, valid;
  factory BirdObservation.fromJson(_Json j) => BirdObservation(
    code: _s(j['code']),
    locationId: _s(j['location_id']),
    location: _s(j['location']),
    lat: _coordinate(j['lat']),
    lng: _coordinate(j['lng']),
    observedAt: birdDate(j['observed_at']),
    count: _d(j['count']).toInt(),
    notable: j['notable'] == true,
    valid: j['valid'] == true,
  );
}

class BirdData {
  const BirdData({
    this.species = const [],
    this.hotspots = const [],
    this.observations = const [],
    this.stale = false,
    this.updatedAt,
  });
  final List<BirdSpecies> species;
  final List<BirdPlace> hotspots;
  final List<BirdObservation> observations;
  final bool stale;
  final DateTime? updatedAt;
  factory BirdData.fromJson(_Json j) => BirdData(
    species: _list(
      j['species'],
      BirdSpecies.fromJson,
    ).where((v) => v.code.isNotEmpty && v.name.isNotEmpty).toList(),
    hotspots: _list(j['hotspots'] ?? j['hotspot'], BirdPlace.fromJson)
        .where(
          (v) =>
              v.id.isNotEmpty &&
              v.lat.abs() <= 90 &&
              v.lng.abs() <= 180 &&
              (v.lat != 0 || v.lng != 0),
        )
        .toList(),
    observations: _list(j['observations'], BirdObservation.fromJson)
        .where(
          (v) =>
              v.code.isNotEmpty &&
              v.lat.abs() <= 90 &&
              v.lng.abs() <= 180 &&
              (v.lat != 0 || v.lng != 0),
        )
        .toList(),
    stale: j['stale'] == true,
    updatedAt: birdDate(j['updated_at']),
  );
}

class BirdSettings {
  const BirdSettings({
    this.available = false,
    this.enabled = false,
    this.audio = false,
  });
  final bool available, enabled, audio;
  factory BirdSettings.fromJson(_Json j) => BirdSettings(
    available: j['available'] == true,
    enabled: j['available'] == true && j['enabled'] == true,
    audio: j['audio'] == true,
  );
}

class BirdApi {
  static final enabledChanges = ValueNotifier<bool?>(null);
  static int _writes = 0;
  static String _id(String value) {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(value))
      throw const FormatException('Invalid bird ID');
    return value;
  }

  Future<_Json> _request(
    String path, {
    Map<String, String>? query,
    bool? set,
  }) async {
    final epoch = http.accessEpoch;
    final url = Uri.parse(HouseRepository.baseUrl)
        .resolve('/v1/birds/$path')
        .replace(queryParameters: query);
    final response =
        await (set == null
                ? http.get(url)
                : http.post(
                    url,
                    headers: {'Content-Type': 'application/json'},
                    body: jsonEncode({'enabled': set}),
                  ))
            .timeout(const Duration(seconds: 20));
    if (!http.accessEpochIsCurrent(epoch)) throw StateError('Session expired');
    if (response.statusCode == 404 && path == 'settings' && set == null)
      return {};
    if (response.statusCode != 200)
      throw StateError('Birds: HTTP ${response.statusCode}');
    return jsonDecode(utf8.decode(response.bodyBytes)) as _Json;
  }

  Future<BirdSettings> settings() async {
    final version = _writes;
    final result = BirdSettings.fromJson(await _request('settings'));
    if (version != _writes)
      return BirdSettings(
        available: result.available,
        enabled: enabledChanges.value ?? false,
        audio: result.audio,
      );
    return result;
  }

  Future<BirdSettings> setEnabled(bool value) async {
    final version = ++_writes;
    final result = BirdSettings.fromJson(
      await _request('settings', set: value),
    );
    if (version == _writes) {
      _writes++;
      enabledChanges.value = result.enabled;
    }
    return result;
  }

  Future<List<_Json>> stats(int days) async => _list(
    (await _request('stats', query: {'days': '$days'}))['stats'],
    (j) => j,
  );
  Future<List<BirdRegion>> regions() async =>
      _list((await _request('regions'))['regions'], BirdRegion.fromJson);
  Future<BirdData> _data(String path, [Map<String, String>? q]) async =>
      BirdData.fromJson(await _request(path, query: q));
  Future<BirdData> species(String region) =>
      _data('species', {'region': region});
  Future<BirdData> hotspots(String region) =>
      _data('hotspots', {'region': region});
  Future<BirdData> observations(String region, {bool notable = false}) =>
      _data('observations', {'region': region, if (notable) 'notable': 'true'});
  Future<BirdData> nearby(double lat, double lng, int radius) =>
      _data('hotspots', {'lat': '$lat', 'lng': '$lng', 'radius': '$radius'});
  Future<BirdData> detail(String code, String region) async {
    final d = await _data('species/${_id(code)}', {'region': region});
    if (d.species.length != 1 || d.species.single.code != code)
      throw const FormatException('Wrong bird');
    return d;
  }

  Future<BirdData> place(String id) async {
    final d = await _data('hotspots/${_id(id)}');
    if (d.hotspots.length != 1 || d.hotspots.single.id != id)
      throw const FormatException('Wrong place');
    return d;
  }
}
