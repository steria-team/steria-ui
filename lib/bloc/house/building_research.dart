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

  /// Defensive client projection for a public stored read. Even stale owner
  /// flags cannot become a job, quota, history or polling state.
  BuildingResearchAnswer asPublicRead() => BuildingResearchAnswer(
    status: const {BuildingResearchStatus.known, BuildingResearchStatus.partial,
      BuildingResearchStatus.notTried}.contains(status) ? status :
      facts.isEmpty ? BuildingResearchStatus.notTried : BuildingResearchStatus.partial,
    stage: '', available: false, reason: 'public_read_only',
    facts: facts, missing: missing, filtered: filtered, accuracy: accuracy,
  );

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
    List<String> fields(Object? value, {bool searchTargetsOnly = false}) => value is List
        ? [
            for (final field in value)
              if (field is String && BuildingFact.fields.contains(field) &&
                  (!searchTargetsOnly || !const {'osm_start_date_milestone', 'address_candidate'}.contains(field))) field,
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
      found: fields(raw['found_fields'], searchTargetsOnly: true),
      missing: fields(raw['missing_fields'], searchTargetsOnly: true),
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
    return http.publicGuest ? answer.asPublicRead() : answer;
  }
}

/// Address provenance is projected like other fields. The stable city/ID
/// and physical coordinates, not the display address, identify a building.
const researchProjectionFields = {
  'address', 'purpose', 'original_purpose', 'years', 'architect', 'style',
  'heritage_status', 'year_candidate', 'osm_start_date_milestone', 'address_candidate',
};

/// Precision affects architectural evidence, not the exact physical
/// identity used to find and route to a building.
const historicalPrecisionFields = {
  'purpose','original_purpose','years','architect','style','opened','floors','series','heritage_status','condominium_registered','year_candidate','osm_start_date_milestone','address_candidate',
};
bool _precisionField(String field, bool strict) => strict
    ? historicalPrecisionFields.contains(field)
    : researchProjectionFields.contains(field);

bool _probableHeritage(BuildingFactSource source) => const {
  'thai_register_probable_id', 'thai_register_probable_point',
  'mytishchi_register_near',
  'mytishchi_register_unaddressed',
}.contains(source.match);

bool _expandedOnly(BuildingFactSource source) =>
    _probableHeritage(source) ||
    source.confidence == BuildingFactConfidence.aiFound &&
    const {'source_qualified_period', 'source_expanded_literal'}
        .contains(source.precision);

