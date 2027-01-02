import 'dart:convert';
import 'dart:math' as math;

import 'package:steriaf/api/owner_http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/bloc/city/city_identity.dart';

/// A map label is only a display fallback: do not write the address into
/// canonical name facts, or use it to change the selected feature identity.
String mapBuildingTitle(String name, String address, {String fallback = 'Здание без названия'}) =>
    name.trim().isNotEmpty ? name.trim() :
    address.trim().isNotEmpty ? address.trim() : fallback;

/// West, south, east and north in degrees.
typedef MapArea = ({double west, double south, double east, double north});

class CityFeature {
  const CityFeature({
    required this.id,
    required this.name,
    required this.source,
    required this.hasInfo,
    required this.rings,
    this.point,
    this.hasMeaningfulInfo,
    this.address = '',
    this.districtId,
  });

  final String id, name, address, source;
  final String? districtId;
  String get displayTitle => mapBuildingTitle(name, address);
  final bool hasInfo;
  // Canonical server classification; absent on older responses means unknown,
  // never treat legacy has_info, names, address or geometry as substantive.
  final bool? hasMeaningfulInfo;
  // Multipolygon parts, each with outer ring followed by any holes.
  final List<List<List<LatLng>>> rings;
  final LatLng? point;

  bool touches(MapArea area) {
    var west = double.infinity, south = double.infinity;
    var east = double.negativeInfinity, north = double.negativeInfinity;
    for (final it in [?point, for (final part in rings) ...part.first]) {
      west = math.min(west, it.longitude);
      east = math.max(east, it.longitude);
      south = math.min(south, it.latitude);
      north = math.max(north, it.latitude);
    }
    return west <= area.east && east >= area.west &&
        south <= area.north && north >= area.south;
  }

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
      districtId: props['district_id'] is String ? props['district_id'] as String : null,
      source: props['source'] as String? ?? '',
      hasInfo: props['has_info'] == true,
      hasMeaningfulInfo: props['has_meaningful_info'] is bool
          ? props['has_meaningful_info'] as bool
          : null,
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
  const FeaturePage(
    this.features,
    this.truncated, {
    this.hasSkippedFeatures = false,
  });
  final List<CityFeature> features;
  final bool truncated;
  final bool hasSkippedFeatures;
}

class FeatureDetail {
  const FeatureDetail(this.json);
  final Map<String, dynamic> json;

  /// The public server already returns this subset. A stale positive owner
  /// status must not revive a legacy poll, quota, history, photo search, or
  /// completion state. Preserve only exact stored facts and safe media.
  FeatureDetail asPublicRead() {
    final data = <String,dynamic>{
      for (final key in const ['city','id','name','address','district_id','lat','lon',
        'building_facts','info','site_scope','site_info','sources'])
        if (json.containsKey(key)) key:json[key],
      'status': const {'known','partial','metadata_only'}.contains(status) ? status : 'metadata_only',
      'photo_status': photoStatus == 'ready' ? 'ready' : 'not_published',
    };
    if (json['house'] case final Map<String,dynamic> house) {
      data['house'] = {...house}..remove('purpose_url')..remove('photo_reference')
        ..remove('illustration_approximate_available');
    }
    return FeatureDetail(data);
  }
  String get status => json['status'] as String? ?? 'failed';
  String get name => json['name'] as String? ?? '';
  String get address => json['address'] as String? ?? '';
  String get reason => json['reason'] as String? ?? '';
  String get stage => json['stage'] as String? ?? '';
  String get purposeStatus => json['purpose_status'] as String? ?? '';
  String get purposeStage => json['purpose_stage'] as String? ?? '';
  String get purposeReason => json['purpose_reason'] as String? ?? '';
  bool get purposeSearchAvailable => json['purpose_search_available'] == true;
  bool get purposeLookupRunning =>
      purposeStatus == 'searching' &&
      ['research', 'checking_sources', 'saving'].contains(purposeStage);
  String get photoStatus => json['photo_status'] as String? ?? '';
  String get photoStage => json['photo_stage'] as String? ?? '';
  String get photoReason => json['photo_reason'] as String? ?? '';
  bool get photoLookupRunning =>
      photoStatus == 'searching' && ['photos', 'saving'].contains(photoStage);
  bool get commonsBackoff => photoReason == 'commons_backoff';
  bool get commonsManualProbeRequired =>
      photoReason == 'commons_manual_probe_required';
  bool get commonsGateActive => commonsBackoff || commonsManualProbeRequired;
  bool get photoSearchAvailable =>
      !commonsBackoff && json['photo_search_available'] == true;
  bool get yandexPhotoSearchAvailable =>
      !commonsGateActive &&
      json['city'] == 'msk' &&
      json['yandex_photo_search_available'] == true;
  bool get autoPhotoAvailable =>
      !commonsGateActive && json['auto_photo_available'] == true;
  DateTime? get photoRetryAt => json['photo_retry_at'] is String
      ? DateTime.tryParse(json['photo_retry_at'] as String)
      : null;
  PhotoFailureInfo? get photoFailure => PhotoFailureInfo.fromJson(json);
  ResearchQuota? get quota => ResearchQuota.tryParse(json['quota']);
  bool get moscowResearchRunning =>
      json['city'] == 'msk' &&
      status == 'researching' &&
      researchScope == 'building' &&
      researchAlgorithm == 'managed';
  String get researchBlockReason => json['research_block_reason'] is String
      ? json['research_block_reason'] as String
      : '';
  bool get siteIdentityUnresolved =>
      json['city'] == 'samui' &&
      (researchBlockReason == 'site_identity_label_unresolved' ||
          reason == 'site_identity_label_unresolved');
  bool get managedRefreshAvailable =>
      !siteIdentityUnresolved && json['managed_refresh_available'] == true;
  bool get managedSiteAvailable =>
      !siteIdentityUnresolved && json['managed_site_available'] == true;
  String? get siteStatus =>
      json['site_status'] is String ? json['site_status'] as String : null;
  String? get siteReason =>
      json['site_reason'] is String ? json['site_reason'] as String : null;
  String? get buildingStatus => json['building_status'] is String
      ? json['building_status'] as String
      : researchScope == 'site'
      ? null
      : status;
  String? get buildingStage => json['building_stage'] is String
      ? json['building_stage'] as String
      : researchScope == 'site'
      ? null
      : stage;
  String? get buildingReason => json['building_reason'] is String
      ? json['building_reason'] as String
      : researchScope == 'site'
      ? null
      : reason;

