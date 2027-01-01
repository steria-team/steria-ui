import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;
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

List<String> _strings(Object? value) => value is List
    ? [for (final item in value) if (item is String) item]
    : const [];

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
  // On prawdom.ru the query is the house itself, and the server sends no other.
  if (uri.host == 'prawdom.ru' &&
      uri.path == '/dom.php' &&
      !uri.hasFragment &&
      RegExp(r'^hm=[A-Za-z0-9_.%-]+$').hasMatch(uri.query)) return uri;
  // A MoscowMap house outside Moscow has no other address either.
  if (uri.host == 'www.moscowmap.ru' &&
      uri.path == '/adress_all.asp' &&
      !uri.hasFragment &&
      RegExp(r'^dom=[1-9][0-9]{0,8}$').hasMatch(uri.query)) return uri;
  // Never show session/query parameters or fragments in the managed trace.
  return Uri(scheme: uri.scheme, host: uri.host, path: uri.path);
}

/// Redacted origin is a public host label, never a URI to open. Reject
/// anything except a canonical bare HTTPS origin with ordinary DNS labels.
String? _safeRedactedHost(Object? raw) {
  if (raw is! String || raw.length > 261) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.path.isNotEmpty ||
      raw != 'https://${uri.host}')
    return null;
  final host = uri.host;
  if (host.length > 253 ||
      !host.contains('.') ||
      RegExp(r'^\d+(\.\d+){3}$').hasMatch(host) ||
      [
        '.local',
        '.internal',
        '.localhost',
        '.test',
        '.invalid',
        '.onion',
      ].any(host.endsWith) ||
      RegExp(
        r'[a-z0-9-]{40,}|(?:aqvn|sk-|ghp-|github-pat-|ya29\.|xoxb-)[a-z0-9-]{12,}',
        caseSensitive: false,
      ).hasMatch(host) ||
      RegExp(
        r'authorization|api-?key|password|passwd|client-?secret|secret|access-?token|refresh-?token|session-?token|cookie|credentials|resident|passport|credit-?card|payment-?card',
        caseSensitive: false,
      ).hasMatch(host))
    return null;
  if (host
      .split('.')
      .any(
        (label) =>
            label.length > 63 ||
            !RegExp(r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$').hasMatch(label),
      ))
    return null;
  return host;
}

const _traceErrorCodes = [
  'photo_lookup_failed',
  'commons_maxlag',
  'commons_rate_limited',
  'commons_unavailable',
  'commons_auth',
  'commons_api_error',
  'commons_http_error',
  'commons_invalid_response',
  'commons_redirect_denied',
  'photo_timeout',
  'photo_cancelled',
  'photo_network',
  'photo_search_other',
  'photo_search_failed',
  'provider_empty_answer',
  'provider_truncated_answer',
  'provider_unexpected_finish',
  'invalid_schema',
  'invalid_prompt',
  'refused',
  'invalid_response',
  'network',
  'timeout',
  'cancelled',
  'provider_auth',
  'rate_limited',
  'provider_unavailable',
  'provider_request',
  'invalid_image_input',
  'storage',
  'interrupted_unknown',
  'research_failed',
  'research_timeout',
  'research_refresh_failed',
  'storage_failed',
  'other',
];
const _traceErrorStages = [
  'queued',
  'identification',
  'research',
  'searching_web',
  'reading_sources',
  'extracting',
  'checking_sources',
  'photos',
  'saving',
  'done',
  'failed',
];
const _traceProviderCodes = [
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
];
const _traceOperations = ['chat', 'research', 'paint', 'photo_search'];
int? _safeHttp(Object? value) =>
    value is int && value >= 100 && value <= 599 ? value : null;
String? _safeRefusal(Map<String, dynamic> json) {
  if (json['code'] != 'refused') return null;
  final http = _safeHttp(json['http_status']),
      op = _choice(json['operation'], _traceOperations),
      code = _choice(json['provider_code'], _traceProviderCodes);
  final cause = _choice(json['refusal_cause'], const [
    'message_refusal',
    'finish_reason_content_filter',
    'provider_http_policy',
  ]);
  if (cause == 'message_refusal' || cause == 'finish_reason_content_filter') {
    return http == 200 && op == 'chat' && code == 'content_filter'
        ? cause
        : null;
  }
  if (cause == 'provider_http_policy' &&
      http != null &&
      http >= 300 &&
      op != null &&
      [
        'content_filter',
        'content_policy_violation',
        'image_content_policy_violation',
      ].contains(code))
    return cause;
  return null;
}

