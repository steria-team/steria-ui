import 'dart:typed_data';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:steriaf/api/owner_http.dart' show publicGuest;

import 'building_fact.dart';
import '../city/city_identity.dart';

class HouseData {
  const HouseData({
    required this.name,
    required this.address,
    this.city,
    this.cityId = 'spb',
    this.featureId,
    this.districtId,
    this.legacyId,
    this.legacyIdentityAmbiguous = false,
    this.openedFromShare = false,
    this.architect,
    this.style,
    this.year,
    this.photo,
    this.photoReference,
    this.illustration,
    this.illustrationBeta,
    this.illustrationApproximate,
    this.illustrationApproximateAvailable = false,
    this.illustrationApproximateReason,
    this.illustrationApproximateGeometryOnly = false,
    this.illustrationApproximateGeometry,
    this.purpose,
    this.purposeUrl,
    this.lat,
    this.lon,
    this.researchFacts = const {},
    this.buildingFacts = const {},
    this.hasCanonicalFacts = false,
  });

  /// Reads the answer of the backend, a flat object of dataset columns.
  factory HouseData.fromJson(
    Map<String, dynamic> json, {
    String cityId = 'spb',
    bool openedFromShare = false,
  }) {
    String text(String key) => json[key]?.toString() ?? '';
    final metropolis = CityIdentity.importedCities.contains(cityId);
    final featureId = json['feature_id'] is String
        ? json['feature_id'] as String
        : null;
    final identityMatches = cityId == 'spb'
        ? json['city_id'] == null || json['city_id'] == cityId
        : json['city_id'] == cityId &&
              CityIdentity.acceptsFeature(cityId, featureId);
    final hasCanonical = identityMatches && json['building_facts'] is Map;
    final facts = hasCanonical
        ? BuildingFact.parseMap(json['building_facts'])
        : const <String, BuildingFact>{};
    // An explicit canonical envelope is authoritative, including unknown and
    // tied conflicts. Never resurrect lossy legacy title or a site-only name.
    String value(String field, String legacy) =>
        hasCanonical ? facts[field]?.value ?? '' : text(legacy);
    final name = value('name', 'r_name');
    final address = value('address', 'r_adress');
    // A newly supported city must never reuse a legacy SPB drawing. City
    // features supply backend-proxied published photos and drawings with a
    // matching, city-prefixed identity.
    HousePhoto? photo;
    HousePhotoReference? photoReference;
    final exactLegacy = cityId == 'spb' && identityMatches &&
        json['lat'] is num && json['lon'] is num &&
        (json['lat'] as num).isFinite && (json['lon'] as num).isFinite
        ? legacyBuildingId(json['r_adress'], json['lat'], json['lon']) : null;
    if (identityMatches && (cityId == 'spb' ? exactLegacy != null :
        CityIdentity.isExactFeature(cityId, featureId))) {
      photoReference = HousePhotoReference.parse(json['photo_reference']);
    }
    if (json['photo'] case final Map<String, dynamic> raw) {
      if (cityId == 'spb') {
        if (raw['url'] is String && raw['author'] is String &&
            (raw['author'] as String).trim().isNotEmpty && raw['license'] is String &&
            (raw['license'] as String).trim().isNotEmpty &&
            HousePhotoReference.safeSource(raw['page']) != null) {
          photo = HousePhoto.fromJson(raw);
        }
        if (exactLegacy != null && raw['url'] == '/v1/photo/$exactLegacy')
          photoReference ??= HousePhotoReference.unverifiedPhoto(raw);
      } else if (CityIdentity.featureCities.contains(cityId) &&
          identityMatches) {
        final url = raw['url'];
        final exactId =
            '$cityId-${sha256.convert(utf8.encode('$cityId/$featureId')).toString().substring(0, 16)}';
        final match = url == '/v1/photo/$exactId';
        if (match) photoReference ??= HousePhotoReference.unverifiedPhoto(raw);
        final page = Uri.tryParse(raw['page']?.toString() ?? '');
        final commons = page != null && page.scheme == 'https' &&
            page.host == 'commons.wikimedia.org' && page.userInfo.isEmpty;
        // Only the reviewed Mytishchi pack may publish an individual
        // Domofoto source page. The image itself remains our exact proxy.
        final domofoto = cityId == 'msk' &&
            json['district_id'] == 'mytishchi' &&
            CityIdentity.isExactFeature(cityId, featureId) &&
            HousePhoto.isReviewedDomofotoMetadata(
              page, raw['license'], raw['license_url']);
        if (match && (commons || domofoto) &&
            raw['author'] is String &&
            (raw['author'] as String).trim().isNotEmpty &&
            raw['license'] is String &&
            (raw['license'] as String).trim().isNotEmpty) {
          photo = HousePhoto.fromJson(raw);
        }
      }
    }
    String? drawing(String field, {bool beta = false}) {
      final raw = json[field];
      if (raw is! String) return null;
      if (cityId == 'spb') return raw;
      // No photo is needed, only the exact building.
      if (!identityMatches || !CityIdentity.isExactFeature(cityId, featureId))
        return null;
      final uri = Uri.tryParse(raw);
      final exactId =
          '$cityId-${sha256.convert(utf8.encode('$cityId/$featureId')).toString().substring(0, 16)}';
      final expected = '/v1/illustration/$exactId${beta ? '/beta' : ''}';
      if (uri == null ||
          uri.hasScheme ||
          uri.hasAuthority ||
          uri.path != expected ||
          uri.hasFragment ||
          uri.queryParametersAll.values.any((v) => v.length != 1) ||
          uri.queryParameters.keys.any(
            (key) => !['city', 'feature_id', 'v'].contains(key),
          ) ||
          (uri.queryParameters['city'] ?? cityId) != cityId ||
          (uri.queryParameters['feature_id'] ?? featureId) != featureId)
        return null;
      return raw;
    }

    // Text-only mode is independent of the photo and of the older variants.
    String? approximatePath() {
      final raw = json['illustration_approximate'];
      if (raw is! String || !identityMatches) return null;
      final uri = Uri.tryParse(raw);
      if (uri == null ||
          uri.hasScheme ||
          uri.hasAuthority ||
          uri.hasFragment ||
          uri.queryParametersAll.values.any((v) => v.length != 1))
        return null;
      if (cityId == 'spb') {
        final address = json['r_adress'];
        if (address is! String || address.isEmpty) return null;
        final lat = json['lat'], lon = json['lon'];
        final identity = lat is num && lon is num
            ? '$address|${lat.toStringAsFixed(6)}|${lon.toStringAsFixed(6)}'
            : address;
        final exactId = sha256
            .convert(utf8.encode(identity))
            .toString()
            .substring(0, 16);
        if (uri.path != '/v1/illustration/$exactId/approximate' ||
            uri.queryParameters.keys.any((key) => key != 'v'))
          return null;
      } else {
        if (featureId == null ||
            !CityIdentity.isExactFeature(cityId, featureId))
          return null;
        final exactId =
            '$cityId-${sha256.convert(utf8.encode('$cityId/$featureId')).toString().substring(0, 16)}';
        if (uri.path != '/v1/illustration/$exactId/approximate' ||
            uri.queryParameters['city'] != cityId ||
            uri.queryParameters['feature_id'] != featureId ||
            uri.queryParameters.keys.any(
              (key) => !['city', 'feature_id', 'v'].contains(key),
            ))
          return null;
      }
      return raw;
    }

    final approximate = approximatePath();
    final legacyPurpose = switch (json['purpose']) {
      final Map<String, dynamic> purpose => HousePurpose.fromJson(
        metropolis ? {...purpose, 'ai': false} : purpose,
      ),
      _ => null,
    };
    final purpose = hasCanonical
        ? HousePurpose(
            now: facts['purpose']?.value ?? '',
            was: facts['original_purpose']?.value ?? '',
            buildingFacts: facts,
            hasCanonicalFacts: true,
          )
        : legacyPurpose;
    // Site addresses are a display observation, never a canonical building
    // field or identity. Only the separately typed, attributed Samui source
    // is eligible; an ordinary research_info key cannot create this row.
    final placeAddress = cityId == 'samui' && identityMatches &&
            CityIdentity.isExactFeature(cityId, featureId)
        ? ResearchFact.samuiPlaceAddress(json['site_info'], featureId, json['site_scope'])
        : null;
    return HouseData(
      name: name.trim().isEmpty
          ? (address.trim().isEmpty && hasCanonical
                ? 'Здание'
                : address.trim().isEmpty && metropolis
                ? 'Здание без названия'
                : address)
          : name,
      address: address,
      cityId: cityId,
      featureId: featureId,
      districtId: identityMatches &&
              CityIdentity.isExactFeature(cityId, featureId) &&
              json['district_id'] is String
          ? json['district_id'] as String
          : null,
      legacyId: cityId == 'spb' && identityMatches
          ? legacyBuildingId(json['r_adress'], json['lat'], json['lon'])
          : null,
      // Without a complete raw coordinate pair, do not admit new paid
      // research against an address that may describe multiple buildings.
      legacyIdentityAmbiguous:
          cityId == 'spb' &&
          (!identityMatches ||
              json['lat'] is! num ||
              json['lon'] is! num ||
              !(json['lat'] as num).isFinite ||
              !(json['lon'] as num).isFinite),
      openedFromShare: openedFromShare,
      architect: value('architect', 'r_architect'),
      style: value('style', 'r_style'),
      year: value('years', 'r_years_string'),
      lat: (json['lat'] as num?)?.toDouble(),
      lon: (json['lon'] as num?)?.toDouble(),
      photo: photo,
      photoReference: publicGuest ? null : photoReference,
      illustration: drawing('illustration'),
      illustrationBeta: drawing('illustration_beta', beta: true),
      illustrationApproximate: approximate,
      illustrationApproximateGeometryOnly: approximate != null &&
          json['illustration_approximate_geometry_only'] == true,
      illustrationApproximateGeometry: approximate != null &&
          json['illustration_approximate_geometry_only'] == true &&
          const {'compact_outline', 'elongated_outline', 'multiple_outline', 'legacy_catalog'}
              .contains(json['illustration_approximate_geometry'])
          ? json['illustration_approximate_geometry'] as String : null,
      illustrationApproximateAvailable:
          approximate != null &&
          json['illustration_approximate_available'] == true,
      illustrationApproximateReason:
          switch (json['illustration_approximate_reason']) {
            'description_required' => 'description_required',
            'unidentified_building' => 'unidentified_building',
            'ambiguous_building' => 'ambiguous_building',
            'mode_disabled' => 'mode_disabled',
            _ => null,
          },
      purpose: purpose,
      buildingFacts: facts,
      hasCanonicalFacts: hasCanonical,
      purposeUrl: cityId == 'spb' ? json['purpose_url'] as String? : null,
      researchFacts:
          (cityId == 'samui' || metropolis) &&
              json['city_id'] == cityId &&
              CityIdentity.acceptsFeature(cityId, featureId)
          ? Map.unmodifiable({
              ...ResearchFact.parseMap(
                json['research_info'],
                sourceReportedOnly: metropolis,
              ),
              if (placeAddress != null) 'site_address': placeAddress,
            })
          : const {},
    );
  }

