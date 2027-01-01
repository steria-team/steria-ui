import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;

import '../city/city_identity.dart';
import 'building_fact.dart';
import 'house_data.dart';
import 'house_repository.dart';

enum BuildingResearchStatus {
  notTried,
  queued,
  running,
  known,
  partial,
  notFound,
  failed,
  unknown;

  static BuildingResearchStatus? parse(Object? value) => switch (value) {
    'not_tried' => notTried,
    'queued' => queued,
    'running' => running,
    'known' => known,
    'partial' => partial,
    'not_found' => notFound,
    'failed' => failed,
    'unknown' => unknown,
    _ => null,
  };

  bool get active => this == queued || this == running;
}

/// Exact stable identity. Never identify a place/tenant by its display name.
class BuildingResearchIdentity {
  const BuildingResearchIdentity(this.city, this.id);
  final String city, id;
  String get key => 'building-research:$city/$id';

  static BuildingResearchIdentity? of(HouseData house) {
    if (!CityIdentity.ids.contains(house.cityId)) return null;
    final feature = house.featureId;
    if (CityIdentity.isExactFeature(house.cityId, feature)) {
      return BuildingResearchIdentity(house.cityId, feature!);
    }
    if (house.cityId != 'spb' || house.legacyIdentityAmbiguous) return null;
    final id = house.legacyId;
    // A drawing or purpose route is a media/workflow link, not identity
    // evidence. The historical adjacent-mansion seed demonstrates why.
    if (id == null || !RegExp(r'^[a-f0-9]{16}$').hasMatch(id)) return null;
    return BuildingResearchIdentity('spb', id);
  }
}

class BuildingResearchAnswer {
  const BuildingResearchAnswer({
    required this.status,
    required this.stage,
    required this.available,
    this.reason,
    this.jobId,
    this.facts = const {},
    this.found = const [],
    this.missing = const [],
    this.filtered = const [],
    this.accuracy,
    this.remaining,
    this.globalRemaining,
    this.owner = false,
    this.resetAt,
    this.searchedAt,
    this.entryAvailable = false,
    this.freeStatus,
    this.autoStatus,
    this.autoImageStatus,
    this.entryReason,
    this.entryStage,
    this.factsRevision,
  });

  final BuildingResearchStatus status;
  final String stage;
  final bool available;
  final String? reason, jobId;
  final Map<String, BuildingFact> facts;
  final List<String> found, missing, filtered;
  final String? accuracy;
  final int? remaining, globalRemaining;
  final bool owner;
  final DateTime? resetAt, searchedAt;
  final bool entryAvailable;
  final String? freeStatus, autoStatus, autoImageStatus, entryReason, entryStage, factsRevision;
  bool get imageActive => const {'waiting_facts', 'photo_searching', 'reserved', 'running'}.contains(autoImageStatus);
  bool get imageReady => const {'completed', 'cached', 'ready_photo'}.contains(autoImageStatus);
  bool get entryActive => freeStatus == 'running' ||
      const {'reserved', 'running'}.contains(autoStatus) || imageActive;
  bool get entryUnknown => freeStatus == 'unknown' || autoStatus == 'unknown' || autoImageStatus == 'unknown';
  bool get entryFinished => const {'known', 'not_found', 'failed', 'unsupported'}.contains(freeStatus) ||
      const {'completed', 'failed'}.contains(autoStatus) || imageReady;

