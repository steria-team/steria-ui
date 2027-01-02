import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:steriaf/bloc/house/building_fact.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/steria_cat.dart';

extension BuildingFactPresentation on BuildingFactConfidence {
  String get label => switch (this) {
    BuildingFactConfidence.verified => 'Проверено',
    BuildingFactConfidence.sourceReported => 'Источник · не проверено',
    BuildingFactConfidence.mapDerived => 'По карте',
    BuildingFactConfidence.aiFound => 'Найдено ИИ · не проверено',
    BuildingFactConfidence.conflict => 'Разночтения',
    BuildingFactConfidence.unknown => 'Неизвестно',
  };

  /// Usual for open data: said once for the whole card, not at every field.
  bool get unchecked =>
      this == BuildingFactConfidence.sourceReported ||
      this == BuildingFactConfidence.mapDerived;
  String get explanation => switch (this) {
    BuildingFactConfidence.verified =>
      'Сведения подтверждены независимой проверкой.',
    BuildingFactConfidence.sourceReported =>
      'Сведения опубликованы источником, но не проверены независимо.',
    BuildingFactConfidence.mapDerived =>
      'Сведения получены из карты или её категорий, а не независимой проверки.',
    BuildingFactConfidence.aiFound =>
      'Найдено ИИ · требует проверки. Не считайте это подтверждённым фактом.',
    BuildingFactConfidence.conflict => 'Источники расходятся. Показано значение с более сильными доказательствами, если оно есть.',
    BuildingFactConfidence.unknown =>
      'Подтверждённых или пригодных для показа сведений пока нет.',
  };
  SteriaCatMood get mood => switch (this) {
    BuildingFactConfidence.verified => SteriaCatMood.confident,
    BuildingFactConfidence.sourceReported ||
    BuildingFactConfidence.mapDerived => SteriaCatMood.attentive,
    BuildingFactConfidence.aiFound => SteriaCatMood.thinking,
    BuildingFactConfidence.conflict => SteriaCatMood.conflict,
    BuildingFactConfidence.unknown => SteriaCatMood.unknown,
  };
  Color color(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return switch (this) {
      BuildingFactConfidence.verified =>
        dark ? const Color(0xFF86DE9F) : const Color(0xFF176C39),
      BuildingFactConfidence.sourceReported ||
      BuildingFactConfidence.mapDerived =>
        dark ? const Color(0xFF93CCFF) : const Color(0xFF205F99),
      BuildingFactConfidence.aiFound =>
        dark ? const Color(0xFFFFD281) : const Color(0xFF89510F),
      BuildingFactConfidence.conflict =>
        dark ? const Color(0xFFFFAC94) : const Color(0xFFA03220),
      BuildingFactConfidence.unknown =>
        dark ? const Color(0xFFC6C6D0) : const Color(0xFF605E6B),
    };
  }
}

/// Compact readable, keyboard-accessible evidence state. A cat's expression
/// and colour supplement, but never replace, the status label.
class FactAccuracyBadge extends StatelessWidget {
  const FactAccuracyBadge({super.key, required this.field, required this.fact});
  final String field;
  final BuildingFact fact;

  /// Only the cat, when there is nothing special to warn about. What an AI
  /// has found, a conflict and a verified fact keep their words.
  static bool compact(BuildingFact fact) =>
      fact.displayConfidence.unchecked ||
      fact.displayConfidence == BuildingFactConfidence.unknown;