bool _refusedTrace(Map<String, dynamic> json) =>
    _objects(json['errors']).any((item) => item['code'] == 'refused');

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
        'unified',
      ]),
      unifiedMode = _choice(json['unified_mode'], const [
        'free',
        'auto',
        'manual',
      ]),
      reconstructed = json['reconstructed'] == true,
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
      researchScope,
      unifiedMode;
  final DateTime? startedAt, finishedAt;
  final int? durationMs;
  final bool photoOnly, refresh;

  /// Put together from the job journal: no steps and times were recorded.
  final bool reconstructed;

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
      confidence = _text(json['confidence']),
      precision = _text(json['precision']),
      excerpt = _text(json['excerpt']),
      sourceTitle = _text(json['source_title']);

  final String? field, value, decision, reason, strictReason, confidence;

  /// How the value was read, and the words of the page it was read from.
  final String? precision, excerpt, sourceTitle;

  bool get accepted => decision != null && decision != 'rejected';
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
    : stage = _choice(json['stage'], _traceErrorStages),
      code =
          _choice(json['code'], _traceErrorCodes) ??
          (json['code'] == null ? null : 'other'),
      at = _date(json['at']),
      httpStatus = _safeHttp(json['http_status']),
      providerCode = _choice(json['provider_code'], _traceProviderCodes),
      operation = _choice(json['operation'], _traceOperations),
      refusalCause = _safeRefusal(json);

  final String? stage, code, providerCode, operation, refusalCause;
  final DateTime? at;
  final int? httpStatus;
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
    : url = json['url_redacted'] == true ? null : _retrievalLink(json['url']),
      urlRedacted = json['url_redacted'] == true,
      sourceOriginHost = json['url_redacted'] == true
          ? _safeRedactedHost(json['source_origin'])
          : null,
      decision = _choice(json['decision'], const [
        'selected',
        'discovery_only',
        'rejected',
      ]),
      reason = _text(json['reason']),
      title = _text(json['title']),
      fields = _strings(json['fields']),
      searched = _strings(json['searched']),
      durationMs = _integer(json['duration_ms']);

  final String? title;

  /// What this page gave, empty if nothing was accepted.
  final List<String> fields;

  /// The search text in which the year was looked for, when the site does not
  /// let the page be opened.
  final List<String> searched;

  /// A page that was not requested has no reading time.
  bool get opened => durationMs != null || decision == 'selected';
  final Uri? url;
  final bool urlRedacted;
  final String? sourceOriginHost, decision, reason;
  final int? durationMs;
}

class ResearchTraceRetrieval {
  ResearchTraceRetrieval.fromJson(Map<String, dynamic> json)
    : known = json['kind'] == 'known_sources',
      language = _choice(json['language'], const ['en', 'th', 'ru']),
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

  /// Sources already cited on the card, opened without a search.
  final bool known;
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

/// One paid request of a job. The estimate is not an invoice.
class ResearchTraceCall {
  ResearchTraceCall.fromJson(Map<String, dynamic> json)
    : operation = _choice(json['operation'], const [
        'direct_web',
        'flash_extract',
      ]),
      outcome = _choice(json['outcome'], const [
        'reserved',
        'observed',
        'rejected',
        'unknown',
        'not_dispatched',
      ]),
      httpStatus = _safeHttp(json['http_status']),
      estimatedMilliRub = _integer(json['estimated_milli_rub']),
      reservedMilliRub = _integer(json['reserved_milli_rub']),
      inputTokens = _integer(json['input_tokens']),
      outputTokens = _integer(json['output_tokens']);

  final String? operation, outcome;
  final int? httpStatus,
      estimatedMilliRub,
      reservedMilliRub,
      inputTokens,
      outputTokens;
}

/// Counters of one site, all that is left of the searches made before the
/// history kept every link.
class ResearchTraceHost {
  ResearchTraceHost.fromJson(Map<String, dynamic> json)
    : host = _safeRedactedHost('https://${json['host']}') ?? 'Сайт скрыт',
      results = _integer(json['results']) ?? 0,
      accepted = _integer(json['accepted_evidence']) ?? 0,
      notApproved = _integer(json['not_approved']) ?? 0,
      noEvidence = _integer(json['no_exact_evidence']) ?? 0,
      denied = _integer(json['policy_denied']) ?? 0,
      failed = _integer(json['read_failed']) ?? 0;

  final String host;
  final int results, accepted, notApproved, noEvidence, denied, failed;
}

class ResearchTraceRun {
  ResearchTraceRun.fromJson(Map<String, dynamic> json)
    : summary = ResearchTraceSummary.fromJson(json),
      targetName = _text(json['target_name']),
      targetAddress = _text(json['target_address']),
      requestedFields = _strings(json['requested_fields']),
      calls = [
        for (final item in _objects(json['calls']).take(8))
          ResearchTraceCall.fromJson(item),
      ],
      hosts = [
        for (final item
            in _objects(_object(json['diagnostics'])['hosts']).take(15))
          ResearchTraceHost.fromJson(item),
      ],
      searchQueries = _integer(_object(json['diagnostics'])['search_queries']),
      candidateResults = _integer(
        _object(json['diagnostics'])['candidate_results'],
      ),
      pageReads = _integer(_object(json['diagnostics'])['page_reads']),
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
      rawStatus = _refusedTrace(json)
          ? 'provider_refusal_hidden'
          : _text(json['raw_status']),
      rawAnswer =
          !_refusedTrace(json) && json['raw_status'] == 'sanitized_projection'
          ? _text(json['raw_ai_answer'])
          : null,
      rawTruncated = json['raw_truncated'] == true,
      photoStatus = _text(json['photo_status']);

  final ResearchTraceSummary summary;
  final String? targetName, targetAddress;
  final List<String> requestedFields;
  final List<ResearchTraceCall> calls;
  final List<ResearchTraceHost> hosts;
  final int? searchQueries, candidateResults, pageReads;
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