  final String name;
  final String address;

  /// Set when [address] leaves it out.
  final String? city;
  final String cityId;
  final String? featureId;

  /// Server-scoped locality metadata; not a sourced name or address fact.
  final String? districtId;
  bool get hasMytishchiAddress => cityId == 'msk' &&
      RegExp(r'^мытищи(?:,|\s|$)', caseSensitive: false).hasMatch(address.trim());
  bool get isMytishchi => cityId == 'msk' &&
      CityIdentity.isExactFeature(cityId, featureId) &&
      (districtId == 'mytishchi' ||
          (districtId == null && hasMytishchiAddress));

  /// Exact legacy key from the raw backend record or an audited curated
  /// mapping; never computed from a shortened/canonical displayed address.
  final String? legacyId;
  final bool legacyIdentityAmbiguous;

  /// A shared link is a read-only opening, without an automatic photo hint.
  final bool openedFromShare;
  final String? architect;
  final String? style;
  final String? year;
  final Map<String, ResearchFact> researchFacts;
  final Map<String, BuildingFact> buildingFacts;
  final bool hasCanonicalFacts;
  BuildingFact? accuracy(String field) => hasCanonicalFacts
      ? buildingFacts[BuildingFact.canonicalField(field)] ??
            const BuildingFact()
      : null;
  bool get hasAiFound => hasCanonicalFacts
      ? buildingFacts.values.any(
          (fact) =>
              fact.value != null &&
              fact.confidence == BuildingFactConfidence.aiFound,
        )
      : researchFacts.values.any((fact) => fact.aiFound);
  bool get hasSourceReported => hasCanonicalFacts
      ? buildingFacts.values.any(
          (fact) =>
              fact.value != null &&
              fact.confidence == BuildingFactConfidence.sourceReported,
        )
      : researchFacts.values.any((fact) => fact.sourceReported);
  bool get sourcedArchitectCredit {
    if (architect?.trim().isNotEmpty != true) return false;
    if (hasCanonicalFacts) {
      final credit = accuracy('architect')!;
      return !credit.conflict &&
          {
            BuildingFactConfidence.verified,
            BuildingFactConfidence.sourceReported,
          }.contains(credit.confidence) &&
          credit.sources.any(
            (source) =>
                source.url?.scheme == 'https' &&
                source.value?.trim() == architect?.trim(),
          );
    }
    return fact('architect')?.source?.scheme == 'https' &&
        fact('architect')?.aiFound == false &&
        fact('architect')?.value?.trim() == architect?.trim();
  }

