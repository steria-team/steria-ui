import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:steriaf/bloc/house/house_repository.dart';

Map<String, dynamic> _object(Object? value) =>
    value is Map<String, dynamic> ? value : const {};

List<Map<String, dynamic>> _objects(Object? value) => value is List
    ? [
        for (final item in value)
          if (item is Map<String, dynamic>) item,
      ]
    : const [];

String? _text(Object? value) {
  if (value is String && value.trim().isNotEmpty) return value;
  if (value is num || value is bool) return value.toString();
  return null;
}

int? _integer(Object? value) =>
    value is num && value.isFinite && value >= 0 ? value.toInt() : null;

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

Uri? _link(Object? value) {
  final uri = value is String ? Uri.tryParse(value) : null;
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
      ? uri
      : null;
}

String? _choice(Object? value, List<String> allowed) =>
    value is String && allowed.contains(value) ? value : null;

Uri? _retrievalLink(Object? value) {
  final uri = _link(value);
  if (uri == null || uri.userInfo.isNotEmpty) return null;
  // Never show session/query parameters or fragments in the managed trace.
  return uri.replace(query: '', fragment: '');
}

/// Only the explicitly documented safe fields of the owner endpoint are read.
/// No generic dump of unknown response fields, request headers or credentials.
class ResearchTraceSummary {
  ResearchTraceSummary.fromJson(Map<String, dynamic> json)
    : id = _text(json['run_id']) ?? '',
      featureId = _text(json['feature_id']) ?? '',
      city = _text(json['city']) ?? '',
      status = _text(json['status']),
      algorithm = _text(json['algorithm_version']),
      researchAlgorithm = _choice(json['research_algorithm'], const [
        'classic',
        'managed',
      ]),
      researchScope = _choice(json['research_scope'], const [
        'site',
        'building',
      ]),
      researchAccuracy = _choice(json['research_accuracy'], const [
        'strict',
        'balanced',
        'expanded',
      ]),
      startedAt = _date(json['started_at']),
      finishedAt = _date(json['finished_at']),
      durationMs = _integer(json['duration_ms']),
      stage = _text(json['stage']),
      photoOnly = json['photo_only'] == true,
      refresh = json['refresh'] == true;

  final String id, featureId, city;
  final String? status,
      algorithm,
      stage,
      researchAlgorithm,
      researchAccuracy,
      researchScope;
  final DateTime? startedAt, finishedAt;
  final int? durationMs;
  final bool photoOnly, refresh;

  bool get active =>
      const ['researching', 'queued', 'running'].contains(status);
}

class ResearchTraceEvent {
  ResearchTraceEvent.fromJson(Map<String, dynamic> json)
    : stage = _text(json['stage']),
      status = _text(json['status']),
      at = _date(json['at']),
      elapsedMs = _integer(json['elapsed_ms']),
      durationMs = _integer(json['duration_ms']);

  final String? stage, status;
  final DateTime? at;
  final int? elapsedMs, durationMs;
}

class ResearchTraceFact {
  ResearchTraceFact.fromJson(Map<String, dynamic> json)
    : field = _text(json['field']),
      value = _text(json['value']),
      source = _link(json['source_url']),
      decision = _text(json['decision']),
      reason = _text(json['reason']),
      strictReason = _text(json['strict_reason']),
      confidence = _text(json['confidence']);

  final String? field, value, decision, reason, strictReason, confidence;
  final Uri? source;
}

class ResearchTracePhoto {
  ResearchTracePhoto.fromJson(Map<String, dynamic> json)
    : page = _link(json['page']),
      license = _text(json['license']),
      decision = _text(json['decision']),
      reason = _text(json['reason']),
      confidence = _text(json['confidence']),
      distanceM = _integer(json['distance_m']);

  final Uri? page;
  final String? license, decision, reason, confidence;
  final int? distanceM;
}

class ResearchTraceError {
  ResearchTraceError.fromJson(Map<String, dynamic> json)
    : stage = _text(json['stage']),
      code = _text(json['code']),
      at = _date(json['at']);