  static BuildingResearchAnswer? parse(
    Object? raw,
    BuildingResearchIdentity expected, {
    String? expectedAccuracy,
  }) {
    if (raw is! Map ||
        raw['city'] != expected.city ||
        (raw['requested_id'] ?? raw['id']) != expected.id ||
        raw['search_available'] is! bool)
      return null;
    final accuracy = raw['accuracy'];
    if (accuracy != null &&
        (!const {'strict', 'balanced', 'expanded'}.contains(accuracy) ||
            (expectedAccuracy != null && accuracy != expectedAccuracy))) {
      return null;
    }
    final status = BuildingResearchStatus.parse(raw['status']);
    if (status == null) return null;
    final reason =
        raw['reason'] is String && (raw['reason'] as String).isNotEmpty
        ? raw['reason'] as String
        : null;
    List<String> fields(Object? value) => value is List
        ? [
            for (final field in value)
              if (field is String && BuildingFact.fields.contains(field)) field,
          ]
        : const [];
    int? count(Object? value) => value is int && value >= 0 ? value : null;
    final quota = raw['quota'] is Map ? raw['quota'] as Map : const {};
    String? typed(Object? value, Set<String> allowed) =>
        value is String && allowed.contains(value) ? value : null;
    return BuildingResearchAnswer(
      status: status,
      stage: raw['stage'] is String ? raw['stage'] as String : '',
      available: raw['search_available'] == true,
      reason: reason,
      jobId: raw['job_id'] is String && (raw['job_id'] as String).isNotEmpty
          ? raw['job_id'] as String
          : null,
      facts: BuildingFact.parseMap(raw['building_facts']),
      found: fields(raw['found_fields']),
      missing: fields(raw['missing_fields']),
      filtered: fields(raw['filtered_fields']),
      accuracy: accuracy as String?,
      remaining: count(quota['remaining']),
      globalRemaining: count(quota['global_remaining']),
      owner: quota['owner'] == true,
      entryAvailable: raw['entry_available'] == true,
      freeStatus: typed(raw['free_status'], const {
        'not_tried', 'running', 'known', 'not_found', 'failed', 'unknown', 'unavailable', 'unsupported',
      }),
      autoStatus: typed(raw['auto_status'], const {
        'not_tried', 'reserved', 'running', 'completed', 'failed', 'unknown', 'disabled', 'ineligible',
      }),
      autoImageStatus: typed(raw['auto_image_status'], const {
        'not_tried', 'reserved', 'completed', 'failed', 'unknown', 'disabled',
        'waiting_facts', 'photo_searching', 'running', 'photo_lookup_pending', 'photo_lookup_failed',
        'ready_photo', 'ineligible', 'cached', 'photo_not_found', 'photo_lookup_not_supported',
      }),
      entryReason: raw['entry_reason'] is String ? raw['entry_reason'] as String : null,
      entryStage: raw['entry_stage'] is String ? raw['entry_stage'] as String : null,
      factsRevision: raw['facts_revision'] is String &&
          RegExp(r'^[A-Za-z0-9:_-]{1,128}$').hasMatch(raw['facts_revision'] as String)
          ? raw['facts_revision'] as String : null,
      searchedAt: raw['searched_at'] is String
          ? DateTime.tryParse(raw['searched_at'] as String)
          : null,
      resetAt: quota['reset_at'] is String
          ? DateTime.tryParse(quota['reset_at'] as String)
          : null,
    );
  }
}

class BuildingResearchRepository {
  const BuildingResearchRepository();

  Future<BuildingResearchAnswer> read(
    BuildingResearchIdentity identity, {
    String? session,
    String accuracy = 'balanced',
  }) async => _request(identity, session: session, write: false, accuracy: accuracy);

  Future<BuildingResearchAnswer> start(
    BuildingResearchIdentity identity, {
    required String session,
    String accuracy = 'balanced',
  }) async {
    if (session.isEmpty) throw const FormatException('missing session');
    return _request(identity, session: session, write: true, accuracy: accuracy);
  }

  /// One genuine card entry; the server owns free-first admission and any
  /// separately authorized administrator fallback. This is not the paid
  /// explicit search endpoint and cannot request a particular provider.
  Future<BuildingResearchAnswer> enter(
    BuildingResearchIdentity identity, {
    String? session,
    String accuracy = 'balanced',
  }) => _request(identity, session: session, write: false,
      entry: true, accuracy: accuracy);

  Future<BuildingResearchAnswer> _request(
    BuildingResearchIdentity identity, {
    String? session,
    required bool write,
    bool entry = false,
    required String accuracy,
  }) async {
    // Identity consists of known city and bounded opaque identifier.
    if (!const {
          'spb',
          'samui',
          'msk',
          'bangkok',
          'nyc',
        }.contains(identity.city) ||
        !RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(identity.id) ||
        !const {'strict', 'balanced', 'expanded'}.contains(accuracy))
      throw const FormatException('invalid identity or accuracy');
    final uri = Uri.parse(HouseRepository.baseUrl)
        .resolve('/v1/building-research/${identity.id}${entry ? '/entry' : ''}')
        .replace(queryParameters: {'city': identity.city, 'accuracy': accuracy});
    final headers = {
      if (session != null) 'Authorization': 'Bearer $session',
      if (write) 'X-Steria-Intent': 'explicit-search',
      if (entry) 'X-Steria-Intent': 'card-open',
    };
    final result =
        await (write || entry
                ? http.post(uri, headers: headers)
                : http.get(uri, headers: headers))
            .timeout(const Duration(seconds: 10));
    // A typed admission refusal can still convey authoritative state. Never
    // treat an untyped error/timeout as an empty or successful search.
    if (![
      200,
      202,
      401,
      403,
      404,
      409,
      428,
      429,
      503,
    ].contains(result.statusCode))
      throw const FormatException('research response unavailable');
    final answer = BuildingResearchAnswer.parse(
      json.decode(utf8.decode(result.bodyBytes)),
      identity,
      expectedAccuracy: accuracy,
    );
    if (answer == null)
      throw const FormatException('invalid research response');
    return answer;
  }
}