// Match the server's exact, controlled factValueKey aliases. This is a
// display-only conflict key, never fuzzy identity matching or retrieval.
String _strictKey(String? field,String value) {
  final key=value.trim().toLowerCase().replaceAll(RegExp(r'\s+'),' ');
  if (field!='purpose' && field!='original_purpose') return key;
  return switch(key) {
    'museum'||'музей'||'พิพิธภัณฑ์'=>'museum',
    'hotel'||'гостиница'||'отель'||'โรงแรม'=>'hotel',
    'post office'||'почта'||'почтамт'||'ที่ทำการไปรษณีย์'=>'post office',
    'school'||'школа'||'โรงเรียน'=>'school',
    'library'||'библиотека'||'ห้องสมุด'=>'library',
    'hospital'||'больница'||'โรงพยาบาล'=>'hospital',
    'office building'||'office'||'офис'||'офисное здание'=>'office',
    'residential building'||'жилой дом'=>'residential building',
    'warehouse'||'склад'=>'warehouse',
    'theatre'||'theater'||'театр'||'โรงละคร'=>'theatre',
    'church'||'церковь'=>'church',
    'market'||'рынок'=>'market',
    'bank'||'банк'=>'bank',
    'palace'||'дворец'=>'palace',
    _=>key,
  };
}
bool _strictCitation(Uri? url) {
  if(url==null || url.scheme!='https' || url.userInfo.isNotEmpty || url.hasPort) return false;
  final labels=url.host.toLowerCase().split('.');
  if(labels.length<2 || labels.every((part)=>int.tryParse(part)!=null) ||
    const {'local','localhost','internal','lan','home','corp','private','intranet','localdomain','invalid','test','example','onion'}.contains(labels.last) ||
    !labels.every((part)=>RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$').hasMatch(part))) return false;
  final raw=url.toString();
  if(raw.length>900)return false;
  // Verified canonical claims use only these exact server QueryPage
  // exceptions. Other reviewed pack query/fragment claims are not verified.
  return (!url.hasQuery&&!url.hasFragment) ||
    RegExp(r'^https://prawdom\.ru/dom\.php\?hm=[a-z0-9-]{1,60}_[0-9](?:[0-9.-]|%(?:2F|2C|20|[C-F][0-9A-F]|[AB]8)){0,40}$').hasMatch(raw) ||
    RegExp(r'^https://www\.moscowmap\.ru/adress_all\.asp\?dom=[1-9][0-9]{0,8}$').hasMatch(raw);
}
bool _strictSource(BuildingFactSource source) =>
    source.confidence == BuildingFactConfidence.verified &&
    source.verifiedClaim != false && !source.searchSnippet &&
    source.value?.trim().isNotEmpty == true && _strictCitation(source.url);
bool _strictPrimary(BuildingFact fact) => fact.confidence == BuildingFactConfidence.verified &&
    fact.value != null && !fact.searchSnippet &&
    fact.sources.any((source)=>_strictSource(source) && source.value==fact.value);
bool _strictLegacy(ResearchFact? fact,String? value) => fact?.verifiedPurpose == true &&
    fact!.value?.trim() == value?.trim() && value?.trim().isNotEmpty == true &&
    !fact.searchSnippet && _strictCitation(fact.source);

/// The owner counts the old catalogue of Petersburg as verified (1 January
/// 2027). Its rows may come without canonical facts: from the home page and
/// from lists. A purpose is not from the catalogue.
bool petersburgCatalogue(HouseData house, String field) =>
    house.cityId == 'spb' &&
    (house.legacyId != null || house.legacyIdentityAmbiguous) &&
    !house.buildingFacts.containsKey(field) &&
    const {'architect', 'style', 'years'}.contains(field) &&
    house.fact(field) == null;

bool _hideSource(BuildingFactSource source, {
  required bool strict,
  required bool balanced,
}) => strict
    ? !_strictSource(source)
    : balanced && _expandedOnly(source);

bool _hidePrimary(BuildingFact fact, {
  required bool strict,
  required bool balanced,
  bool serverFiltered = false,
}) {
  if (strict) return fact.value != null &&
      !_strictPrimary(fact) ||
      fact.conflict && !fact.sources.any((source) =>
        !_hideSource(source, strict: true, balanced: false));
  if (balanced) {
    final matching = fact.sources.where((source) => source.value == fact.value);
    if (matching.isNotEmpty && matching.every(_probableHeritage)) return true;
  }
  if (fact.confidence != BuildingFactConfidence.aiFound) return false;
  if (serverFiltered) return true;
  if (!balanced) return false;
  final matching = fact.sources.where((source) => source.value == fact.value);
  return matching.isNotEmpty && matching.every(_expandedOnly);
}

/// Strict shows only explicitly verified architectural claims, including
/// verified conflicting sources. Balanced retains its existing literal
/// policy. The expanded view and stored source claims are unchanged.
BuildingFact projectResearchMode(BuildingFact fact, {
  String? field,
  bool strict = false,
  bool balanced = false,
  bool serverFiltered = false,
}) {
  if (!strict && !balanced && !serverFiltered) return fact;
  if (const {'year_candidate', 'osm_start_date_milestone', 'address_candidate'}.contains(field)) {
    return const BuildingFact();
  }
  if (strict) {
    final verified = fact.sources.where((source) =>
      !_hideSource(source, strict: true, balanced: false)).toList(growable: false);
    final keys=verified.map((source)=>_strictKey(field,source.value!)).toSet();
    if (keys.length > 1) {
      return BuildingFact(confidence: BuildingFactConfidence.conflict, conflict: true,
        sources: verified);
    }
    if (keys.length == 1) {
      // Keep the actual accepted server literal if supported by a source;
      // otherwise use the accepted claim, never an unsupported stale scalar.
      final chosen = _strictPrimary(fact) ? fact.value : verified.first.value;
      return BuildingFact(value:chosen,confidence:BuildingFactConfidence.verified,
        checkedAt:fact.checkedAt,sources:verified);
    }
    return const BuildingFact();
  }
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
  HousePurpose? legacyPurpose,
}) => {
  ...serverFiltered,
  if ((strict || balanced) && house.fact('site_address') != null)
    'site_address',
  for (final entry in [...house.buildingFacts.entries, ...incoming.entries])
    if (_precisionField(entry.key, strict) &&
        ((const {'year_candidate', 'osm_start_date_milestone', 'address_candidate'}.contains(entry.key) && (strict || balanced) &&
            entry.value.displayConfidence != BuildingFactConfidence.unknown) ||
        _hidePrimary(entry.value, strict: strict, balanced: balanced) ||
            entry.value.sources.any((source) =>
                _hideSource(source, strict: strict, balanced: balanced))))
      entry.key,
  if (strict)
    for (final entry in _legacyHistorical(house, legacyPurpose).entries)
      if (entry.value?.trim().isNotEmpty == true &&
          !house.buildingFacts.containsKey(entry.key) &&
          !petersburgCatalogue(house, entry.key) &&
          !_strictLegacy(house.fact(entry.key),entry.value) &&
          !_strictPrimary((legacyPurpose ?? house.purpose)?.accuracy(entry.key) ?? const BuildingFact()))
        entry.key,
};

Map<String,String?> _legacyHistorical(HouseData house, HousePurpose? purpose) => {
  'architect':house.architect, 'style':house.style, 'years':house.year,
  'purpose':purpose?.now ?? house.purpose?.now,
  'original_purpose':purpose?.was ?? house.purpose?.was,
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
      strict: strict, balanced: balanced, serverFiltered: serverFiltered, legacyPurpose: previousPurpose);
  if (incoming.isEmpty && filtered.isEmpty && !strict) return house;
  final facts = <String, BuildingFact>{
    for (final entry in house.buildingFacts.entries)
      entry.key: strict && serverFiltered.contains(entry.key) ? const BuildingFact() : _precisionField(entry.key, strict)
          ? projectResearchMode(entry.value,field:entry.key,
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
      ..._legacyHistorical(house, previousPurpose),
    };
    for (final item in legacy.entries) {
      if ((!facts.containsKey(item.key) ||
              ((strict || balanced || serverFiltered.isNotEmpty) &&
                  filtered.contains(item.key) &&
                  facts[item.key]?.value == null &&
                  facts[item.key]?.conflict != true)) &&
          item.value?.trim().isNotEmpty == true) {
        if (strict && serverFiltered.contains(item.key)) {facts[item.key]=const BuildingFact();continue;}
        final purpose = previousPurpose ?? house.purpose;
        final purposeField =
            item.key == 'purpose' || item.key == 'original_purpose';
        final legacyFact = house.fact(item.key);
        final canonicalPurpose = strict && purposeField ? purpose?.accuracy(item.key) : null;
        if (canonicalPurpose != null) {
          facts[item.key] = projectResearchMode(canonicalPurpose,field:item.key,strict:true);
          continue;
        }
        final confidence = petersburgCatalogue(house, item.key) ||
                strict && _strictLegacy(legacyFact,item.value)
            ? BuildingFactConfidence.verified
            : legacyFact?.aiFound == true || (purposeField && purpose?.ai == true)
            ? BuildingFactConfidence.aiFound
            : BuildingFactConfidence.sourceReported;
        if (strict && historicalPrecisionFields.contains(item.key) &&
            confidence != BuildingFactConfidence.verified) {
          facts[item.key] = const BuildingFact();
          continue;
        }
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
            if (purposeField && !strict)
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
  if (strict) {
    for (final field in historicalPrecisionFields) {
      facts.putIfAbsent(field, () => const BuildingFact());
    }
  }
  for (final entry in incoming.entries) {
    final previous = facts[entry.key];
    final next = _precisionField(entry.key, strict)
        ? projectResearchMode(entry.value,field:entry.key,strict: strict, balanced: balanced,
            serverFiltered: serverFiltered.contains(entry.key))
        : entry.value;
    if (strict && historicalPrecisionFields.contains(entry.key)) {facts[entry.key]=next;continue;}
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
    researchFacts: strict || balanced ? {
      for (final entry in house.researchFacts.entries)
        if (entry.key != 'site_address' &&
            (!strict || !historicalPrecisionFields.contains(entry.key)))
          entry.key: entry.value,
    } : house.researchFacts,
    buildingFacts: Map.unmodifiable(facts),
    hasCanonicalFacts: true,
  );
}