  /// Some registers use one column for architect or builder without
  /// resolving which. Render the actual source label, not an inferred role.
  bool get architectOrBuilder =>
      accuracy('architect')?.sources.any(
            (source) =>
                source.value == architect &&
                source.precision == 'architect_or_builder',
          ) ==
          true ||
      (!hasCanonicalFacts &&
          fact('architect')?.precision == 'architect_or_builder');

  /// Whether the list of the architect's works can be opened. Outside St
  /// Petersburg only for a credit exactly as its source gives it.
  bool get architectHasWorks => cityId == 'spb' || sourcedArchitectCredit;

  bool get metropolis => CityIdentity.importedCities.contains(cityId);
  ResearchFact? fact(String field) =>
      researchFacts[ResearchFact.canonicalField(field)];
  final HousePhoto? photo;
  final HousePhotoReference? photoReference;

  /// Path of a drawing by an AI on the backend.
  final String? illustration;

  /// Optional experimental illustration; absent on older servers.
  final String? illustrationBeta;
  final String? illustrationApproximate;
  final bool illustrationApproximateAvailable;
  final String? illustrationApproximateReason;
  final bool illustrationApproximateGeometryOnly;
  final String? illustrationApproximateGeometry;
  String get approximateDrawingLabel => !illustrationApproximateGeometryOnly
      ? 'ИИ по описанию · примерный вид, не фото'
      : illustrationApproximateGeometry == 'legacy_catalog'
      ? 'Условная иллюстрация, фасад неизвестен'
      : 'Иллюстрация по контуру, внешний вид не подтверждён';
  String? get approximateAvailabilityNotice =>
      photo != null || illustrationApproximate != null
      ? null
      : switch (illustrationApproximateReason) {
          'description_required' => 'Для рисунка по описанию нужны сведения об архитектуре или назначении здания.',
          'unidentified_building' || 'ambiguous_building' =>
            'Для рисунка по описанию нужно однозначно определить здание.',
          'mode_disabled' => 'Рисунки по описанию пока недоступны.',
          _ => null,
        };

