/// The server-owned current shared facts for this building, independently of
/// a public place occupying it. Never derive confidence from a fact's value.
enum BuildingFactConfidence {
  verified,
  sourceReported,
  mapDerived,
  aiFound,
  conflict,
  unknown;

  static BuildingFactConfidence parse(Object? raw) => switch (raw) {
    'verified' => verified,
    'source_reported' => sourceReported,
    'map_derived' => mapDerived,
    'ai_found' => aiFound,
    'conflict' => conflict,
    _ => unknown,
  };
}

class BuildingFactSource {
  const BuildingFactSource({
    this.value,
    this.url,
    this.title,
    this.sourceId,
    this.license,
    this.licenseUrl,
    this.match,
    this.snapshot,
    this.checkedAt,
    this.confidence = BuildingFactConfidence.unknown,
    this.evidence,
    this.precision,
    this.verifiedClaim,
  });

  factory BuildingFactSource.fromJson(Map raw) {
    final source = raw['source'] is Map ? raw['source'] as Map : const {};
    return BuildingFactSource(
      value: _text(raw['value']),
      url: _safeUri(source['url']),
      title: _text(source['title']),
      sourceId: _text(source['source_id']),
      license: _text(source['license']),
      licenseUrl: _safeUri(source['license_url']),
      match: _text(source['match']),
      snapshot: _date(source['snapshot']),
      checkedAt: _date(raw['checked_at']),
      confidence: _snippet(source['match'], raw['precision'])
          ? BuildingFactConfidence.aiFound
          : BuildingFactConfidence.parse(raw['confidence']),
      evidence: _text(raw['evidence']),
      precision: _text(raw['precision']),
      verifiedClaim: raw['verified'] is bool ? raw['verified'] as bool : null,
    );
  }

  final String? value, title, sourceId, license, match, evidence, precision;
  final BuildingFactConfidence confidence;
  final bool? verifiedClaim;
  final Uri? url, licenseUrl;
  final DateTime? snapshot, checkedAt;
  bool get searchSnippet => _snippet(match, precision);
  bool get freeSourceLiteral => !searchSnippet &&
      (precision == 'free_source_literal' || evidence == 'free_source_literal');
}

class BuildingFact {
  const BuildingFact({
    this.value,
    this.confidence = BuildingFactConfidence.unknown,
    this.conflict = false,
    this.checkedAt,
    this.sources = const [],
  });

  factory BuildingFact.fromJson(Map raw) {
    final sources = List<BuildingFactSource>.unmodifiable([
      for (final source
          in raw['sources'] is List ? raw['sources'] as List : const [])
        if (source is Map) BuildingFactSource.fromJson(source),
    ]);
    final matching = sources
        .where((source) => source.value == _text(raw['value']))
        .toList();
    final declared = BuildingFactConfidence.parse(raw['confidence']);
    final confidence =
        [
              BuildingFactConfidence.verified,
              BuildingFactConfidence.sourceReported,
              BuildingFactConfidence.aiFound,
            ].contains(declared) &&
            matching.isNotEmpty &&
            matching.every((source) => source.searchSnippet)
        ? BuildingFactConfidence.aiFound
        : declared;
    return BuildingFact(
      // Unknown and tied contradictory claims must not regain a legacy value.
      value:
          confidence == BuildingFactConfidence.unknown ||
              confidence == BuildingFactConfidence.conflict
          ? null
          : _text(raw['value']),
      confidence: confidence,
      conflict:
          raw['conflict'] == true ||
          confidence == BuildingFactConfidence.conflict,
      checkedAt: _date(raw['checked_at']),
      sources: sources,
    );
  }

  final String? value;
  final BuildingFactConfidence confidence;

  /// A preferred, higher-confidence value may survive with alternatives.
  final bool conflict;
  final DateTime? checkedAt;
  final List<BuildingFactSource> sources;

  bool get searchSnippet =>
      confidence == BuildingFactConfidence.aiFound &&
      sources.any((source) => source.value == value && source.searchSnippet);
  // Free deterministic exact-source extraction is not AI generation. It
  // shares the unverified research projection policy but not its UI label.
  bool get freeSourceLiteral {
    final matching = sources.where((source) => source.value == value);
    return confidence == BuildingFactConfidence.aiFound &&
        matching.isNotEmpty && matching.every((source) => source.freeSourceLiteral);
  }
  /// Taken from, or confirmed by, the register of Moscow apartment houses,
  /// which the owner trusts.
  bool get trustedRegister =>
      confidence == BuildingFactConfidence.verified &&
      sources.any((source) => source.value == value && source.evidence == 'trusted_house_register');
  BuildingFactConfidence get displayConfidence => conflict
      ? BuildingFactConfidence.conflict
      : value == null
      ? BuildingFactConfidence.unknown
      : confidence;

  static const fields = {
    'name',
    'address',
    'purpose',
    'original_purpose',
    'years',
    'architect',
    'style',
    'opened',
    'heritage_status',
    'year_candidate',
    'address_candidate',
    'osm_start_date_milestone',
    'condominium_registered',
    'floors',
    'series',
  };
  static String canonicalField(String field) => switch (field) {
    'year' || 'construction_year' => 'years',
    _ => field,
  };
  static Map<String, BuildingFact> parseMap(Object? raw) {
    if (raw is! Map) return const {};
    return Map.unmodifiable({
      for (final entry in raw.entries)
        if (entry.key is String &&
            fields.contains(canonicalField(entry.key as String)) &&
            entry.value is Map)
          canonicalField(entry.key as String): BuildingFact.fromJson(
            entry.value as Map,
          ),
    });
  }
}

String? _text(Object? raw) =>
    raw is String && raw.trim().isNotEmpty ? raw.trim() : null;
DateTime? _date(Object? raw) => raw is String ? DateTime.tryParse(raw) : null;
Uri? _safeUri(Object? raw) {
  final uri = raw is String ? Uri.tryParse(raw) : null;
  return uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty
      ? uri
      : null;
}

bool _snippet(Object? match, Object? precision) =>
    match == 'yandex_search_snippet' ||
    precision == 'search_snippet' ||
    precision == 'search_snippet_title';