/// Address provenance is projected like other fields. The stable city/ID
/// and physical coordinates, not the display address, identify a building.
const researchProjectionFields = {
  'address', 'purpose', 'original_purpose', 'years', 'architect', 'style',
};

bool _expandedOnly(BuildingFactSource source) =>
    source.confidence == BuildingFactConfidence.aiFound &&
    const {'source_qualified_period', 'source_expanded_literal'}
        .contains(source.precision);

bool _hideSource(BuildingFactSource source, {
  required bool strict,
  required bool balanced,
}) => strict
    ? !const {
        BuildingFactConfidence.verified,
        BuildingFactConfidence.sourceReported,
        BuildingFactConfidence.mapDerived,
      }.contains(source.confidence) || source.searchSnippet
    : balanced && _expandedOnly(source);

bool _hidePrimary(BuildingFact fact, {
  required bool strict,
  required bool balanced,
  bool serverFiltered = false,
}) {
  if (fact.confidence != BuildingFactConfidence.aiFound) return false;
  if (strict || serverFiltered) return true;
  if (!balanced) return false;
  final matching = fact.sources.where((source) => source.value == fact.value);
  return matching.isNotEmpty && matching.every(_expandedOnly);
}

/// Strict excludes new unverified AI claims; balanced excludes the literal
/// expanded-only claims. Keep catalogue/map claims with their status, and
/// never leak a withheld alternative through the source sheet.
BuildingFact projectResearchMode(BuildingFact fact, {
  bool strict = false,
  bool balanced = false,
  bool serverFiltered = false,
}) {
  if (!strict && !balanced && !serverFiltered) return fact;
  final permitted = fact.sources.where((source) =>
      !_hideSource(source, strict: strict, balanced: balanced) &&
      !(serverFiltered && const {
        BuildingFactConfidence.aiFound,
        BuildingFactConfidence.unknown,
        BuildingFactConfidence.conflict,
      }.contains(source.confidence))).toList(growable: false);
  if (_hidePrimary(fact, strict: strict, balanced: balanced,
      serverFiltered: serverFiltered)) {
    final verified = permitted.where((source) =>
        source.confidence == BuildingFactConfidence.verified).toList();
    return verified.isNotEmpty && fact.conflict
        ? BuildingFact(confidence: BuildingFactConfidence.conflict,
            conflict: true, checkedAt: fact.checkedAt, sources: verified)
        : const BuildingFact();
  }
  if (fact.confidence == BuildingFactConfidence.conflict &&
      permitted.isEmpty && (fact.sources.isNotEmpty || serverFiltered))
    return const BuildingFact();
  return BuildingFact(
    value: fact.value,
    confidence: fact.confidence,
    conflict: fact.conflict,
    checkedAt: fact.checkedAt,
    sources: permitted,
  );
}

/// Also catches a cached expanded ordinary card or an older server which
/// ignores the mode. This is a display filter, not a search/retry instruction.
Set<String> filteredResearchFields(
  HouseData house,
  Map<String, BuildingFact> incoming, {
  bool strict = false,
  bool balanced = false,
  Set<String> serverFiltered = const {},
}) => {
  ...serverFiltered,
  for (final entry in [...house.buildingFacts.entries, ...incoming.entries])
    if (researchProjectionFields.contains(entry.key) &&
        (_hidePrimary(entry.value, strict: strict, balanced: balanced) ||
            entry.value.sources.any((source) =>
                _hideSource(source, strict: strict, balanced: balanced))))
      entry.key,
};

Set<String> strictFilteredResearchFields(
  HouseData house, Map<String, BuildingFact> incoming,
) => filteredResearchFields(house, incoming, strict: true);