  String? get siteSourceId => json['site_source_id'] is String
      ? json['site_source_id'] as String
      : null;
  String? get researchScope => switch (json['research_scope']) {
    'site' => 'site',
    'building' => 'building',
    _ => null,
  };
  Map<String, dynamic> get siteInfo => json['site_info'] is Map<String, dynamic>
      ? json['site_info'] as Map<String, dynamic>
      : const {};

  String? get researchAlgorithm => switch (json['research_algorithm']) {
    'classic' => 'classic',
    'managed' => 'managed',
    _ => null,
  };
  String? get researchAccuracy => switch (json['research_accuracy']) {
    'strict' => 'strict',
    'balanced' => 'balanced',
    'expanded' => 'expanded',
    _ => null,
  };
  bool? get researchRefreshAvailable =>
      json['research_refresh_available'] is bool
      ? json['research_refresh_available'] as bool
      : null;
  HouseData? get house {
    final raw = json['house'];
    if (raw is! Map<String, dynamic>) return null;
    final city = json['city'] as String? ?? 'spb';
    final id = json['id'];
    if ((raw['city_id'] != null && raw['city_id'] != city) ||
        (raw['feature_id'] != null && id != null && raw['feature_id'] != id) ||
        (city != 'spb' &&
            (raw['city_id'] != city || raw['feature_id'] != id))) {
      return null;
    }
    return HouseData.fromJson({
      ...raw,
      if (json['building_facts'] is Map)
        'building_facts': json['building_facts'],
      if (json['site_info'] is Map)
        'site_info': json['site_info'],
      if (json.containsKey('site_scope'))
        'site_scope': raw['site_scope'] != null && raw['site_scope'] != json['site_scope']
            ? null : json['site_scope'],
      if (json.containsKey('photo_reference'))
        'photo_reference': json['photo_reference'],
    }, cityId: city);
  }