  final String? stage, code;
  final DateTime? at;
}

class ResearchTraceSavedFact {
  ResearchTraceSavedFact.fromJson(this.field, Map<String, dynamic> json)
    : value = _text(json['value']),
      source = _link(_object(json['source'])['url']),
      sourceTitle = _text(_object(json['source'])['title']),
      confidence = _text(json['confidence']),
      checkedAt = _date(json['checked_at']),
      verified = json['verified'] is bool ? json['verified'] as bool : null,
      evidence = _text(json['evidence']);

  final String field;
  final String? value, sourceTitle, confidence, evidence;
  final bool? verified;
  final DateTime? checkedAt;
  final Uri? source;
}

class ResearchTraceRetrievalResult {
  ResearchTraceRetrievalResult.fromJson(Map<String, dynamic> json)
    : url = _retrievalLink(json['url']),
      decision = _choice(json['decision'], const [
        'selected',
        'discovery_only',
        'rejected',
      ]),
      reason = _text(json['reason']),
      durationMs = _integer(json['duration_ms']);

  final Uri? url;
  final String? decision, reason;
  final int? durationMs;
}

class ResearchTraceRetrieval {
  ResearchTraceRetrieval.fromJson(Map<String, dynamic> json)
    : language = _choice(json['language'], const ['en', 'th', 'ru']),
      query = _boundedQuery(json['query']),
      durationMs = _integer(json['duration_ms']),
      status = _choice(json['status'], const ['completed', 'failed']),
      reason = _text(json['reason']),
      httpStatus = _boundedInteger(json['http_status'], 100, 599),
      searchXmlCode = json['http_status'] == 200
          ? _boundedInteger(json['search_xml_code'], 1, 99999)
          : null,
      providerCode = _choice(json['provider_code'], const [
        'invalid_argument',
        'invalid_request_error',
        'invalid_prompt',
        'permission_denied',
        'unauthenticated',
        'resource_exhausted',
        'rate_limit_exceeded',
        'insufficient_quota',
        'content_filter',
        'content_policy_violation',
        'image_content_policy_violation',
        'cancelled',
        'unknown',
        'deadline_exceeded',
        'not_found',
        'already_exists',
        'failed_precondition',
        'aborted',
        'out_of_range',
        'unimplemented',
        'internal',
        'unavailable',
        'data_loss',
        'server_error',
      ]),
      results = [
        for (final item in _objects(json['results']).take(20))
          ResearchTraceRetrievalResult.fromJson(item),
      ];

  final String? language, query, status, reason, providerCode;
  final int? durationMs, httpStatus, searchXmlCode;
  static int? _boundedInteger(Object? value, int min, int max) =>
      value is int && value >= min && value <= max ? value : null;
  final List<ResearchTraceRetrievalResult> results;

  static String? _boundedQuery(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    // Server stores a sanitized public-place query, not raw provider payload.
    final clean = raw.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), ' ').trim();
    return clean.length <= 300 ? clean : clean.substring(0, 300);
  }
}

