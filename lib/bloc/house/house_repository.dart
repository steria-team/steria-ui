import 'dart:async';
import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;

import 'house_data.dart';
import '../city/city_identity.dart';
import 'my_drawing.dart';

class HouseRepository {
  /// For a local backend, run with
  /// `--dart-define=STERIA_API_URL=http://127.0.0.1:5000`.
  static const String baseUrl = String.fromEnvironment(
    'STERIA_API_URL',
    defaultValue: 'https://steria-production.up.railway.app',
  );

  Future<HouseData> search(String address, {String city = 'spb'}) async {
    // Backend route: GET /v1/house?address=<address> (query param, not path).
    final uri = Uri.parse(
      '$baseUrl/v1/house?address=${Uri.encodeQueryComponent(address.trim())}${city == 'spb' ? '' : '&city=${Uri.encodeQueryComponent(city)}'}',
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('house not found');
    }
    // 200 response is a flat JSON object of columns (not wrapped in "message").
    final data =
        json.decode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    if (city != 'spb' &&
        (data['city_id'] != city ||
            !CityIdentity.acceptsFeature(city, data['feature_id']))) {
      throw const FormatException('unverified city result');
    }
    return HouseData.fromJson(data, cityId: city);
  }

  /// The drawing at [path], if there is one. Never starts a new one.
  Future<IllustrationAnswer> illustration(String path) =>
      _illustration(path, http.get);

  /// Called only by a visible create action, never by a view or a poll.
  /// The explicit intent header also lets the server reject old clients.
  Future<IllustrationAnswer> startIllustration(
    String path, {
    String? session,
  }) async {
    final uri = Uri.tryParse(path);
    if (uri == null ||
        uri.hasScheme ||
        uri.hasAuthority ||
        uri.hasFragment ||
        !RegExp(r'^/v1/illustration/[a-zA-Z0-9_-]+(?:/(?:beta|approximate))?$')
            .hasMatch(uri.path) ||
        uri.queryParameters.keys.any(
          (key) => !['v', 'city', 'feature_id'].contains(key),
        ) ||
        uri.queryParametersAll.values.any((values) => values.length != 1)) {
      return const IllustrationAnswer(IllustrationStatus.failed);
    }
    return _illustration(
      path,
      (uri) => http.post(
        uri,
        headers: {
          'X-Steria-Intent': 'explicit-search',
          if (session != null) 'Authorization': 'Bearer $session',
        },
      ),
    );
  }

  Future<IllustrationAnswer> _illustration(
    String path,
    Future<http.Response> Function(Uri uri) send,
  ) async {
    final res = await send(Uri.parse(baseUrl).resolve(path))
        .timeout(const Duration(seconds: 20));
    return switch (res.statusCode) {
      200 => IllustrationAnswer(
        IllustrationStatus.ready,
        picture: res.bodyBytes,
      ),
      202 => IllustrationAnswer(
        IllustrationStatus.drawing,
        stage:
            IllustrationStage.values.asNameMap()[(json.decode(res.body)
                as Map<String, dynamic>)['stage']] ??
            IllustrationStage.queued,
      ),
      204 => const IllustrationAnswer(IllustrationStatus.absent),
      404 => IllustrationAnswer(
        _photoDisplayOnly(res)
            ? IllustrationStatus.displayOnly
            : IllustrationStatus.unknown,
      ),
      401 => const IllustrationAnswer(IllustrationStatus.signIn),
      428 => const IllustrationAnswer(IllustrationStatus.intentRequired),
      429 => IllustrationAnswer(_illustrationLimit(res)),
      _ => const IllustrationAnswer(IllustrationStatus.failed),
    };
  }

  IllustrationStatus _illustrationLimit(http.Response response) {
    try {
      final body = json.decode(utf8.decode(response.bodyBytes));
      if (body is Map) {
        if (body['reason'] == 'night_experiment_active' ||
            body['request_reason'] == 'night_experiment_active') {
          return IllustrationStatus.nightPaused;
        }
        if (body['limit'] == 'visitor')
          return IllustrationStatus.visitorLimited;
      }
    } catch (_) {}
    return IllustrationStatus.limited;
  }

  bool _photoDisplayOnly(http.Response response) {
    try {
      final body = json.decode(utf8.decode(response.bodyBytes));
      return body is Map && body['reason'] == 'photo_display_only';
    } catch (_) {
      return false;
    }
  }

  /// The drawings that the visitor has asked for, the newest first. Null when
  /// the [session] has ended.
  Future<List<MyDrawing>?> myDrawings(String session) async {
    final res = await http
        .get(
          Uri.parse('$baseUrl/v1/illustrations/mine'),
          headers: {'Authorization': 'Bearer $session'},
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 401) return null;
    if (res.statusCode != 200) {
      throw Exception('no drawings: ${res.statusCode}');
    }
    final body = json.decode(res.body) as Map<String, dynamic>;
    final drawings = <MyDrawing>[];
    for (final item in body['drawings'] as List) {
      try {
        drawings.add(MyDrawing.fromJson(item as Map<String, dynamic>));
      } catch (_) {
        // Never let a malformed or cross-city drawing poison the history.
      }
    }
    return drawings;
  }