  /// Keep the selected identity even when the previous server has no
  /// enriched house envelope. Only house data matching both city and feature
  /// is accepted; another city's fields and picture paths remain isolated.
  HouseData displayHouse(HouseData seed) {
    final city = json['city'];
    final id = json['id'];
    if (city != seed.cityId || id != seed.featureId) return seed;
    final raw = json['house'];
    final validated =
        raw is Map<String, dynamic> &&
            raw['city_id'] == city &&
            raw['feature_id'] == id
        ? raw
        : <String, dynamic>{};
    String? fact(String key) {
      final facts = json['info'];
      if (facts is! Map || facts[key] is! Map) return null;
      final value = facts[key] as Map;
      final source = value['source'];
      final url = source is Map
          ? Uri.tryParse(source['url']?.toString() ?? '')
          : null;
      return value['value'] is String && url != null && url.scheme == 'https'
          ? value['value'] as String
          : null;
    }

    final resolvedAddress = validated['r_adress']?.toString().trim().isNotEmpty == true
        ? validated['r_adress'].toString()
        : address.trim().isNotEmpty ? address : seed.address;
    final houseJson = <String, dynamic>{
      ...validated,
      'city_id': city,
      'feature_id': id,
      if (validated['district_id'] == null && seed.districtId != null)
        'district_id': seed.districtId,
      if (json['building_facts'] is Map)
        'building_facts': json['building_facts'],
      if (json['site_info'] is Map)
        'site_info': json['site_info'],
      if (json.containsKey('site_scope'))
        'site_scope': validated['site_scope'] != null && validated['site_scope'] != json['site_scope']
            ? null : json['site_scope'],
      if (json.containsKey('photo_reference'))
        'photo_reference': json['photo_reference'],
      'research_info': {
        if (validated['research_info'] is Map)
          ...validated['research_info'] as Map,
        if (json['info'] is Map) ...json['info'] as Map,
      },
      'r_name': (validated['r_name']?.toString().trim().isNotEmpty == true
          ? validated['r_name']
          : name.trim().isNotEmpty
          ? name
          // A preview can carry a display-only fallback. Do not let that
          // suppress a more precise address supplied by the detail response.
          : seed.name.trim().isNotEmpty &&
              seed.name.trim() != seed.address.trim() &&
              seed.name.trim() != 'Здание без названия'
          ? seed.name
          : resolvedAddress.trim().isEmpty ? 'Здание без названия' : ''),
      'r_adress': resolvedAddress,
      'r_architect': validated['r_architect'] ?? fact('architect'),
      'r_style': validated['r_style'] ?? fact('style'),
      'r_years_string':
          validated['r_years_string'] ??
          fact('years') ??
          fact('year') ??
          fact('construction_year'),
      'lat': validated['lat'] ?? json['lat'] ?? seed.lat,
      'lon': validated['lon'] ?? json['lon'] ?? seed.lon,
    };
    final purposeFact = fact('purpose');
    final originalFact = fact('original_purpose');
    if (validated['purpose'] == null &&
        (purposeFact != null || originalFact != null)) {
      final facts = json['info'] as Map;
      houseJson['purpose'] = {
        'now': purposeFact ?? '',
        'was': originalFact ?? '',
        'ai': seed.cityId == 'samui',
        'sources': [
          for (final key in ['purpose', 'original_purpose'])
            if (facts[key] is Map && (facts[key] as Map)['source'] is Map)
              ((facts[key] as Map)['source'] as Map)['url'],
        ],
      };
    }
    return HouseData.fromJson(
      houseJson,
      cityId: seed.cityId,
      openedFromShare: seed.openedFromShare,
    );
  }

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

  // The server's curated manifest already verifies file-level rights.
  // Only display the existing proxied photo format and approved license
  // family here; never turn a candidate File/Category link into an image.
  bool _isPublishedFeaturedPhoto(HouseData house, HousePhoto photo) {
    return (HousePhotoReference.safeSource(photo.page.toString()) != null ||
        house.cityId == 'msk' && house.districtId == 'mytishchi' &&
            photo.isReviewedDomofoto) &&
        const {
          'CC0',
          'Public domain',
          'CC BY 2.0',
          'CC BY 2.5',
          'CC BY 3.0',
          'CC BY 4.0',
          'CC BY-SA 1.0',
          'CC BY-SA 2.0',
          'CC BY-SA 2.5',
          'CC BY-SA 3.0',
          'CC BY-SA 4.0',
        }.contains(photo.license);
  }

