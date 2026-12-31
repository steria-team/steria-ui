import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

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
    if (house.cityId != 'spb') return null;
    for (final path in [house.purposeUrl, house.illustration]) {
      final uri = Uri.tryParse(path ?? '');
      if (uri == null || uri.hasScheme || uri.hasAuthority || uri.hasFragment)
        continue;
      final match = RegExp(r'^/v1/(?:purpose|illustration)/([a-f0-9]{16})$')
          .firstMatch(uri.path);
      if (match != null)
        return BuildingResearchIdentity('spb', match.group(1)!);
    }
    final address = house.address;
    if (address.isEmpty) return null;
    final latitude = house.lat, longitude = house.lon;
    final input = latitude != null && longitude != null
        ? '$address|${latitude.toStringAsFixed(6)}|${longitude.toStringAsFixed(6)}'
        : address;
    return BuildingResearchIdentity(
      'spb',
      sha256.convert(utf8.encode(input)).toString().substring(0, 16),
    );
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
    this.remaining,
    this.globalRemaining,
    this.owner = false,
    this.resetAt,
  });

  final BuildingResearchStatus status;
  final String stage;
  final bool available;
  final String? reason, jobId;
  final Map<String, BuildingFact> facts;
  final List<String> found, missing;
  final int? remaining, globalRemaining;
  final bool owner;
  final DateTime? resetAt;

  static BuildingResearchAnswer? parse(
    Object? raw,
    BuildingResearchIdentity expected,
  ) {
    if (raw is! Map ||
        raw['city'] != expected.city ||
        (raw['requested_id'] ?? raw['id']) != expected.id ||
        raw['search_available'] is! bool)
      return null;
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
      remaining: count(quota['remaining']),
      globalRemaining: count(quota['global_remaining']),
      owner: quota['owner'] == true,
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
  }) async => _request(identity, session: session, write: false);

  Future<BuildingResearchAnswer> start(
    BuildingResearchIdentity identity, {
    required String session,
  }) async {
    if (session.isEmpty) throw const FormatException('missing session');
    return _request(identity, session: session, write: true);
  }

  Future<BuildingResearchAnswer> _request(
    BuildingResearchIdentity identity, {
    String? session,
    required bool write,
  }) async {
    // Identity consists of known city and bounded opaque identifier.
    if (!const {
          'spb',
          'samui',
          'msk',
          'bangkok',
          'nyc',
        }.contains(identity.city) ||
        !RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(identity.id))
      throw const FormatException('invalid identity');
    final uri = Uri.parse(HouseRepository.baseUrl)
        .resolve('/v1/building-research/${identity.id}')
        .replace(queryParameters: {'city': identity.city});
    final headers = {
      if (session != null) 'Authorization': 'Bearer $session',
      if (write) 'X-Steria-Intent': 'explicit-search',
    };
    final result =
        await (write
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
    );
    if (answer == null)
      throw const FormatException('invalid research response');
    return answer;
  }
}

/// Overlay server-owned building facts without changing media eligibility,
/// exact identity, geometry, or cached drawings. Missing response fields are
/// not fabricated, a rejected identity never reaches here.
HouseData applyBuildingResearch(
  HouseData house,
  HousePurpose? previousPurpose,
  Map<String, BuildingFact> incoming,
) {
  if (incoming.isEmpty) return house;
  final facts = <String, BuildingFact>{...house.buildingFacts};
  for (final entry in incoming.entries) {
    final previous = facts[entry.key];
    final next = entry.value;
    // A partial response must not blank an established source or replace it
    // with a new unverified guess. A server-declared conflict remains visible.
    if (previous != null && (previous.value != null || previous.conflict) &&
        !next.conflict &&
        (next.value == null ||
            (next.value != previous.value &&
                next.confidence == BuildingFactConfidence.aiFound))) {
      continue;
    }
    facts[entry.key] = next;
  }
  // Older legacy catalogue fields lack individual evidence. Keep their
  // existing values if a genuinely partial envelope has omitted them; do
  // not mark them independently verified.
  if (!house.hasCanonicalFacts && house.cityId == 'spb') {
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
      if (!facts.containsKey(item.key) &&
          item.value?.trim().isNotEmpty == true) {
        final purpose = previousPurpose ?? house.purpose;
        final purposeField =
            item.key == 'purpose' || item.key == 'original_purpose';
        final confidence = purposeField && purpose?.ai == true
            ? BuildingFactConfidence.aiFound
            : BuildingFactConfidence.sourceReported;
        facts[item.key] = BuildingFact(
          value: item.value,
          confidence: confidence,
          sources: [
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
    architect: value('architect', house.architect),
    style: value('style', house.style),
    year: value('years', house.year),
    photo: house.photo,
    illustration: house.illustration,
    illustrationBeta: house.illustrationBeta,
    illustrationApproximate: house.illustrationApproximate,
    illustrationApproximateAvailable: house.illustrationApproximateAvailable,
    illustrationApproximateReason: house.illustrationApproximateReason,
    purpose: purpose,
    purposeUrl: house.purposeUrl,
    lat: house.lat,
    lon: house.lon,
    researchFacts: house.researchFacts,
    buildingFacts: Map.unmodifiable(facts),
    hasCanonicalFacts: true,
  );
}