  @override
  Widget build(BuildContext context) {
    final status = fact.displayConfidence;
    final label = status == BuildingFactConfidence.aiFound && fact.freeSourceLiteral
        ? 'Открытый источник · не проверено'
        : status == BuildingFactConfidence.aiFound && fact.searchSnippet
        ? 'В выдаче Яндекса · не проверено'
        : status.label;
    final theme = Theme.of(context);
    final color = status.color(theme.brightness);
    final surface =
        theme.extension<GlassColors>()?.glass ?? theme.colorScheme.surface;
    final semantics = '$field: $label. Подробнее об источниках';
    if (compact(fact))
      return Semantics(
        button: true,
        onTap: () => _open(context),
        label: semantics,
        excludeSemantics: true,
        child: Tooltip(
          message: label,
          child: TextButton(
            onPressed: () => _open(context),
            style: TextButton.styleFrom(
              fixedSize: const Size.square(44),
              minimumSize: const Size.square(44),
              padding: EdgeInsets.zero,
              shape: const CircleBorder(),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: SizedBox.square(
              dimension: 28,
              child: CustomPaint(painter: _EvidenceCat(status)),
            ),
          ),
        ),
      );
    return Semantics(
      button: true,
      onTap: () => _open(context),
      label: semantics,
      excludeSemantics: true,
      child: TextButton(
        onPressed: () => _open(context),
        style: TextButton.styleFrom(
          foregroundColor: color,
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          backgroundColor: Color.alphaBlend(
            color.withValues(alpha: .07),
            surface,
          ),
          shape: RoundedRectangleBorder(
            side: BorderSide(color: color.withValues(alpha: .24)),
            borderRadius: BorderRadius.circular(20),
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 30,
              child: CustomPaint(painter: _EvidenceCat(status)),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.12,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) => showSteriaSheet<void>(
    context: context,
    builder: (context) => _FactSheet(field: field, fact: fact),
  );
}

/// A visible textual warning without an additional mascot or nested action.
/// The building-wide reliability button owns source navigation on the card.
class FactStatusText extends StatelessWidget {
  const FactStatusText({super.key, required this.fact});
  final BuildingFact fact;

  @override
  Widget build(BuildContext context) {
    final status = fact.displayConfidence;
    if (FactAccuracyBadge.compact(fact)) return const SizedBox.shrink();
    final label = status == BuildingFactConfidence.aiFound && fact.freeSourceLiteral
        ? 'Открытый источник · не проверено'
        : status == BuildingFactConfidence.aiFound && fact.searchSnippet
        ? 'В выдаче Яндекса · не проверено'
        : status.label;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        label,
        style: TextStyle(
          color: status.color(Theme.of(context).brightness),
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Reuse the same evidence detail sheet from a building-wide disclosure.
Future<void> openFactEvidence(
  BuildContext context, {
  required String field,
  required BuildingFact fact,
}) => showSteriaSheet<void>(
  context: context,
  builder: (context) => _FactSheet(field: field, fact: fact, showCat: false),
);

class EvidenceCat extends StatelessWidget {
  const EvidenceCat({super.key, required this.status, this.size = 30});
  final BuildingFactConfidence status;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _EvidenceCat(status)),
  );
}

class _EvidenceCat extends CustomPainter {
  const _EvidenceCat(this.status);
  final BuildingFactConfidence status;
  @override
  void paint(Canvas canvas, Size size) =>
      const SteriaCat().paintBadge(canvas, size, status.mood);
  @override
  bool shouldRepaint(_EvidenceCat oldDelegate) => oldDelegate.status != status;
}

class _FactSheet extends StatelessWidget {
  const _FactSheet({
    required this.field,
    required this.fact,
    this.showCat = true,
  });
  final String field;
  final BuildingFact fact;
  final bool showCat;

  String _day(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
  String? _match(String? match) => switch (match) {
    'exact_building' || 'exact' => 'Точное здание',
    'yandex_search_snippet' => 'В выдаче Яндекса, источник не проверен',
    'exact_address' => 'Полный адрес',
    'exact_address_geometry' => 'Адрес и контур',
    'bin_bbl_geometry' => 'Идентификаторы BIN, BBL и контур',
    'exact_address_bbl_geometry' => 'Адрес, BBL и контур',
    'unique_bin_and_containment' => 'Уникальный BIN и попадание в контур',
    'building_footprint' || 'exact building footprint' => 'Контур здания',
    'exact_name_geometry' => 'Название и контур',
    'reviewed_exact_subject' => 'Точный объект по сопоставлению контура и источника',
    'thai_register_osm_id' => 'Название и идентификатор контура OSM; независимо не подтверждено',
    'thai_register_point_name' => 'Координата реестра и название контура OSM; независимо не подтверждено',
    'thai_register_probable_id' => 'Возможное соответствие: идентификатор OSM, название или территория требуют проверки',
    'thai_register_probable_point' => 'Возможное соответствие: точка внутри контура, тождество здания не подтверждено',
    'thai_register_condo_name' => 'Название, район и один зарегистрированный корпус; независимо не подтверждено',
    'mytishchi_register_near' => 'Точка рядом с контуром; вероятное соответствие',
    'mytishchi_register_unaddressed' => 'Вероятное соответствие: точка в контуре, адрес контура не подтверждён',
    'mytishchi_review_literal' => 'Точный адрес и этажность, год из волонтёрского справочника',
    'mytishchi_review_probable_building' => 'Возможное соответствие: адрес дублирован; совпадают девять этажей и размер корпуса',
    'mytishchi_review_floor_mismatch' => 'Возможное соответствие: адрес совпадает, этажность в источниках расходится',
    'mytishchi_review_conflict' => 'Точный адрес; непроверенные даты двух источников расходятся',
    'unique_public_poi_inside' => 'Публичный объект внутри контура',
    'same_name_inside' => 'Совпадение названия и точки внутри контура',
    'same_name_near' => 'Совпадение названия, точка рядом с контуром',
    'osm_poi_same_name_inside' => 'Совпадение названия публичного места и точки внутри контура',
    'osm_poi_same_name_near' => 'Совпадение названия публичного места, точка рядом с контуром',
    'operator_osm_poi_inside' => 'Официальный сайт оператора и одноимённая точка внутри контура',
    'operator_osm_named_footprint' => 'Официальный сайт оператора и одноимённый контур',
    'operator_osm_poi_near' => 'Официальный сайт оператора, точка OSM внутри контура и одноимённая точка Overture рядом',
    'building' => 'Здание',
    'site' => 'Объект или территория',
    'organization' => 'Организация',
    _ => null,
  };
  String? _precision(String? precision) => switch (precision) {
    'approximate' => 'Приблизительно',
    'approximate_or_sentinel' => 'Приблизительная или условная дата',
    'source_text' => 'Как указано источником',
    'source_year_candidate' => 'Кандидат для проверки, не установленный год постройки',
    'source_building_year' => 'Год постройки по источнику',
    'source_construction_period_current_building' => 'Период строительства по источнику, не точный год',
    'source_building_address_candidate' => 'Отдельный адрес по источнику; адрес на карте не заменён',
    'source_osm_start_date_literal' => 'Исходная дата start_date из OpenStreetMap, не год постройки',
    'source_qualified_period' => 'Период в формулировке источника',
    'heritage_register_notice' => 'Статус и дата публикации записи, не год постройки',
    'condominium_registration_notice' => 'Дата или номер регистрации, не год постройки',
    'source_expanded_literal' => 'Как указано источником (расширенный режим)',
    'free_source_literal' => 'Как указано в открытом источнике',
    'construction_year_range' => 'Диапазон лет постройки по источнику',
    'exact_year' => 'Один год по источнику',
    'architect_or_builder' => 'Архитектор или строитель по источнику',
    'designation_address' => 'Адрес на момент охранной записи',
    'associated_site_address' => 'Вероятный адрес места; адрес здания не установлен',
    'secondary_use_at_designation' =>
      'Дополнительное назначение на момент охранной записи',
    'exact' => 'Точная по источнику',
    'search_snippet' ||
    'search_snippet_title' => 'Фрагмент результатов поиска, не проверено',
    _ => null,
  };
  String? _evidence(String? evidence) => switch (evidence) {
    'mytishchi_reviewed_year' || 'mytishchi_city_year_review' || 'mytishchi_supplemental_review' => 'Сведения открытого источника; исторический факт не подтверждён независимо',
    'source_dataset' => 'Из набора данных источника',
    'reviewed_operator_site_address' => 'Адрес с официального сайта оператора; принадлежность отдельному зданию не подтверждена',
    'thai_reviewed_register' => 'Сведения реестра; источник и привязка проверены, исторический факт не подтверждён независимо',
    'exact_excerpt' => 'Подтверждающий фрагмент источника',
    'free_source_literal' => 'Получено из открытого источника без генерации ИИ',
    final value? when !RegExp(r'^[a-z0-9_]+$').hasMatch(value) => value,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = theme.extension<GlassColors>();
    final status = fact.displayConfidence;
    final color = status.color(theme.brightness);
    final muted = glass?.secondaryLabel ?? theme.colorScheme.onSurfaceVariant;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(field, style: theme.textTheme.headlineSmall),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (showCat) ...[
                      EvidenceCat(status: status, size: 48),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        status == BuildingFactConfidence.aiFound && fact.freeSourceLiteral
                            ? 'Открытый источник · не проверено' : status.label,
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(status == BuildingFactConfidence.aiFound && fact.freeSourceLiteral
                    ? 'Получено из открытого источника без генерации ИИ; независимо не проверено.'
                    : status == BuildingFactConfidence.verified && fact.trustedRegister
                    ? 'Сведения есть в реестре многоквартирных домов Москвы («Реформа ЖКХ»). Мы считаем его проверенным источником.'
                    : status.explanation),
                if (fact.searchSnippet)
                  const Text(
                    'Найдено в выдаче Яндекса, страница источника не проверена.',
                  ),
                Text(
                  fact.sources.any((source) => source.precision == 'source_building_address_candidate')
                      ? 'Область: адрес из источника для этого здания; исходный адрес на карте не изменён.'
                      : fact.sources.any((source) => source.precision == 'source_osm_start_date_literal')
                      ? 'Область: исходная дата контура OpenStreetMap, назначение даты неизвестно.'
                      : fact.sources.any((source) => source.precision == 'source_year_candidate')
                      ? 'Область: возможный год, не установленный факт.'
                      : fact.sources.any((source) => source.precision == 'associated_site_address')
                      ? 'Область: публичное место или территория, не отдельное здание.'
                      : fact.sources.any((source) => const {'thai_register_probable_id', 'thai_register_probable_point'}.contains(source.match))
                      ? 'Область: возможная связь здания с записью реестра, не подтверждённое тождество.'
                      : 'Область: здание, не организация внутри него.',
                  style: TextStyle(fontSize: 13, color: muted),
                ),
                if (fact.conflict && fact.value != null)
                  Text(
                    'Статус основного значения: ${fact.confidence.label}',
                    style: TextStyle(color: muted),
                  ),
                if (fact.value != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Значение: ${fact.value}',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                if (fact.checkedAt != null)
                  Text(
                    'Дата проверки: ${_day(fact.checkedAt!)}',
                    style: TextStyle(color: muted),
                  ),
                const SizedBox(height: 12),
                Text('Источники', style: theme.textTheme.titleMedium),
                if (fact.sources.isEmpty)
                  const Text('Список источников пока недоступен.'),
                for (final source in fact.sources) ...[
                  const Divider(),
                  if (source.url case final url?)
                    TextButton(
                      onPressed: () => launchUrl(url),
                      style: TextButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        padding: EdgeInsets.zero,
                      ),
                      child: Text(
                        source.title ?? url.host,
                        overflow: TextOverflow.visible,
                      ),
                    )
                  else if (source.title != null)
                    Text(
                      source.title!,
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  if (source.value != null) Text(source.value!),
                  Text(source.freeSourceLiteral && source.confidence == BuildingFactConfidence.aiFound
                      ? 'Открытый источник · не проверено' : source.confidence.label,
                      style: TextStyle(color: muted)),
                  if (_match(source.match) case final match?)
                    Text(
                      'Сопоставление: $match',
                      style: TextStyle(color: muted),
                    ),
                  if (source.checkedAt != null)
                    Text(
                      '${source.searchSnippet || source.freeSourceLiteral || source.confidence == BuildingFactConfidence.sourceReported ? 'Получено' : 'Проверено'}: ${_day(source.checkedAt!)}',
                      style: TextStyle(color: muted),
                    ),
                  if (source.precision == 'associated_site_address' &&
                      source.evidence == 'source_dataset' && source.sourceId != null)
                    Text('GERS: ${source.sourceId}', style: TextStyle(color: muted)),
                  if (source.snapshot != null)
                    Text(
                      'Снимок источника: ${_day(source.snapshot!)}',
                      style: TextStyle(color: muted),
                    ),
                  if (_precision(source.precision) case final precision?)
                    Text(
                      'Точность: $precision',
                      style: TextStyle(color: muted),
                    ),
                  if (source.license != null)
                    source.licenseUrl != null
                        ? TextButton(
                            onPressed: () => launchUrl(source.licenseUrl!),
                            child: Text(source.license!),
                          )
                        : Text(source.license!, style: TextStyle(color: muted)),
                  if (_evidence(source.evidence) case final evidence?)
                    Text(
                      evidence,
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
                ],
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрыть'),
          ),
        ),
      ],
    );
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 480,
        maxHeight: MediaQuery.sizeOf(context).height * .73,
      ),
      child: content,
    );
  }
}