  /// How the finished drawing at [path] was made.
  Future<IllustrationStory> illustrationStory(String path) async {
    final uri = Uri.parse(baseUrl).resolve(path);
    final res = await http
        .get(uri.replace(path: '${uri.path}/story'))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('no story: ${res.statusCode}');
    }
    return IllustrationStory.fromJson(
      json.decode(res.body) as Map<String, dynamic>,
    );
  }

  /// Read-only: initial card, re-open and polling never create work.
  Future<(PurposeStatus, HousePurpose?)> purpose(String path) =>
      _purpose(path, http.get);

  /// Called only by the explicit user action; never use for a status read.
  Future<(PurposeStatus, HousePurpose?)> startPurpose(
    String path, {
    required String session,
  }) => _purpose(
    path,
    (uri) => http.post(
      uri,
      headers: {
        'Authorization': 'Bearer $session',
        'X-Steria-Intent': 'explicit-search',
      },
    ),
  );

  Future<(PurposeStatus, HousePurpose?)> _purpose(
    String path,
    Future<http.Response> Function(Uri) send,
  ) async {
    // Only the exact same-origin legacy purpose path may receive the session.
    if (!RegExp(r'^/v1/purpose/[A-Za-z0-9_-]+$').hasMatch(path)) {
      throw const FormatException('invalid legacy purpose path');
    }
    final uri = Uri.parse(baseUrl).resolve(path);
    final res = await send(uri).timeout(const Duration(seconds: 10));
    final reason = _legacyIntentReason(res);
    return switch (res.statusCode) {
      200 => (
        PurposeStatus.ready,
        HousePurpose.fromJson(json.decode(res.body) as Map<String, dynamic>),
      ),
      202 => (PurposeStatus.searching, null),
      204 => (PurposeStatus.absent, null),
      401 => (PurposeStatus.signIn, null),
      428 => (PurposeStatus.intentRequired, null),
      429 when reason == 'night_experiment_active' => (
        PurposeStatus.paused,
        null,
      ),
      429 => (PurposeStatus.limited, null),
      503 when reason == 'night_experiment_active' => (
        PurposeStatus.paused,
        null,
      ),
      404 => (PurposeStatus.unavailable, null),
      _ => (PurposeStatus.failed, null),
    };
  }

  static String? _legacyIntentReason(http.Response response) {
    try {
      final body = json.decode(response.body);
      if (body is Map &&
          const [
            'night_experiment_active',
            'explicit_intent_required',
          ].contains(body['reason'])) {
        return body['reason'] as String;
      }
    } catch (_) {
      /* Older responses may not include a typed reason. */
    }
    return null;
  }

  /// Removes all drawings on the backend. Null means that they are gone.
  Future<ResetProblem?> resetIllustrations(String code) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/v1/illustrations/reset'),
            headers: {'Content-Type': 'application/json'},
            body: json.encode({'code': code}),
          )
          .timeout(const Duration(seconds: 20));
      return switch (res.statusCode) {
        200 => null,
        403 => ResetProblem.wrongCode,
        404 => ResetProblem.turnedOff,
        _ => ResetProblem.failed,
      };
    } catch (_) {
      return ResetProblem.failed;
    }
  }

  /// The buildings of the architect, the oldest first. Empty when the backend
  /// knows none.
  Future<List<HouseData>> works(String architect, {String city = 'spb'}) async {
    if (!CityIdentity.ids.contains(city))
      throw const FormatException('unsupported architect city');
    final uri = Uri.parse('$baseUrl/v1/architect').replace(
      queryParameters: {'name': architect, if (city != 'spb') 'city': city},
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode == 404 && city == 'spb') return const [];
    if (res.statusCode != 200) throw Exception('no works: ${res.statusCode}');
    final body =
        json.decode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    if (city != 'spb' &&
        (body['identity_status'] != 'unresolved_source_label' ||
            body['biography_status'] != 'unavailable' ||
            body['attribution'] != 'source_reported_labels')) {
      throw const FormatException('unverified credit response');
    }
    String exactCredit(String value) =>
        value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    return [
      for (final item in (body['works'] as List).cast<Map<String, dynamic>>())
        if (city == 'spb' ||
            (item['city_id'] == city &&
                CityIdentity.isExactFeature(city, item['feature_id']) &&
                item['r_architect'] is String &&
                exactCredit(item['r_architect'] as String) ==
                    exactCredit(architect)))
          HouseData.fromJson(item, cityId: city),
    ];
  }

  Future<HouseSurroundings> surroundings(HouseData house) async {
    final uri = Uri.parse('$baseUrl/v1/house/nearby').replace(
      queryParameters: {
        if (house.cityId == 'spb') 'address': house.fullAddress,
        if (house.cityId != 'spb') ...{
          'city': house.cityId,
          if (house.featureId != null) 'feature_id': house.featureId!,
        },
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
    final body =
        json.decode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final current = body['house'] as Map<String, dynamic>;
    if (house.cityId != 'spb' &&
        (current['city_id'] != house.cityId ||
            current['feature_id'] != house.featureId))
      throw const FormatException('nearby identity mismatch');
    return HouseSurroundings(
      house: HouseData.fromJson(current, cityId: house.cityId),
      nearby: [
        for (final item
            in (body['nearby'] as List).cast<Map<String, dynamic>>())
          if (item['lat'] is num &&
              item['lon'] is num &&
              (house.cityId == 'spb' ||
                  (item['city_id'] == house.cityId &&
                      CityIdentity.acceptsFeature(
                        house.cityId,
                        item['feature_id'],
                      ) &&
                      item['feature_id'] != house.featureId)))
            NearbyHouse(
              house: HouseData.fromJson(item, cityId: house.cityId),
              distance: item['distance_m'] as int,
            ),
      ],
    );
  }
}