  Future<CityHousePage> houses(
    String city, {
    int offset = 0,
    int limit = 20,
  }) async {
    final response = await http
        .get(
          _uri('/v1/city/houses', {
            'city': city,
            'offset': '$offset',
            'limit': '$limit',
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200)
      throw FeatureRequestFailure(response.statusCode);
    final data =
        json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final houses = <HouseData>[];
    for (final item in data['houses'] as List) {
      if (item is! Map<String, dynamic> ||
          item['city_id'] != city ||
          !CityIdentity.acceptsFeature(city, item['feature_id']))
        continue;
      final house = HouseData.fromJson(item, cityId: city);
      if (house.name.isNotEmpty) houses.add(house);
    }
    // Featured rows are optional on old servers and only accepted on the
    // first page. They are the existing published HouseData representation,
    // not photo candidates or a second lookup. Require the exact city/image
    // binding (HouseData validates the cached media URL) and unique IDs.
    final featured = <String, HouseData>{};
    final rawFeatured = data['featured_houses'];
    if (offset == 0 && rawFeatured is List) {
      for (final item in rawFeatured) {
        if (featured.length == 7) break;
        if (item is! Map<String, dynamic> ||
            item['city_id'] != city ||
            !CityIdentity.isExactFeature(city, item['feature_id'])) {
          continue;
        }
        try {
          final house = HouseData.fromJson(item, cityId: city);
          final photo = house.photo;
          if (house.name.trim().isNotEmpty &&
              BuildingShareTarget.forHouse(house) != null &&
              photo != null &&
              _isPublishedFeaturedPhoto(house, photo)) {
            featured.putIfAbsent(house.featureId!, () => house);
          }
        } catch (_) {
          // A malformed curated row must not hide ordinary city records.
        }
      }
    }
    final next = data['next_offset'];
    return CityHousePage(
      houses,
      data['total'] is int ? data['total'] as int : houses.length,
      next is int && next > offset ? next : null,
      featured: featured.values.toList(),
    );
  }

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
    final rows = jsonValue['features'] as List;
    final features = <CityFeature>[];
    for (final element in rows) {
      try {
        final feature = CityFeature.fromJson(element as Map<String, dynamic>);
        if (city == 'nyc' && !CityIdentity.isExactFeature(city, feature.id))
          continue;
        features.add(feature);
        if (features.length >= 500) break;
      } catch (_) {
        // An invalid geometry must not hide all the other features.
      }
    }
    return FeaturePage(
      features,
      jsonValue['truncated'] == true || features.length >= 500,
      hasSkippedFeatures: features.length < rows.length,
    );
  }

  /// Authenticated, read-only status. Older servers may not have this route.
  Future<ResearchQuota?> researchQuota(String session) async {
    final response = await http
        .get(
          _uri('/v1/research/quota', {}),
          headers: {'Authorization': 'Bearer $session'},
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw FeatureRequestFailure(response.statusCode);
    }
    return ResearchQuota.tryParse(json.decode(utf8.decode(response.bodyBytes)));
  }

  Future<FeatureDetail> detail(
    String city,
    String id, {
    String? session,
    String? accuracy,
    bool enrichment = false,
    bool photoOnly = false,
    bool purposeOnly = false,
    bool moscowManaged = false,
    bool night = false,
    bool yandexPhotoDiscovery = false,
    String? autoPhotoSession,
  }) async {
    if (city == 'nyc' && !CityIdentity.isExactFeature(city, id)) {
      throw const FormatException('invalid NYC contour identity');
    }
    // Obsolete callers are rejected locally. All ordinary detail reads are
    // read-only; photo review/publication is a distinct owner-only workflow.
    if (photoOnly || yandexPhotoDiscovery || autoPhotoSession != null) {
      throw const FormatException('photo changes require the owner review workflow');
    }
    if (moscowManaged &&
        (city != 'msk' ||
            session == null ||
            purposeOnly ||
            (!night && accuracy != null)))
      throw const FormatException(
        'Moscow managed research requires an explicit owner request',
      );
    if (night &&
        (session == null ||
            !['msk', 'samui'].contains(city) ||
            purposeOnly ||
            !['strict', 'balanced', 'expanded'].contains(accuracy) ||
            city == 'msk' && !moscowManaged))
      throw const FormatException(
        'Night pilot requires explicit managed research',
      );
    if (purposeOnly &&
        (session == null || !['samui', 'msk', 'bangkok'].contains(city)))
      throw const FeatureRequestFailure(422, reason: 'purpose_search_disabled');
    if (!purposeOnly &&
        !moscowManaged &&
        session != null &&
        city != 'samui' &&
        city != 'spb') {
      throw const FeatureRequestFailure(
        422,
        reason: 'city_research_not_enabled',
      );
    }
    final path = '/v1/feature/${Uri.encodeComponent(id)}';
    final uri = _uri(
      session == null
          ? path
          : purposeOnly
          ? '$path/purpose'
          : '$path/research',
      {
        'city': city,
        if (session == null && enrichment && city == 'samui') 'enrichment': '1',
        if (moscowManaged) ...{
          'algorithm': 'managed',
          'accuracy': night ? accuracy! : 'strict',
        },
        if (night) 'night': '1',
        if (session != null &&
            !purposeOnly &&
            city == 'samui' &&
            ['strict', 'balanced', 'expanded'].contains(accuracy)) ...{
          'algorithm': 'managed',
          'accuracy': accuracy!,
        },
      },
    );
    final response =
        await (session == null
                ? http.get(uri)
                : http.post(uri, headers: {'Authorization': 'Bearer $session'}))
            .timeout(const Duration(seconds: 15));
    if (![200, 202, 404].contains(response.statusCode)) {
      Map? error;
      try {
        final body = json.decode(utf8.decode(response.bodyBytes));
        if (body is Map) error = body;
      } catch (_) {
        // Older servers may not send JSON for this response.
      }
      final reasonKey = purposeOnly ? 'purpose_reason' : 'reason';
      final reason = error?[reasonKey] ?? error?['reason'];
      throw FeatureRequestFailure(
        response.statusCode,
        reason:
            [
              'daily_limit',
              'photo_search_disabled',
              'purpose_search_disabled',
              'catalog_limit',
              'no_verified_purpose',
              'purpose_search_failed',
              'purpose_search_interrupted',
              'unidentified_building',
              'ambiguous_building',
              'photo_search_failed',
              'commons_backoff',
              'commons_manual_probe_required',
              'storage_failed',
              'managed_pilot_limit',
              'managed_pilot_already_used',
              'moscow_pilot_limit',
              'moscow_pilot_already_used',
              'city_research_not_enabled',
              'busy',
              'managed_retrieval_disabled',
              'managed_retrieval_owner_only',
              'unsupported_research_accuracy',
              'unsupported_research_algorithm',
              'night_disabled',
              'night_deadline',
              'night_stopped',
              'night_not_in_cohort',
              'night_already_reserved',
              'night_busy',
              'night_budget',
              'night_explicit_required',
              'night_free_photo_miss_required',
            ].contains(reason)
            ? reason as String
            : null,
        quota: ResearchQuota.tryParse(error?['quota']),
      );
    }
    final data =
        json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (data['city'] != city || data['id'] != id) {
      throw const FormatException('feature identity mismatch');
    }
    final detail = FeatureDetail(data);
    return http.publicGuest ? detail.asPublicRead() : detail;
  }
}

class FeatureRequestFailure implements Exception {
  const FeatureRequestFailure(
    this.code, {
    this.reason,
    this.quota,
    this.detail,
  });
  final int code;
  final String? reason;
  final ResearchQuota? quota;
  final FeatureDetail? detail;
}

/// Only whitelisted, bounded metadata from the backend. A historical failure
/// never grants a retry; capability and the current `photo_retry_at` do.
class PhotoFailureInfo {
  const PhotoFailureInfo({
    required this.category,
    this.httpStatus,
    this.apiCode,
    this.operation,
    this.detail,
    this.at,
    this.retryAt,
    this.origin,
    this.attemptCount,
  });
  final String category;
  final int? httpStatus, attemptCount;
  final String? apiCode, operation, detail, origin;
  final DateTime? at, retryAt;
  static String? _allowed(Object? value, Set<String> allowed) =>
      value is String && allowed.contains(value) ? value : null;
  static DateTime? _date(Object? value) {
    final date = value is String ? DateTime.tryParse(value) : null;
    return date != null && date.year >= 2000 && date.year <= 9999 ? date : null;
  }

