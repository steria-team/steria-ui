import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

import 'fact_accuracy_badge.dart';
import 'building_reliability.dart';

/// One field of the building card. Every city and both designs show the same
/// list, made by [buildingCardFacts].
class CardFact {
  const CardFact({
    required this.field,
    required this.title,
    required this.value,
    this.note,
    this.accuracy,
    this.provenance,
    this.purpose,
  });

  /// The name in the API: purpose, address, years...
  final String field;
  final String title;
  final String value;

  /// A remark under the value.
  final String? note;
  final BuildingFact? accuracy;
  final ResearchFact? provenance;

  /// Set when an AI has collected the purpose for an older server, which
  /// does not describe its fields one by one.
  final HousePurpose? purpose;

  /// Contradictory sources are something to show even without a value.
  bool get known => accuracy == null
      ? value.isNotEmpty
      : accuracy!.displayConfidence != BuildingFactConfidence.unknown;
}

List<CardFact> buildingCardFacts(HouseData house, HousePurpose? purpose) {
  final now = purpose?.now ?? '';
  final was = purpose?.was ?? '';
  final canonical =
      house.hasCanonicalFacts || purpose?.hasCanonicalFacts == true;

  BuildingFact purposeAccuracy(String field, String value) {
    final fact = purpose?.accuracy(field) ?? house.accuracy(field);
    if (fact != null && (value.isEmpty || fact.value == value)) return fact;
    // Compatibility with an older purpose-only endpoint. Never infer
    // verified status from its value. AI is explicitly marked by it.
    final confidence = purpose?.ai == true && value.isNotEmpty
        ? BuildingFactConfidence.aiFound
        : BuildingFactConfidence.unknown;
    return BuildingFact(
      value: value.isEmpty ? null : value,
      confidence: confidence,
      sources: [
        for (final source in purpose?.sources ?? const <Uri>[])
          BuildingFactSource(url: source, confidence: confidence),
      ],
    );
  }

  CardFact plain(String field, String title, String? value) => CardFact(
    field: field,
    title: title,
    value: value ?? '',
    accuracy: house.accuracy(field),
    provenance: house.fact(field),
  );

  final marked =
      house.fact('purpose')?.needsLabel == true ||
      house.fact('original_purpose')?.needsLabel == true;
  final result = <CardFact>[
    if (canonical) ...[
      CardFact(
        field: 'purpose',
        title: 'Назначение',
        value: now,
        accuracy: purposeAccuracy('purpose', now),
      ),
      CardFact(
        field: 'original_purpose',
        title: 'Первоначальное назначение',
        value: was,
        accuracy: purposeAccuracy('original_purpose', was),
      ),
    ] else if (marked) ...[
      // Each has its own source to show.
      plain('purpose', 'Назначение', now),
      if (was.isNotEmpty)
        plain('original_purpose', 'Первоначальное назначение', was),
    ] else
      CardFact(
        field: 'purpose',
        title: 'Назначение',
        value: now.isNotEmpty ? now : was,
        note: was.isEmpty
            ? null
            : now.isEmpty
            ? 'Это первоначальное назначение'
            : 'Изначально: ${was.substring(0, 1).toLowerCase()}${was.substring(1)}',
        provenance: house.fact('purpose'),
        purpose: purpose?.ai == true ? purpose : null,
      ),
    plain('address', 'Адрес', house.fullAddress),
    plain(
      'architect',
      house.architectOrBuilder ? 'Архитекторы или строители' : 'Архитекторы',
      house.architect,
    ),
    plain('years', 'Год постройки', house.year),
    plain('style', 'Стиль', house.style),
  ];
  // Construction year is the foremost architectural fact in every city.
  const order = ['years', 'style', 'purpose', 'original_purpose', 'address', 'architect'];
  result.sort((a, b) => order.indexOf(a.field).compareTo(order.indexOf(b.field)));
  return result;
}

/// Preserve old catalogue values without inventing independent verification.
BuildingFact reliabilityFact(
  String? value,
  BuildingFact? canonical,
  ResearchFact? legacy, {
  HousePurpose? purpose,
}) {
  if (canonical != null) return canonical;
  final text = value?.trim().isNotEmpty == true ? value!.trim() : null;
  if (text == null) return const BuildingFact();
  final confidence = legacy?.aiFound == true || purpose?.ai == true
      ? BuildingFactConfidence.aiFound
      : legacy?.sourceReported == true || legacy?.verifiedPurpose == true
      ? BuildingFactConfidence.sourceReported
      : BuildingFactConfidence.unknown;
  return BuildingFact(
    value: text,
    confidence: confidence,
    sources: [
      if (legacy != null &&
          (legacy.source != null || legacy.sourceTitle != null))
        BuildingFactSource(
          value: legacy.value ?? text,
          url: legacy.source,
          title: legacy.sourceTitle,
          confidence: confidence,
          precision: legacy.precision,
          match: legacy.sourceMatch,
          license: legacy.sourceLicense,
          licenseUrl: legacy.sourceLicenseUrl,
          snapshot: legacy.sourceSnapshot,
        ),
      for (final page in purpose?.sources ?? const <Uri>[])
        BuildingFactSource(value: text, url: page, confidence: confidence),
    ],
  );
}

