import 'dart:convert';
import 'dart:typed_data';

import 'package:steriaf/api/owner_http.dart' as http;

import 'house.dart';

/// A deliberately isolated owner-only experiment, never a regular drawing
/// mode or history entry. The server validates the exact current source pin.
class GeometryCanaryRepository {
  const GeometryCanaryRepository();
  static const city = 'bangkok';
  static const feature = 'bangkok-osm-way-231293478';
  static const imageId = 'bangkok-5f96b0b469ce9d70';
  static const reserve = 110000;
  static const sourcePage =
      'https://commons.wikimedia.org/wiki/File:Bangkok_General_Post_Office_07.23.jpg';
  static const sourceAuthor = 'Supanut Arunoprayote';
  static const sourceLicense = 'CC BY 4.0';
  static bool isTarget(HouseData house) =>
      house.cityId == city && house.featureId == feature;
  static Uri _uri(String suffix) =>
      Uri.parse(HouseRepository.baseUrl)
          .resolve('/v1/illustration/$imageId/geometry-canary$suffix')
          .replace(queryParameters: {'city': city, 'feature_id': feature});
  Map<String, String> _headers(String session) => {
    'Authorization': 'Bearer $session',
  };

  /// 401/403/404 are deliberately invisible to non-owners and old servers.
  Future<GeometryCanaryStatus?> status(String session) async {
    final response = await http
        .get(_uri('/status'), headers: _headers(session))
        .timeout(const Duration(seconds: 12));
    if ([401, 403, 404].contains(response.statusCode)) return null;
    if (response.statusCode != 200)
      throw StateError('Canary status unavailable');
    return GeometryCanaryStatus.tryParse(
      json.decode(utf8.decode(response.bodyBytes)),
    );
  }

  Future<int> start(String session) async {
    final response = await http
        .post(_uri(''), headers: _headers(session))
        .timeout(const Duration(seconds: 20));
    return response.statusCode;
  }

  Future<Uint8List?> image(String session) async {
    final response = await http
        .get(_uri(''), headers: _headers(session))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) return null;
    final b = response.bodyBytes;
    final jpeg = b.length >= 3 && b[0] == 0xff && b[1] == 0xd8 && b[2] == 0xff;
    final png =
        b.length >= 8 &&
        b[0] == 0x89 &&
        b[1] == 0x50 &&
        b[2] == 0x4e &&
        b[3] == 0x47;
    return jpeg || png ? b : null;
  }

  Future<GeometryCanaryStory?> story(String session) async {
    final response = await http
        .get(_uri('/story'), headers: _headers(session))
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) return null;
    return GeometryCanaryStory.tryParse(
      json.decode(utf8.decode(response.bodyBytes)),
    );
  }
}

enum GeometryCanaryPhase { absent, drawing, ready, failed, unknown }

class GeometryCanaryStatus {
  const GeometryCanaryStatus._(
    this.phase,
    this.available,
    this.stage,
    this.deadline,
    this.reason,
  );
  final GeometryCanaryPhase phase;
  final bool available;
  final IllustrationStage? stage;
  final DateTime deadline;
  final String? reason;
  bool get canStart =>
      phase == GeometryCanaryPhase.absent &&
      available &&
      DateTime.now().isBefore(deadline);
  static GeometryCanaryStatus? tryParse(Object? raw) {
    if (raw is! Map ||
        raw['available'] is! bool ||
        raw['status'] is! String ||
        raw['deadline'] is! String ||
        raw['reserve_milli_rub'] != GeometryCanaryRepository.reserve)
      return null;
    final phase = GeometryCanaryPhase.values.asNameMap()[raw['status']];
    final deadline = DateTime.tryParse(raw['deadline'] as String);
    if (phase == null || deadline == null) return null;
    final stage = IllustrationStage.values.asNameMap()[raw['stage']];
    final reason = raw['reason'];
    return GeometryCanaryStatus._(
      phase,
      raw['available'] == true && phase == GeometryCanaryPhase.absent,
      stage,
      deadline.toUtc(),
      reason is String &&
              const {
                'night_disabled',
                'night_deadline',
                'night_stopped',
                'night_budget',
                'night_busy',
                'night_already_reserved',
                'photo_display_only',
                'photo_ineligible',
                'storage_failed',
                'interrupted_unknown',
                'photo_unavailable',
                'photo_not_verified',
                'deadline_too_close',
                'geometry_canary_disabled',
                'geometry_canary_unavailable',
                'geometry_canary_already_used',
                'canary_disabled',
                'canary_deadline',
                'canary_photo_unavailable',
                'canary_already_reserved',
              }.contains(reason)
          ? reason
          : null,
    );
  }
}

class GeometryCanaryStory {
  const GeometryCanaryStory._(
    this.outcome,
    this.prompt,
    this.unique,
    this.photos,
    this.usage,
  );
  final String outcome, prompt, unique;
  final int photos;
  final GeometryCanaryUsage? usage;
  static GeometryCanaryStory? tryParse(Object? raw) {
    if (raw is! Map ||
        raw['geometry_canary'] != true ||
        !['ready', 'failed', 'unknown'].contains(raw['outcome']) ||
        raw['photos'] is! int ||
        (raw['photos'] as int) < 0 ||
        (raw['photos'] as int) > 1)
      return null;
    String text(String key) =>
        raw[key] is String ? (raw[key] as String).trim() : '';
    return GeometryCanaryStory._(
      raw['outcome'] as String,
      text('prompt'),
      text('unique'),
      raw['photos'] as int,
      GeometryCanaryUsage.tryParse(raw['canary_usage']),
    );
  }
}

/// Provider-reported counters, not invoice or complete billing information.
class GeometryCanaryUsage {
  const GeometryCanaryUsage._(
    this.visionCalls,
    this.visionReports,
    this.inputTokens,
    this.outputTokens,
    this.artCalls,
  );
  final int visionCalls, visionReports, inputTokens, outputTokens, artCalls;
  static GeometryCanaryUsage? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final vision = raw['vision_calls'],
        reports = raw['vision_usage_reports'],
        input = raw['input_tokens'],
        output = raw['output_tokens'],
        art = raw['art_calls'];
    if (vision is! int ||
        reports is! int ||
        input is! int ||
        output is! int ||
        art is! int ||
        vision < 0 ||
        vision > 2 ||
        reports < 0 ||
        reports > vision ||
        input < 0 ||
        output < 0 ||
        art < 0 ||
        art > 1)
      return null;
    return GeometryCanaryUsage._(vision, reports, input, output, art);
  }
}