  static PhotoFailureInfo? fromJson(Map<String, dynamic> json) {
    final code = json['photo_failure_code'];
    if (code is! String || code.isEmpty) return null;
    final status = json['photo_failure_status'];
    final count = json['photo_attempt_count'];
    return PhotoFailureInfo(
      category:
          _allowed(code, const {
            'commons_maxlag',
            'commons_rate_limited',
            'commons_unavailable',
            'commons_auth',
            'commons_api_error',
            'commons_http_error',
            'commons_invalid_response',
            'commons_redirect_denied',
            'commons_request_invalid',
            'commons_backoff',
            'photo_timeout',
            'photo_cancelled',
            'photo_network',
            'photo_search_other',
          }) ??
          'photo_search_other',
      httpStatus: status is int && status >= 100 && status <= 599
          ? status
          : null,
      apiCode: _allowed(json['photo_failure_api_code'], const {
        'maxlag',
        'ratelimited',
        'throttled',
        'readapidenied',
        'permissiondenied',
        'badtoken',
        'notloggedin',
        'readonly',
        'internal_api_error',
        'backend-failure',
        'badvalue',
        'missingparam',
        'invalidparammix',
        'invalidtitle',
        'unknown_action',
        'paramvalidator-badvalue',
        'other',
      }),
      operation: _allowed(json['photo_failure_operation'], const {
        'geosearch',
        'named_search',
        'exact_title',
        'depicts',
        'discovery',
      }),
      detail: _allowed(json['photo_failure_detail'], const {
        'dns',
        'timeout',
        'cancelled',
        'tls',
        'network',
        'json',
        'api_code',
        'http',
        'redirect',
        'request',
        'circuit_open',
        'manual_probe_required',
        'probe_busy',
        'storage',
        'other',
      }),
      origin: _allowed(json['photo_attempt_origin'], const {
        'automatic',
        'manual',
        'research',
        'night_research',
        'paid_discovery',
        'night_discovery',
      }),
      attemptCount: count is int && count > 0 && count <= 1000000
          ? count
          : null,
      at: _date(json['photo_failure_at']),
      retryAt: _date(json['photo_failure_retry_at']),
    );
  }
}

/// Server-derived quota, never inferred from local owner privileges.
class ResearchQuota {
  const ResearchQuota({
    required this.enabled,
    required this.unlimited,
    required this.busy,
    required this.resetAt,
    this.personalRemaining,
    this.globalRemaining,
    this.managedRetrievalAvailable = false,
    this.pilotRemaining,
    this.moscowManagedRetrievalAvailable = false,
    this.moscowPilotRemaining,
    this.moscowPilotReservedMilliRub,
  });