  /// Null when nothing is known about the use of the building.
  final HousePurpose? purpose;

  /// Path on the backend to find out more about [purpose] with an AI. Null when
  /// there is nothing to ask.
  final String? purposeUrl;

  /// Centre of the building, when known.
  final double? lat;
  final double? lon;

  String get fullAddress => city == null
      ? address
      : address.isEmpty
      ? city!
      : '$address, $city';

  /// Return from sign-in using an opaque city-feature target, not an address
  /// that the legacy SPB search would interpret incorrectly.
  String? get signInTarget {
    final exact = cityId == 'spb' ? legacyId : featureId;
    if (openedFromShare && exact != null) {
      return Uri(
        scheme: 'steria-shared',
        host: cityId,
        pathSegments: [exact],
      ).toString();
    }
    if (cityId == 'spb') return fullAddress;
    return featureId == null
        ? null
        : Uri(
            scheme: 'steria-feature',
            host: cityId,
            pathSegments: [featureId!],
          ).toString();
  }

  /// The address without the postal code, the city and the letter:
  /// «Невский проспект, 28».
  String get shortAddress => address
      .replaceFirst(RegExp(r'^\d{6},\s*'), '')
      .replaceFirst(RegExp(r'^(г\.\s*)?Санкт-Петербург,?\s*'), '')
      .replaceFirst(', дом ', ', ')
      .replaceFirst(RegExp(r', литера \S+$'), '')
      // Some addresses lack the separator: «Парашютная улица61 к4».
      .replaceFirstMapped(
        RegExp(r'([а-яё]{3})(\d)'),
        (match) => '${match[1]}, ${match[2]}',
      );
}

/// Mirrors the immutable legacy server identity (`House.ID`). The raw address
/// and coordinate pair distinguish records at the same street address.
String? legacyBuildingId(Object? address, Object? lat, Object? lon) {
  if (address is! String || address.trim().isEmpty) return null;
  final identity = lat is num && lon is num
      ? '$address|${lat.toStringAsFixed(6)}|${lon.toStringAsFixed(6)}'
      : address;
  return sha256.convert(utf8.encode(identity)).toString().substring(0, 16);
}

/// Provenance is independent of the fact's displayed value. The backend can
/// supply facts found by AI that were not independently verified. Unknown or
/// legacy provenance is never inferred from the value or purpose.ai flag.
class ResearchFact {
  const ResearchFact({
    required this.aiFound,
    this.sourceReported = false,
    this.source,
    this.sourceTitle,
    this.sourceId,
    this.sourceLicense,
    this.sourceMatch,
    this.sourceSnapshot,
    this.sourceLicenseUrl,
    this.siteAddressEvidence,
    this.precision,
    this.verifiedPurpose = false,
    this.value,
  });
  final bool aiFound, sourceReported, verifiedPurpose;
  final String? value;
  bool get needsLabel => aiFound || sourceReported || verifiedPurpose;
  bool get searchSnippet =>
      sourceMatch == 'yandex_search_snippet' ||
      ['search_snippet', 'search_snippet_title'].contains(precision);
  final Uri? source;
  final String? sourceTitle, sourceId, sourceLicense, sourceMatch;
  final DateTime? sourceSnapshot;
  final Uri? sourceLicenseUrl;
  final String? siteAddressEvidence;
  final String? precision;
  static Uri? _safeLicense(Object? raw) {
    final uri = raw is String ? Uri.tryParse(raw) : null;
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? uri
        : null;
  }