List<ReliabilityField> buildingReliabilityFields(
  HouseData house,
  List<CardFact> facts, {
  Set<String> filteredFields = const {},
}) => [
  ReliabilityField(
    field: 'name',
    title: 'Название',
    // The fallback title may be just an address ("Здание") and is not
    // evidence of an official name.
    fact: reliabilityFact(house.name, house.accuracy('name'), house.fact('name')),
    filtered: filteredFields.contains('name'),
  ),
  for (final fact in facts)
    ReliabilityField(
      field: fact.field,
      title: fact.title,
      fact: reliabilityFact(fact.value, fact.accuracy, fact.provenance,
          purpose: fact.purpose),
      filtered: filteredFields.contains(fact.field),
      note: fact.note,
    ),
];

/// The known fields first. The rest are named in one line that opens.
class BuildingCardFacts extends StatelessWidget {
  const BuildingCardFacts({
    super.key,
    required this.house,
    required this.facts,
    required this.row,
    this.mode,
    this.filteredFields = const {},
  });

  final HouseData house;
  final List<CardFact> facts;
  final ResearchAccuracy? mode;
  final Set<String> filteredFields;

  /// Draws a field in the current design.
  final Widget Function(int index, CardFact fact) row;

  static String _short(String field) => switch (field) {
    'purpose' => 'назначение',
    'original_purpose' => 'первоначальное назначение',
    'address' => 'адрес',
    'architect' => 'архитектор',
    'years' => 'год',
    'style' => 'стиль',
    _ => field,
  };

  @override
  Widget build(BuildContext context) {
    final known = [
      for (final fact in facts)
        if (fact.known) fact,
    ];
    final unknown = [
      for (final fact in facts)
        if (!fact.known) fact,
    ];
    final hidden = unknown.where((f) => filteredFields.contains(f.field)).toList();
    final missing = unknown.where((f) => !filteredFields.contains(f.field)).toList();
    final folded = [
      if (missing.isNotEmpty)
        known.isEmpty && hidden.isEmpty
            ? 'О здании · пока нет сведений'
            : 'Пока не знаем: ${missing.map((f) => _short(f.field)).join(', ')}',
      if (hidden.isNotEmpty)
        'Скрыто режимом: ${hidden.map((f) => _short(f.field)).join(', ')}',
    ].join(' · ');
    final muted =
        Theme.of(context).extension<GlassColors>()?.secondaryLabel ??
        Theme.of(context).colorScheme.onSurfaceVariant;
    final unchecked = [
      house.accuracy('name'),
      for (final fact in known) fact.accuracy,
    ].any((fact) => fact != null && fact.displayConfidence.unchecked);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BuildingReliabilitySummary(
          fields: buildingReliabilityFields(house, facts,
              filteredFields: filteredFields),
          mode: mode,
          photo: house.photo,
        ),
        for (final (i, fact) in known.indexed) row(i, fact),
        if (unchecked)
          Padding(
            key: const ValueKey('unchecked-sources-note'),
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Сведения из открытых источников без отметки «Проверено» независимо не проверены. '
              'Котик «Надёжность сведений» откроет поля и источники.',
              style: TextStyle(color: muted, fontSize: 13),
            ),
          ),
        if (unknown.isNotEmpty)
          ExpansionTile(
            key: const ValueKey('unknown-building-disclosure'),
            title: Text(
              folded,
              style: TextStyle(color: muted, fontSize: 15),
            ),
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
                ? AnimationStyle.noAnimation
                : null,
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, fact) in unknown.indexed)
                if (filteredFields.contains(fact.field))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text('${fact.title}: скрыто настройкой точности',
                        style: TextStyle(color: muted)),
                  )
                else
                  row(known.length + i, fact),
            ],
          ),
      ],
    );
  }
}

/// The purpose with its remark and, for an older server, the pages where the
/// AI has found it.
class CardFactText extends StatelessWidget {
  const CardFactText({
    super.key,
    required this.fact,
    required this.style,
    required this.noteStyle,
    required this.accent,
  });

  final CardFact fact;
  final TextStyle style, noteStyle;
  final Color accent;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        fact.known && fact.value.isNotEmpty ? fact.value : 'Пока неизвестно',
        style: style,
      ),
      if (fact.note case final note?)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(note, style: noteStyle),
        ),
      if (fact.purpose case final purpose?)
        Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Собрано ИИ', style: noteStyle),
            for (final page in purpose.sources)
              Semantics(
                link: true,
                child: InkWell(
                  onTap: () => launchUrl(page),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      page.host.replaceFirst('www.', ''),
                      style: noteStyle.copyWith(color: accent),
                    ),
                  ),
                ),
              ),
          ],
        ),
    ],
  );
}