  final bool enabled,
      unlimited,
      busy,
      managedRetrievalAvailable,
      moscowManagedRetrievalAvailable;
  final int? personalRemaining,
      globalRemaining,
      pilotRemaining,
      moscowPilotRemaining,
      moscowPilotReservedMilliRub;
  final DateTime resetAt;

  static ResearchQuota? tryParse(Object? raw) {
    if (raw is! Map ||
        raw['enabled'] is! bool ||
        raw['unlimited'] is! bool ||
        raw['busy'] is! bool ||
        raw['reset_at'] is! String)
      return null;
    final reset = DateTime.tryParse(raw['reset_at'] as String);
    if (reset == null) return null;
    final personal = raw['personal_remaining'];
    final global = raw['global_remaining'];
    final pilot = raw['pilot_remaining'];
    final moscowPilot = raw['moscow_pilot_remaining'];
    final moscowReserved = raw['moscow_pilot_reserved_milli_rub'];
    final enabled = raw['enabled'] as bool;
    final unlimited = raw['unlimited'] as bool;
    if (enabled &&
        !unlimited &&
        (personal is! int || personal < 0 || global is! int || global < 0)) {
      return null;
    }
    return ResearchQuota(
      enabled: enabled,
      unlimited: unlimited,
      managedRetrievalAvailable:
          unlimited && enabled && raw['managed_retrieval_available'] == true,
      moscowManagedRetrievalAvailable:
          enabled &&
          unlimited &&
          raw['moscow_managed_retrieval_available'] == true &&
          moscowPilot is int &&
          moscowPilot >= 0 &&
          moscowPilot <= 10 &&
          (moscowReserved == null ||
              (moscowReserved is int &&
                  moscowReserved >= 0 &&
                  moscowReserved <= 40000)),
      moscowPilotRemaining:
          enabled &&
              unlimited &&
              moscowPilot is int &&
              moscowPilot >= 0 &&
              moscowPilot <= 10
          ? moscowPilot
          : null,
      moscowPilotReservedMilliRub:
          enabled &&
              unlimited &&
              moscowReserved is int &&
              moscowReserved >= 0 &&
              moscowReserved <= 40000
          ? moscowReserved
          : null,
      busy: raw['busy'] as bool,
      pilotRemaining: unlimited && pilot is int && pilot >= 0 ? pilot : null,
      resetAt: reset.toUtc(),
      personalRemaining: !unlimited && personal is int && personal >= 0
          ? personal
          : null,
      globalRemaining: !unlimited && global is int && global >= 0
          ? global
          : null,
    );
  }
}

class CityHousePage {
  const CityHousePage(
    this.houses,
    this.total,
    this.nextOffset, {
    this.featured = const [],
  });
  final List<HouseData> houses;
  final List<HouseData> featured;
  final int total;
  final int? nextOffset;
}