  static String canonicalField(String key) => switch (key) {
    'year' || 'construction_year' => 'years',
    _ => key,
  };
  // Keep the site evidence separate from the generic researcher parser.
  // The backend binds the observation to the exact frozen feature. A malformed
  // or unknown source must not gain a display-only address by parsing.
  static ResearchFact? samuiPlaceAddress(dynamic raw, String? featureId, Object? scope) {
    if (raw is! Map || raw['address'] is! Map) return null;
    final claim = raw['address'] as Map;
    final source = claim['source'];
    if (claim['evidence'] == 'reviewed_operator_site_address') {
      // This is a server-owned typed public-place observation, not a generic
      // search result. The backend verifies its exact source and association.
      // Validate the structure here without duplicating its record catalogue.
      if (scope != 'site' ||
          !RegExp(r'^samui-osm-(way|relation)-[1-9][0-9]*$').hasMatch(featureId ?? '') ||
          claim['confidence'] != 'source_reported' ||
          claim['verified'] != false ||
          _siteDate(claim['checked_at']) == null ||
          claim['precision'] != 'associated_site_address' ||
          !_siteText(claim['value']) ||
          source is! Map ||
          !_siteText(source['title']) ||
          source['source_id'] is! String ||
          !RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,127}$').hasMatch(source['source_id'] as String) ||
          !const {
            'operator_osm_poi_inside',
            'operator_osm_named_footprint',
            'operator_osm_poi_near',
          }.contains(source['match']) ||
          source['license'] != null ||
          source['license_url'] != null) {
        return null;
      }
      final url = _siteURL(source['url']);
      final snapshot = _siteDate(source['snapshot']);
      if (url == null || snapshot == null) return null;
      return ResearchFact(
        aiFound: false,
        sourceReported: true,
        value: claim['value'] as String,
        source: url,
        sourceTitle: source['title'] as String,
        sourceId: source['source_id'] as String,
        sourceMatch: source['match'] as String,
        sourceSnapshot: snapshot,
        precision: 'associated_site_address',
        siteAddressEvidence: 'reviewed_operator_site_address',
      );
    }
    if (claim['confidence'] != 'source_reported' ||
        claim['verified'] != false ||
        claim['evidence'] != 'source_dataset' ||
        claim['precision'] != 'associated_site_address' ||
        source is! Map ||
        source['url'] != 'https://docs.overturemaps.org/blog/2026/12/16/release-notes/' ||
        source['license'] != 'CDLA-Permissive-2.0' ||
        source['license_url'] != 'https://cdla.dev/permissive-2-0/' ||
        source['title'] != 'Overture Maps Places' ||
        source['snapshot'] != '2026-12-16' ||
        source['source_id'] is! String ||
        !RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$')
            .hasMatch(source['source_id'] as String) ||
        !const {
          'same_name_inside', 'same_name_near',
          'osm_poi_same_name_inside', 'osm_poi_same_name_near',
        }.contains(source['match'])) return null;
    final fact = parseMap({'address': claim}, sourceReportedOnly: true)['address'];
    return fact?.value?.trim().isNotEmpty == true ? fact : null;
  }

  static bool _siteText(Object? value) =>
      value is String && value.trim().isNotEmpty &&
      value.codeUnits.every((c) => c >= 32 && c != 127);

  static DateTime? _siteDate(Object? raw) {
    if (raw is! String || !RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(raw))
      return null;
    final date = DateTime.tryParse('${raw}T00:00:00Z');
    return date != null && date.toIso8601String().startsWith('${raw}T') ? date : null;
  }

  static Uri? _siteURL(Object? raw) {
    if (raw is! String || raw.codeUnits.any((c) => c <= 32 || c == 92 || c == 127) ||
        RegExp(r'^https://[^/?#]*@', caseSensitive: false).hasMatch(raw)) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' || !uri.hasAuthority ||
        uri.userInfo.isNotEmpty || uri.authority.contains('@') ||
        (uri.hasPort && uri.port != 443)) return null;
    // A public DNS name, not an IP literal, local host, or private-network
    // pseudo-domain. This is only a source link; no client-side retrieval.
    if (!RegExp(r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+(?:[a-z]{2,63}|xn--[a-z0-9-]{2,59})$')
        .hasMatch(uri.host) ||
        const {'localhost', 'local', 'internal', 'invalid', 'test', 'example', 'onion', 'lan', 'home'}
            .contains(uri.host.split('.').last)) return null;
    return uri;
  }

  static Map<String, ResearchFact> parseMap(
    dynamic raw, {
    bool sourceReportedOnly = false,
  }) {
    if (raw is! Map) return const {};
    final facts = <String, ResearchFact>{};
    for (final entry in raw.entries) {
      if (entry.key is! String || entry.value is! Map) continue;
      final field = canonicalField(entry.key as String);
      if (!const {
        'name',
        'address',
        'purpose',
        'original_purpose',
        'architect',
        'years',
        'style',
        'imported_name',
        'imported_address',
        'historical_address',
        'historical_secondary_use',
      }.contains(field))
        continue;
      final data = entry.value as Map;
      final confidence = data['confidence'];
      final source = data['source'];
      final snippet =
          data['precision'] == 'search_snippet' ||
          data['precision'] == 'search_snippet_title' ||
          source is Map && source['match'] == 'yandex_search_snippet';
      final sourceReported = confidence == 'source_reported' && !snippet;
      if (sourceReportedOnly &&
          !sourceReported &&
          !(snippet && confidence == 'ai_found' && data['verified'] == false) &&
          !(const ['purpose', 'original_purpose'].contains(field) &&
              confidence == 'verified' &&
              data['verified'] == true))
        continue;
      if ((field.startsWith('imported_') || field.startsWith('historical_')) &&
          !sourceReported)
        continue;
      final aiFound = confidence == 'ai_found' || data['verified'] == false;
      // An explicit unrecognised confidence is not a verified claim.
      final uncertain =
          !sourceReported &&
          (snippet ||
              aiFound ||
              (confidence is String && confidence != 'verified'));
      final uri = source is Map
          ? Uri.tryParse(source['url']?.toString() ?? '')
          : null;
      final valid =
          uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty;
      facts[field] = ResearchFact(
        aiFound: uncertain,
        value: data['value'] is String ? data['value'] as String : null,
        sourceReported: sourceReported,
        verifiedPurpose:
            const ['purpose', 'original_purpose'].contains(field) &&
            confidence == 'verified' &&
            data['verified'] == true &&
            !snippet &&
            valid,
        precision: data['precision'] is String
            ? data['precision'] as String
            : null,
        sourceLicenseUrl: source is Map
            ? _safeLicense(source['license_url'])
            : null,
        source: valid ? uri : null,
        sourceTitle: source is Map && source['title'] is String
            ? source['title'] as String
            : null,
        sourceId: source is Map && source['source_id'] is String
            ? source['source_id'] as String
            : null,
        sourceLicense: source is Map && source['license'] is String
            ? source['license'] as String
            : null,
        sourceMatch: source is Map && source['match'] is String
            ? source['match'] as String
            : null,
        sourceSnapshot: source is Map && source['snapshot'] is String
            ? DateTime.tryParse(source['snapshot'] as String)
            : null,
      );
    }
    return Map.unmodifiable(facts);
  }
}