/// Overlay server-owned building facts without changing media eligibility,
/// exact identity, geometry, or cached drawings. Missing response fields are
/// not fabricated, a rejected identity never reaches here.
HouseData applyBuildingResearch(
  HouseData house,
  HousePurpose? previousPurpose,
  Map<String, BuildingFact> incoming, {
  bool strict = false,
  bool balanced = false,
  Set<String> serverFiltered = const {},
}) {
  final filtered = filteredResearchFields(house, incoming,
      strict: strict, balanced: balanced, serverFiltered: serverFiltered);
  if (incoming.isEmpty && filtered.isEmpty) return house;
  final facts = <String, BuildingFact>{
    for (final entry in house.buildingFacts.entries)
      entry.key: researchProjectionFields.contains(entry.key)
          ? projectResearchMode(entry.value,
              strict: strict, balanced: balanced,
              // The server says no value survives; a stale ordinary-card
              // AI claim must not be resurrected by the merge below.
              serverFiltered: serverFiltered.contains(entry.key))
          : entry.value,
  };
  // Older legacy catalogue fields lack individual evidence. Keep their
  // existing values if a genuinely partial envelope has omitted them; do
  // not mark them independently verified.
  if (!house.hasCanonicalFacts) {
    final legacy = <String, String?>{
      'name': house.name,
      'address': house.address,
      'architect': house.architect,
      'style': house.style,
      'years': house.year,
      'purpose': previousPurpose?.now ?? house.purpose?.now,
      'original_purpose': previousPurpose?.was ?? house.purpose?.was,
    };
    for (final item in legacy.entries) {
      if ((!facts.containsKey(item.key) ||
              ((strict || balanced || serverFiltered.isNotEmpty) &&
                  filtered.contains(item.key) &&
                  facts[item.key]?.value == null &&
                  facts[item.key]?.conflict != true)) &&
          item.value?.trim().isNotEmpty == true) {
        final purpose = previousPurpose ?? house.purpose;
        final purposeField =
            item.key == 'purpose' || item.key == 'original_purpose';
        final legacyFact = house.fact(item.key);
        final confidence = legacyFact?.aiFound == true ||
                (purposeField && purpose?.ai == true)
            ? BuildingFactConfidence.aiFound
            : BuildingFactConfidence.sourceReported;
        facts[item.key] = BuildingFact(
          value: item.value,
          confidence: confidence,
          sources: [
            if (legacyFact != null &&
                (legacyFact.source != null || legacyFact.sourceTitle != null))
              BuildingFactSource(
                value: legacyFact.value ?? item.value,
                url: legacyFact.source,
                title: legacyFact.sourceTitle,
                confidence: confidence,
                license: legacyFact.sourceLicense,
                licenseUrl: legacyFact.sourceLicenseUrl,
                match: legacyFact.sourceMatch,
                snapshot: legacyFact.sourceSnapshot,
                precision: legacyFact.precision,
              ),
            if (purposeField)
              for (final source in purpose?.sources ?? const <Uri>[])
                BuildingFactSource(
                  value: item.value,
                  url: source,
                  confidence: confidence,
                ),
          ],
        );
      }
    }
  }
  for (final entry in incoming.entries) {
    final previous = facts[entry.key];
    final next = researchProjectionFields.contains(entry.key)
        ? projectResearchMode(entry.value, strict: strict, balanced: balanced,
            serverFiltered: serverFiltered.contains(entry.key))
        : entry.value;
    // Keep the catalogue's established value when the server explicitly
    // reports competing claims. Its actual evidence remains available in
    // the one reliability disclosure; a conflict is not an automatic edit.
    if (previous != null && previous.value != null && next.conflict &&
        next.value != previous.value) {
      facts[entry.key] = BuildingFact(
        value: previous.value,
        confidence: previous.confidence,
        conflict: true,
        checkedAt: next.checkedAt ?? previous.checkedAt,
        sources: [...previous.sources, ...next.sources],
      );
      continue;
    }
    // A partial response must not blank an established source or replace it
    // with a new unverified guess. A server-declared conflict remains visible.
    if (previous != null &&
        (previous.value != null || previous.conflict) &&
        !next.conflict &&
        (next.value == null ||
            (next.value != previous.value &&
                next.confidence == BuildingFactConfidence.aiFound))) {
      continue;
    }
    facts[entry.key] = next;
  }
  final purpose = HousePurpose(
    now: facts['purpose']?.value ?? '',
    was: facts['original_purpose']?.value ?? '',
    buildingFacts: facts,
    hasCanonicalFacts: true,
  );
  String? value(String field, String? old) =>
      facts.containsKey(field) ? facts[field]?.value : old;
  final address = value('address', house.address) ?? '';
  final name =
      value('name', house.name) ?? (address.isEmpty ? 'Здание' : address);
  return HouseData(
    name: name,
    address: address,
    city: house.city,
    cityId: house.cityId,
    featureId: house.featureId,
    districtId: house.districtId,
    legacyId: house.legacyId,
    legacyIdentityAmbiguous: house.legacyIdentityAmbiguous,
    openedFromShare: house.openedFromShare,
    architect: value('architect', house.architect),
    style: value('style', house.style),
    year: value('years', house.year),
    photo: house.photo,
    photoReference: house.photoReference,
    illustration: house.illustration,
    illustrationBeta: house.illustrationBeta,
    illustrationApproximate: house.illustrationApproximate,
    illustrationApproximateAvailable: house.illustrationApproximateAvailable,
    illustrationApproximateReason: house.illustrationApproximateReason,
    illustrationApproximateGeometryOnly: house.illustrationApproximateGeometryOnly,
    illustrationApproximateGeometry: house.illustrationApproximateGeometry,
    purpose: purpose,
    purposeUrl: house.purposeUrl,
    lat: house.lat,
    lon: house.lon,
    researchFacts: house.researchFacts,
    buildingFacts: Map.unmodifiable(facts),
    hasCanonicalFacts: true,
  );
}
