import 'package:flutter/material.dart';

import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_fact.dart';
import 'package:steriaf/bloc/house/house_data.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

import 'fact_accuracy_badge.dart';
import 'press_feedback.dart';
import 'photo_attribution.dart';

/// The displayed fact and its actual evidence, not an inferred score.
class ReliabilityField {
  const ReliabilityField({
    required this.field,
    required this.title,
    required this.fact,
    this.filtered = false,
    this.note,
  });
  final String field, title;
  final BuildingFact fact;
  final bool filtered;
  final String? note;

  bool get unassessed =>
      fact.value != null &&
      fact.displayConfidence == BuildingFactConfidence.unknown;

  String get label {
    if (fact.displayConfidence == BuildingFactConfidence.unknown) {
      if (filtered && fact.value == null) return 'Скрыто точностью';
      if (unassessed) return 'Уровень проверки не указан';
    }
    if (fact.displayConfidence == BuildingFactConfidence.aiFound && fact.freeSourceLiteral)
      return 'Открытый источник · не проверено';
    if (fact.searchSnippet) return 'В выдаче Яндекса · не проверено';
    return fact.displayConfidence.label;
  }
}

/// One explanation and one familiar mascot for the whole building, no
/// percentage or visual confidence invented from the number of fields.
class BuildingReliabilitySummary extends StatelessWidget {
  const BuildingReliabilitySummary({
    super.key,
    required this.fields,
    this.mode,
    this.photo,this.sheetMode=false,
  });
  final List<ReliabilityField> fields;
  final ResearchAccuracy? mode;
  final HousePhoto? photo;
  final bool sheetMode;

  Set<BuildingFactConfidence> get known => {
    for (final field in fields)
      if (field.fact.displayConfidence != BuildingFactConfidence.unknown)
        field.fact.displayConfidence == BuildingFactConfidence.aiFound && field.fact.freeSourceLiteral
            ? BuildingFactConfidence.sourceReported : field.fact.displayConfidence,
  };
  bool get unassessed => fields.any((field) => field.unassessed);

  BuildingFactConfidence get mood {
    final levels = known;
    if (levels.contains(BuildingFactConfidence.conflict))
      return BuildingFactConfidence.conflict;
    if (levels.contains(BuildingFactConfidence.aiFound))
      return BuildingFactConfidence.aiFound;
    if (levels.any((level) => level.unchecked) ||
        (levels.isNotEmpty && unassessed))
      return BuildingFactConfidence.sourceReported;
    if (levels.contains(BuildingFactConfidence.verified))
      return BuildingFactConfidence.verified;
    return BuildingFactConfidence.unknown;
  }