/// What a building is used for.
class HousePurpose {
  const HousePurpose({
    this.now = '',
    this.was = '',
    this.ai = false,
    this.sources = const [],
    this.buildingFacts = const {},
    this.hasCanonicalFacts = false,
  });

  factory HousePurpose.fromJson(Map<String, dynamic> json) {
    final hasCanonical = json['building_facts'] is Map;
    final facts = BuildingFact.parseMap(json['building_facts']);
    return HousePurpose(
      buildingFacts: facts,
      hasCanonicalFacts: hasCanonical,
      now: hasCanonical
          ? facts['purpose']?.value ?? ''
          : json['now'] as String? ?? '',
      was: hasCanonical
          ? facts['original_purpose']?.value ?? ''
          : json['was'] as String? ?? '',
      ai: json['ai'] as bool? ?? false,
      sources: [
        for (final source in json['sources'] as List? ?? const [])
          if (source is String)
            if (Uri.tryParse(source) case final page?
                when (page.isScheme('https') || page.isScheme('http')) &&
                    page.host.isNotEmpty &&
                    page.userInfo.isEmpty)
              page,
      ],
    );
  }
  final Map<String, BuildingFact> buildingFacts;
  final bool hasCanonicalFacts;
  BuildingFact? accuracy(String field) => hasCanonicalFacts
      ? buildingFacts[BuildingFact.canonicalField(field)] ??
            const BuildingFact()
      : null;

  /// The present use, or the latest known one. May be empty.
  final String now;

  /// The original use, if it is known and differs. May be empty.
  final String was;

  /// Whether an AI found it on the pages in [sources].
  final bool ai;
  final List<Uri> sources;
}

enum PurposeStatus {
  ready,

  /// The AI is searching: ask again in a few seconds.
  searching,

  /// Nobody has asked the AI yet.
  absent,

  /// Not known, and no use to ask now.
  unavailable,
  signIn,
  limited,
  paused,
  intentRequired,
  failed,
}

/// The names in [HouseData.architect].
List<String> architectNames(String architects) => [
  for (final name in architects.split(RegExp('[,;]')))
    if (name.trim().isNotEmpty) name.trim(),
];

/// False for what the dataset writes in place of a name: a standard design
/// («ТП серия 137») or an unknown architect. The backend has the same rule.
bool hasWorks(String architect) => !RegExp(
  r'^(тп([^а-яё]|$)|не ?установлен|неизвест)',
  caseSensitive: false,
  unicode: true,
).hasMatch(architect);