class ResearchTraceRun {
  ResearchTraceRun.fromJson(Map<String, dynamic> json)
    : summary = ResearchTraceSummary.fromJson(json),
      events = [
        for (final item in _objects(json['events']))
          ResearchTraceEvent.fromJson(item),
      ],
      facts = [
        for (final item in _objects(json['facts']))
          ResearchTraceFact.fromJson(item),
      ],
      photos = [
        for (final item in _objects(json['photos']))
          ResearchTracePhoto.fromJson(item),
      ],
      errors = [
        for (final item in _objects(json['errors']))
          ResearchTraceError.fromJson(item),
      ],
      savedFacts = json['saved_facts'] is Map<String, dynamic>
          ? [
              for (final entry in _object(json['saved_facts']).entries)
                if (entry.value is Map<String, dynamic>)
                  ResearchTraceSavedFact.fromJson(
                    entry.key,
                    entry.value as Map<String, dynamic>,
                  ),
            ]
          : null,
      savedSiteFacts = json['saved_site_facts'] is Map<String, dynamic>
          ? [
              for (final entry in _object(json['saved_site_facts']).entries)
                if (const ['name', 'purpose'].contains(entry.key) &&
                    entry.value is Map<String, dynamic>)
                  ResearchTraceSavedFact.fromJson(
                    entry.key,
                    entry.value as Map<String, dynamic>,
                  ),
            ]
          : null,
      retrieval = [
        for (final item in _objects(json['retrieval']).take(12))
          ResearchTraceRetrieval.fromJson(item),
      ],
      rawStatus = _text(json['raw_status']),
      rawAnswer = json['raw_status'] == 'sanitized_projection'
          ? _text(json['raw_ai_answer'])
          : null,
      rawTruncated = json['raw_truncated'] == true,
      photoStatus = _text(json['photo_status']);

  final ResearchTraceSummary summary;
  final List<ResearchTraceEvent> events;
  final List<ResearchTraceRetrieval> retrieval;
  final List<ResearchTraceFact> facts;
  final List<ResearchTracePhoto> photos;
  final List<ResearchTraceError> errors;
  final List<ResearchTraceSavedFact>? savedFacts, savedSiteFacts;
  final String? rawAnswer, rawStatus, photoStatus;
  final bool rawTruncated;
}

class ResearchTraceList {
  const ResearchTraceList(this.runs, this.total, this.nextOffset);
  final List<ResearchTraceSummary> runs;
  final int? total, nextOffset;
}

class ResearchTraceDenied implements Exception {
  const ResearchTraceDenied(this.code);
  final int code;
}

/// Read-only owner API. A session is sent only as an authorization header;
/// the URL contains the city and feature identity, never credentials.
class ResearchTraceRepository {
  const ResearchTraceRepository();

  Uri _uri(String feature, String? run, Map<String, String> query) => Uri.parse(
    '${HouseRepository.baseUrl}/v1/feature/${Uri.encodeComponent(feature)}/research/traces'
    '${run == null ? '' : '/${Uri.encodeComponent(run)}'}',
  ).replace(queryParameters: query);

  Future<Map<String, dynamic>?> _get(Uri uri, String session) async {
    final response = await http
        .get(uri, headers: {'Authorization': 'Bearer $session'})
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw ResearchTraceDenied(response.statusCode);
    }
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw const FormatException('trace unavailable');
    }
    final parsed = json.decode(utf8.decode(response.bodyBytes));
    if (parsed is! Map<String, dynamic>) {
      throw const FormatException('invalid trace');
    }
    return parsed;
  }

  Future<ResearchTraceList?> list({
    required String city,
    required String feature,
    required String session,
    int offset = 0,
    int limit = 10,
  }) async {
    final data = await _get(
      _uri(feature, null, {
        'city': city,
        'offset': '$offset',
        'limit': '$limit',
      }),
      session,
    );
    if (data == null) return null;
    if (data['runs'] is! List)
      throw const FormatException('invalid trace list');
    final runs = _objects(data['runs'])
        .map(ResearchTraceSummary.fromJson)
        .where(
          (r) => r.id.isNotEmpty && r.city == city && r.featureId == feature,
        )
        .toList(growable: false);
    final next = _integer(data['next_offset']);
    return ResearchTraceList(
      runs,
      _integer(data['total']),
      next != null && next > offset ? next : null,
    );
  }

  Future<ResearchTraceRun?> detail({
    required String city,
    required String feature,
    required String run,
    required String session,
  }) async {
    final data = await _get(_uri(feature, run, {'city': city}), session);
    if (data == null) return null;
    final result = ResearchTraceRun.fromJson(data);
    if (result.summary.id != run ||
        result.summary.city != city ||
        result.summary.featureId != feature) {
      throw const FormatException('trace identity mismatch');
    }
    return result;
  }
}