  String get statusLabel {
    final levels = known;
    if (levels.contains(BuildingFactConfidence.conflict))
      return 'Есть разночтения';
    if (levels.length > 1 || (levels.isNotEmpty && unassessed))
      return 'Сведения разной надёжности';
    if (levels.contains(BuildingFactConfidence.aiFound))
      return 'Есть сведения, найденные ИИ';
    if (levels.any((level) => level.unchecked))
      return 'По источникам · не проверено независимо';
    if (levels.contains(BuildingFactConfidence.verified))
      return 'Есть проверенные сведения';
    if (unassessed) return 'Уровень проверки не указан';
    if (fields.any((field) => field.filtered)) return 'Часть сведений скрыта';
    return 'Сведения пока неизвестны';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = mood.color(theme.brightness);
    final muted =
        theme.extension<GlassColors>()?.secondaryLabel ??
        theme.colorScheme.onSurfaceVariant;
    if(sheetMode)return SteriaPressable(key:const ValueKey('building-reliability-summary'),
      label:'Надёжность сведений: $statusLabel. Поля и источники',onTap:()=>_open(context),scale:1,
      child:ExcludeSemantics(child:ListTile(minTileHeight:48,contentPadding:const EdgeInsets.symmetric(horizontal:2),
        title:const Text('Надёжность сведений'),trailing:Row(mainAxisSize:MainAxisSize.min,children:[
          EvidenceCat(status:mood,size:30),const SizedBox(width:8),Icon(Icons.chevron_right,color:muted,size:20),
        ]))));
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        button: true,
        label: 'Надёжность сведений: $statusLabel. Поля и источники',
        excludeSemantics: true,
        onTap: () => _open(context),
        child: OutlinedButton(
          key: const ValueKey('building-reliability-summary'),
          onPressed: () => _open(context),
          style: OutlinedButton.styleFrom(
            alignment: Alignment.centerLeft,
            minimumSize: const Size(44, 44),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          ),
          child: Row(
            children: [
              EvidenceCat(status: mood, size: 34),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Надёжность сведений', style: TextStyle(color: muted)),
                    Text(
                      statusLabel,
                      style: TextStyle(color: color, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, color: muted),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) => showSteriaSheet<void>(
    context: context,stepTitle:'Надёжность сведений',stepHasHeading:true,
    builder: (context) => _ReliabilitySheet(
      fields: fields,
      mode: mode,
      label: statusLabel,
      photo: photo,
    ),
  );
}

class _ReliabilitySheet extends StatelessWidget {
  const _ReliabilitySheet({
    required this.fields,
    required this.mode,
    required this.label,
    required this.photo,
  });
  final List<ReliabilityField> fields;
  final ResearchAccuracy? mode;
  final String label;
  final HousePhoto? photo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted =
        theme.extension<GlassColors>()?.secondaryLabel ??
        theme.colorScheme.onSurfaceVariant;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 520,
        maxHeight: MediaQuery.sizeOf(context).height * .73,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text('Надёжность сведений',
                        style: theme.textTheme.headlineSmall),
                  ),
                  const SizedBox(height: 4),
                  Text(label, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text(fields.any((field) => field.field == 'site_address')
                    ? 'У каждого поля своя надёжность. Источник не означает '
                      'независимую проверку. «Адрес места» — отдельные сведения '
                      'о публичном месте, а не об адресе или истории здания.'
                    : 'У каждого поля своя надёжность. Источник не означает '
                      'независимую проверку. Сведения относятся к зданию, '
                      'а не к организации внутри него.',
                  ),
                  if (mode case final mode?) ...[
                    const SizedBox(height: 8),
                    Text('Точность сведений: ${mode.title}',
                        style: theme.textTheme.titleSmall),
                    Text(
                      'Строгая показывает только проверенные архитектурные сведения, '
                      'включая данные прежнего каталога. Название и адрес помогают '
                      'найти само здание. Переключение не запускает новый поиск.',
                      style: TextStyle(color: muted),
                    ),
                  ],
                  if (fields.any((field) => field.filtered))
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Некоторые сведения скрыты выбранной точностью. '
                        'Это не означает, что поиск не нашёл ничего.',
                      ),
                    ),
                  const SizedBox(height: 6),
                  for (final field in fields) ...[
                    const Divider(height: 1),
                    ListTile(
                      key: ValueKey('reliability-field-${field.field}'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(field.title),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(field.label, style: TextStyle(
                            color: field.fact.displayConfidence.color(theme.brightness),
                            fontWeight: FontWeight.w600,
                          )),
                          if (field.filtered && field.fact.value != null)
                            const Text('Часть сведений скрыта выбранной точностью'),
                          if (field.fact.value case final value?)
                            Text(value),
                          if (field.note case final note?) Text(note),
                          if (field.fact.sources.isNotEmpty)
                            Text(
                              field.fact.sources
                                  .map((source) => source.title ?? source.url?.host)
                                  .whereType<String>()
                                  .toSet()
                                  .join(' · '),
                              style: TextStyle(color: muted),
                            ),
                          if (field.unassessed)
                            Text('Источник и проверка не указаны в прежнем каталоге.',
                                style: TextStyle(color: muted)),
                        ],
                      ),
                      trailing: field.filtered && field.fact.value == null &&
                              field.fact.sources.isEmpty
                          ? null : const Icon(Icons.chevron_right),
                      onTap: field.filtered && field.fact.value == null &&
                              field.fact.sources.isEmpty
                          ? null
                          : () => openFactEvidence(context,
                              field: field.title, fact: field.fact),
                    ),
                  ],
                  if (photo case final photo?) ...[
                    const Divider(),
                    Text('Фотография', key: const ValueKey('reliability-photo'),
                        style: theme.textTheme.titleMedium),
                    PhotoAttribution(photo: photo),
                    if (photo.captureDate == null)
                      Text('Дата съёмки не указана в источнике.',
                          style: TextStyle(color: muted)),
                    if (photo.currentAppearanceVerified == null)
                      Text('Текущий внешний вид не проверен в данных фотографии.',
                          style: TextStyle(color: muted)),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Закрыть'),
            ),
          ),
        ],
      ),
    );
  }
}