/// A building and the ones closest to it.
class HouseSurroundings {
  const HouseSurroundings({required this.house, required this.nearby});

  final HouseData house;

  /// From the nearest to the farthest.
  final List<NearbyHouse> nearby;
}

class NearbyHouse {
  const NearbyHouse({required this.house, required this.distance});

  final HouseData house;

  /// In metres.
  final int distance;
}

enum IllustrationStatus {
  ready,

  /// Ask again in a few seconds.
  drawing,

  /// Nobody has asked for the drawing yet.
  absent,

  /// Too little is known about the building to draw it.
  unknown,

  /// Only a visitor who has signed in may start a new drawing.
  signIn,

  /// No more new drawings today.
  limited,

  /// No more new drawings today for this visitor.
  visitorLimited,

  /// The server refused a write without fresh explicit intent.
  intentRequired,

  /// Ordinary generation is temporarily paused during the closed pilot.
  nightPaused,
  failed,
}

/// What the backend does to make a drawing, in this order. The names are those
/// of the API.
enum IllustrationStage { queued, searching, studying, reviewing, painting }

class IllustrationAnswer {
  const IllustrationAnswer(
    this.status, {
    this.picture,
    this.stage = IllustrationStage.queued,
  });

  final IllustrationStatus status;

  /// Set when the drawing is ready.
  final Uint8List? picture;

  /// Means something only while the backend is drawing.
  final IllustrationStage stage;
}

/// How a drawing was made.
class IllustrationStory {
  const IllustrationStory({
    required this.prompt,
    required this.unique,
    required this.photos,
    this.approximate = false,
    this.geometryOnly = false,
    this.approximateGeometry,
    this.sources = const [],
    this.sourceFacts = const {},
  });

  factory IllustrationStory.fromJson(Map<String, dynamic> json) =>
      IllustrationStory(
        prompt: json['prompt'] as String,
        unique: json['unique'] as String? ?? '',
        photos: json['photos'] as int? ?? 0,
        approximate: json['approximate'] == true,
        geometryOnly: json['approximate'] == true && json['geometry_only'] == true,
        approximateGeometry: json['approximate'] == true && json['geometry_only'] == true &&
            const {'compact_outline', 'elongated_outline', 'multiple_outline', 'legacy_catalog'}
                .contains(json['approximate_geometry'])
            ? json['approximate_geometry'] as String : null,
        sourceFacts: json['approximate'] == true && json['geometry_only'] != true
            ? ResearchFact.parseMap(json['source_facts'])
            : const {},
        sources: [
          if (json['sources'] case final List entries)
            for (final entry in entries.whereType<String>().take(20))
              if (Uri.tryParse(entry) case final Uri uri
                  when uri.scheme == 'https' &&
                      uri.host.isNotEmpty &&
                      uri.userInfo.isEmpty)
                uri,
        ],
      );

  final String prompt;

  /// What sets the building apart from the others. May be empty.
  final String unique;

  /// Number of photos from the internet that the AI looked at.
  final int photos;
  final bool approximate, geometryOnly;
  final String? approximateGeometry;
  final List<Uri> sources;
  final Map<String, ResearchFact> sourceFacts;
}

/// Why the drawings were not removed.
enum ResetProblem { wrongCode, turnedOff, failed }

/// A verified pointer to a source page is not a verified photograph or
/// permission to display/generate it. It never enters an image provider.
class HousePhotoReference {
  const HousePhotoReference(this.page, this.subjectStatus, this.licenseStatus,
      {this.title, this.discoveryOnly = true, this.metadataAttribution});
  final Uri page;
  final String subjectStatus, licenseStatus;
  final String? title;
  final bool discoveryOnly;
  final Uri? metadataAttribution;

  static Uri? safeSource(Object? raw) {
    if (raw is! String || raw.length > 2048) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' ||
        uri.host != 'commons.wikimedia.org' || uri.userInfo.isNotEmpty ||
        uri.hasPort || uri.hasQuery || uri.hasFragment ||
        uri.pathSegments.length != 2 || uri.pathSegments.first != 'wiki' ||
        !uri.pathSegments.last.startsWith('File:') ||
        uri.pathSegments.last.length <= 5) return null;
    return uri;
  }

  static HousePhotoReference? parse(Object? raw) {
    if (raw is! Map ||
        !const {'published', 'metadata_exact_unverified_visual'}
            .contains(raw['subject_status']) ||
        !const {'recorded', 'unverified'}.contains(raw['license_status']))
      return null;
    final page = safeSource(raw['source_page']);
    if (page == null) return null;
    final title = raw['source_title'];
    return HousePhotoReference(page, raw['subject_status'] as String,
        raw['license_status'] as String,
        title: title is String && title.length <= 300 ? title : null,
        discoveryOnly: raw['discovery_only'] != false,
        metadataAttribution: raw['evidence'] == 'wlm_exact_address_point' &&
            raw['source_attribution_license'] == 'CC BY-SA 4.0' &&
            raw['source_attribution_license_url'] ==
                'https://creativecommons.org/licenses/by-sa/4.0/'
            ? Uri.parse('https://creativecommons.org/licenses/by-sa/4.0/')
            : null);
  }

  static HousePhotoReference? unverifiedPhoto(Map raw) {
    final page = safeSource(raw['page']);
    return page == null ? null : HousePhotoReference(
        page, 'metadata_exact_unverified_visual', 'unverified');
  }

  bool get published => subjectStatus == 'published' &&
      licenseStatus == 'recorded' && !discoveryOnly;
}

/// A published photo with its original source attribution.
class HousePhoto {
  /// A copy kept in the app; [file] is its percent-encoded name on Commons.
  const HousePhoto({
    required String this.asset,
    required String file,
    required this.author,
    required this.license,
  }) : url = null,
       _page = 'https://commons.wikimedia.org/wiki/File:$file',
       licenseUrl = null,
       captureDate = null,
       visualScope = null,
       currentAppearanceVerified = null;

  /// A published photo served by the backend's exact media proxy.
  HousePhoto.fromJson(Map<String, dynamic> json)
    : asset = null,
      url = json['url'] as String,
      _page = json['page'] as String,
      author = json['author'] as String,
      license = json['license'] as String,
      licenseUrl = _safeLicenseUrl(json['license_url']),
      captureDate = _safeCaptureDate(json['capture_date']),
      visualScope = _safeMetadataText(json['visual_scope'], 300),
      currentAppearanceVerified = json['current_appearance_verified'] is bool
          ? json['current_appearance_verified'] as bool
          : null;

  /// Either this or [url] is set.
  final String? asset;
  final String? url;
  final String _page;
  final String author;
  final String license;
  final Uri? licenseUrl;

  /// The source's verbatim capture date or period. It is not the date of
  /// verification, nor proof of a building's current appearance.
  final String? captureDate;
  /// Which part or historical context of the subject is actually visible.
  final String? visualScope;
  final bool? currentAppearanceVerified;

  /// The source can give a date of an uploaded file rather than capture.
  /// New reviewed entries explicitly mark this ambiguity in their scope.
  /// Preserve the old capture label where the source actually states it.
  String? get captureDateLabel {
    final date = captureDate;
    if (date == null) return null;
    final uncertain = visualScope?.contains('может быть датой загрузки') == true;
    return '${uncertain ? 'Дата по источнику' : 'Дата съёмки по источнику'}: $date';
  }
  static String? _safeCaptureDate(Object? raw) => _safeMetadataText(raw, 100);

  static String? _safeMetadataText(Object? raw, int maxLength) {
    if (raw is! String) return null;
    final value = raw.trim();
    return value.isNotEmpty && value.length <= maxLength &&
            !RegExp(r'[\x00-\x1F\x7F]').hasMatch(value)
        ? value
        : null;
  }

  static Uri? _safeLicenseUrl(Object? raw) {
    final uri = raw is String ? Uri.tryParse(raw) : null;
    if (uri == null ||
        uri.scheme != 'https' ||
        ![
          'creativecommons.org',
          'www.creativecommons.org',
        ].contains(uri.host) ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasQuery ||
        uri.hasFragment ||
        !['licenses', 'publicdomain'].contains(uri.pathSegments.firstOrNull))
      return null;
    return uri;
  }

  /// Describes the photo and links to the text of its licence.
  Uri get page => Uri.parse(_page);

  /// Individual, publicly attributed Domofoto page. This does not accept
  /// a raw image URL, catalogue page or external discovery candidate.
  static bool isReviewedDomofotoPage(Uri? uri) => uri != null &&
      uri.scheme == 'https' && const {'domophoto.ru', 'xn--d1aqfbaa1ao.xn--p1ai'}.contains(uri.host) &&
      uri.userInfo.isEmpty && !uri.hasPort && !uri.hasQuery && !uri.hasFragment &&
      RegExp(r'^/photo/[1-9][0-9]{0,9}/$').hasMatch(uri.path);

  // The only newly approved source contract is the reviewed, attributed
  // Domofoto wave with this recorded license. Leave every existing Commons
  // publication and its separate discovery rules unchanged.
  static bool isReviewedDomofotoMetadata(Uri? page, Object? license, Object? licenseUrl) =>
      isReviewedDomofotoPage(page) && license == 'CC BY-SA 4.0' &&
      licenseUrl == 'https://creativecommons.org/licenses/by-sa/4.0/';

  bool get isReviewedDomofoto => isReviewedDomofotoMetadata(
      Uri.tryParse(_page), license, licenseUrl?.toString());

  String get credit => '$author, $license, ${isReviewedDomofotoPage(Uri.tryParse(_page)) ? 'Домофото' : 'Викисклад'}';
}
