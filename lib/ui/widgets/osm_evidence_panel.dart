import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:steriaf/bloc/map/osm_evidence.dart';
import 'package:steriaf/bloc/house/house.dart';

import 'research_provenance.dart';

import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:url_launcher/url_launcher.dart';

/// Shares the single read-only OSM request between the title's site summary
/// and the detailed map/source panel. No evidence survives a feature change.
class OsmEvidenceScope extends StatefulWidget {
  const OsmEvidenceScope({
    super.key,
    required this.feature,
    required this.child,this.settledEntry,
  });
  final String? feature;
  final Widget child;
  final ValueListenable<bool>? settledEntry;

  static _OsmEvidenceData? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_OsmEvidenceData>();

  @override
  State<OsmEvidenceScope> createState() => _OsmEvidenceScopeState();
}

class _OsmEvidenceData extends InheritedWidget {
  const _OsmEvidenceData({
    required this.evidence,
    required this.loading,
    required this.error,
    required this.retry,
    required super.child,
  });
  final OsmEvidence? evidence;
  final bool loading, error;
  final VoidCallback retry;

  /// Reparent the same read-only evidence into a building's detail step.
  /// This does not create a second loader or change the selected feature.
  Widget wrap(Widget child)=>_OsmEvidenceData(evidence:evidence,loading:loading,
    error:error,retry:retry,child:child);

  @override
  bool updateShouldNotify(_OsmEvidenceData oldWidget) =>
      evidence != oldWidget.evidence ||
      loading != oldWidget.loading ||
      error != oldWidget.error;
}

class _OsmEvidenceScopeState extends State<OsmEvidenceScope> {
  OsmEvidence? _evidence;
  bool _loading = false, _error = false;
  int _generation = 0;
  bool _pending=false,_inFlight=false;
  bool get _canRead=>widget.settledEntry?.value!=false;
  void _gateChanged(){
    if(!_canRead){_pending=_pending||_inFlight;return;}
    if(mounted&&_pending&&!_inFlight)_load();
  }

  @override
  void initState() {
    super.initState();
    widget.settledEntry?.addListener(_gateChanged);
    _load();
  }

  @override
  void didUpdateWidget(OsmEvidenceScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(oldWidget.settledEntry!=widget.settledEntry){
      oldWidget.settledEntry?.removeListener(_gateChanged);widget.settledEntry?.addListener(_gateChanged);
      WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted)_gateChanged();});
    }
    if (oldWidget.feature != widget.feature){_generation++;_inFlight=false;_evidence=null;_load();}
  }

  @override void dispose(){widget.settledEntry?.removeListener(_gateChanged);_generation++;super.dispose();}

  Future<void> _load() async {
    if(!_canRead){_pending=true;return;}
    _pending=false;
    final generation = ++_generation;
    final feature = widget.feature;
    setState(() {
      _loading = feature != null;
      _error = false;
      _evidence = null;
    });
    if (feature == null) return;
    _inFlight=true;
    try {
      final evidence = await readOsmEvidence(feature);
      if (!mounted || generation != _generation) return;
      if(!_canRead){_pending=true;return;}
      _pending=false;
      setState(() {
        _loading = false;
        _evidence = evidence;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      if(!_canRead){_pending=true;return;}
      _pending=false;
      setState(() {
        _loading = false;
        _error = true;
      });
    } finally{if(generation==_generation)_inFlight=false;}
  }

  @override
  Widget build(BuildContext context) => _OsmEvidenceData(
    evidence: _evidence,
    loading: _loading,
    error: _error,
    retry: _load,
    child: widget.child,
  );
}

/// Only mounted for an enabled Samui card, after any shared element flight.
class OsmEvidencePanel extends StatelessWidget {
  const OsmEvidencePanel({
    super.key,
    this.siteSourceId,
    this.siteInfo = const {},
    this.siteStatus,
    this.siteReason,
    this.siteAction,
    this.accuracyLabel,
  });
  final String? siteSourceId, accuracyLabel, siteStatus, siteReason;
  final Map<String, dynamic> siteInfo;
  final Widget? siteAction;

  @override
  Widget build(BuildContext context) {
    final scope = OsmEvidenceScope.of(context);
    final data = scope?.evidence;
    final operatorSite =
        data?.siteEvidence?.relationship == 'reviewed_operator_site';
    final glass = Theme.of(context).extension<GlassColors>();
    final theme = Theme.of(context);
    final secondary = TextStyle(
      color: glass?.secondaryLabel ?? theme.colorScheme.onSurfaceVariant,
      fontSize: 13,
    );
    final title = data?.accepted == true && data?.scope == 'building'
        ? 'Здание на OpenStreetMap'
        : 'Объект в здании';
    final content = Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!operatorSite) ...[
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 5),
            Text('Спрятанные сокровища · бета', style: secondary),
          ],
          if (scope?.loading == true) ...[
            const SizedBox(height: 8),
            const Text('Проверяем данные карты…'),
            if (!MediaQuery.disableAnimationsOf(context))
              const LinearProgressIndicator(minHeight: 3)
            else
              Container(
                height: 3,
                color: theme.colorScheme.surfaceContainerHighest,
              ),
          ] else if (scope?.error == true) ...[
            const Text('Не удалось проверить данные карты.'),
            TextButton(
              onPressed: scope!.retry,
              child: const Text('Повторить проверку карты'),
            ),
          ] else if (data == null)
            const Text(
              'Пока нет дополнительных сведений или сервер не поддерживает этот режим.',
            )
          else if (!data.accepted)
            Text(switch (data.reason) {
              'ambiguous_poi' || 'ambiguous_footprint' => 'В контуре несколько возможных объектов. Однозначное совпадение не найдено.',
              'name_conflict' || 'address_conflict' =>
                'Название или адрес не совпадают. Сведения не показаны.',
              'private_or_residential' || 'incompatible_building_type' =>
                'Подходящий публичный объект не определён.',
              _ => 'Однозначный публичный объект в этом контуре не найден.',
            })
          else ...[
            if (operatorSite)
              _MapDisclosure(data: data)
            else ...[
              const SizedBox(height: 8),
              Text(
                data.name,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (data.category case final String category)
                Text('Категория карты: $category'),
              if (data.address.isNotEmpty) Text(data.address),
              if (data.locality.isNotEmpty && data.locality != data.address)
                Text(data.locality),
              if (data.aliases.isNotEmpty)
                Text(
                  'Другие названия: ${data.aliases.join(', ')}',
                  style: secondary,
                ),
              const SizedBox(height: 6),
              Text(
                data.scope == 'site'
                    ? data.reason == 'explicit_named_public_footprint'
                          ? 'Публичное место, указанное для контура на карте. Это не обязательно название или назначение каждого здания.'
                          : 'Публичный объект внутри контура здания. Это не обязательно название или назначение всего здания.'
                    : 'Название или тип, указанные для контура на карте. Это не подтверждённые исторические сведения.',
                style: secondary,
              ),
              if (data.snapshot case final date?)
                Text(
                  'Снимок карты: ${date.day}.${date.month}.${date.year} (UTC)',
                  style: secondary,
                ),
              if (data.source case final Uri source)
                TextButton(
                  onPressed: () => launchUrl(source),
                  child: const Text('© OpenStreetMap · объект на карте'),
                ),
            ],
          ],
          if (!operatorSite)
            if (data?.siteEvidence case final ReviewedSiteEvidence reviewed)
              _ReviewedSiteFacts(evidence: reviewed),
          if (data?.accepted == true &&
              data?.scope == 'site' &&
              data?.sourceId == siteSourceId) ...[
            if (siteInfo.isNotEmpty) _SiteFacts(info: siteInfo),
            if (siteStatus == 'not_found')
              const Text('Дополнительных сведений о месте пока не найдено.')
            else if (siteStatus == 'failed')
              const Text('Исследование места не завершилось успешно.')
            else if (siteStatus == 'researching')
              const Text('Идёт исследование публичного объекта.'),

            if (siteAction != null &&
                data?.siteEvidence?.unresolvedLabel != true) ...[
              const SizedBox(height: 8),
              const Text(
                'Исследование относится только к публичному объекту в здании.',
              ),
              if (accuracyLabel != null) Text('Точность: ${accuracyLabel}'),
              siteAction!,
            ],
          ],
          if (data?.accepted != true) Text('© OpenStreetMap', style: secondary),
        ],
      ),
    );
    return Padding(
      key: const ValueKey('osm-evidence-panel'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: glass == null
          ? Card(margin: EdgeInsets.zero, child: content)
          : GlassSurface(
              radius: 20,
              blur: false,
              minTint: .5,
              shadow: false,
              child: content,
            ),
    );
  }
}

/// In operator-reviewed cases, keep the raw map label and attribution
/// independently available without repeating the place summary.
class _MapDisclosure extends StatelessWidget {
  const _MapDisclosure({required this.data});
  final OsmEvidence data;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    key: const ValueKey('site-map-disclosure'),
    title: const Text('Подпись и данные карты'),
    tilePadding: EdgeInsets.zero,
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    children: [
      Text(data.name),
      const Text('Подпись OpenStreetMap; не подтверждение названия здания.'),
      if (data.category case final category?)
        Text('Категория карты: $category'),
      if (data.address.isNotEmpty) Text(data.address),
      if (data.locality.isNotEmpty && data.locality != data.address)
        Text(data.locality),
      if (data.aliases.isNotEmpty)
        Text('Другие названия: ${data.aliases.join(', ')}'),
      if (data.snapshot case final date?)
        Text('Снимок карты: ${date.day}.${date.month}.${date.year} (UTC)'),
      if (data.source case final Uri source)
        TextButton(
          onPressed: () => launchUrl(source),
          style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
          child: const Text('© OpenStreetMap · объект на карте'),
        ),
    ],
  );
}

String? _reviewedCategory(String category) => const {
  'religious_site': 'Религиозное место',
  'resort': 'Курорт',
  'hotel': 'Гостиница',
  'shrine': 'Святилище',
  'restaurant': 'Ресторан',
}[category];

/// Presented near the existing building title; never used as the building
/// title/address or as input to search, photo or drawing eligibility.
class ReviewedPlaceSummary extends StatelessWidget {
  const ReviewedPlaceSummary({super.key});

  static ReviewedSiteEvidence? evidenceOf(BuildContext context) {
    final evidence = OsmEvidenceScope.of(context)?.evidence?.siteEvidence;
    return evidence?.relationship == 'reviewed_operator_site' ? evidence : null;
  }

  @override
  Widget build(BuildContext context) {
    final evidence = evidenceOf(context);
    if (evidence == null) return const SizedBox.shrink();
    final secondary =
        Theme.of(context).extension<GlassColors>()?.secondaryLabel ??
        Theme.of(context).colorScheme.onSurfaceVariant;
    final content = Padding(
      key: const ValueKey('reviewed-site-evidence'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Сведения о месте · бета',
            style: TextStyle(color: secondary, fontSize: 13),
          ),
          Semantics(
            header: true,
            child: Text(
              evidence.name,
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
            ),
          ),
          if (_reviewedCategory(evidence.category) case final category?)
            Text(category),
          if (evidence.address.isNotEmpty)
            Text('Адрес места: ${evidence.address}'),
          const SizedBox(height: 4),
          Text(
            'Место в здании, не данные о здании',
            style: TextStyle(color: secondary),
          ),
          ExpansionTile(
            key: const ValueKey('reviewed-site-sources'),
            title: const Text('Источники места'),
            tilePadding: EdgeInsets.zero,
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
                ? AnimationStyle.noAnimation
                : null,
            children: [
              const Text('Оператор и независимый источник'),
              Text('Издатель: ${evidence.publisher}'),
              Text(
                'Проверено: ${evidence.checkedAt.day}.${evidence.checkedAt.month}.${evidence.checkedAt.year}',
              ),
              Text(
                evidence.license == 'public factual identifiers only; no content or image license asserted'
                    ? 'Только общедоступные факты; права на текст и изображения не заявлены'
                    : evidence.license.isEmpty
                    ? 'Права не указаны · только ссылка и сведения о месте'
                    : 'Лицензия: ${evidence.license}',
              ),
              TextButton(
                onPressed: () => launchUrl(evidence.source),
                style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                child: const Text('Официальный сайт'),
              ),
              if (evidence.corroboratingSource case final Uri source)
                TextButton(
                  onPressed: () => launchUrl(source),
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                  child: Text(
                    'Независимый источник: ${evidence.corroboratingPublisher}',
                  ),
                ),
              if (evidence.addressSource case final Uri source)
                TextButton(
                  onPressed: () => launchUrl(source),
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                  child: const Text('Источник адреса'),
                ),
              if (evidence.catalog case final Uri catalog)
                TextButton(
                  onPressed: () => launchUrl(catalog),
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                  child: const Text('Каталог и условия использования'),
                ),
            ],
          ),
        ],
      ),
    );
    return content;
  }
}

/// Site-only facts are constrained to name and purpose; never project them
/// into HouseData, photo, architect, year, style, or building identity.
class _SiteFacts extends StatelessWidget {
  const _SiteFacts({required this.info});
  final Map<String, dynamic> info;

  @override
  Widget build(BuildContext context) {
    final facts = ResearchFact.parseMap(info);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        const Text(
          'Сведения об объекте в здании',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const Text('Не сведения о здании целиком.'),
        for (final key in const ['name', 'purpose'])
          if (info[key] case final Map raw)
            if (raw['value'] case final String value when value.isNotEmpty)
              if (facts[key]?.source case final Uri source
                  when source.scheme == 'https' && source.userInfo.isEmpty) ...[
                const SizedBox(height: 6),
                Text(key == 'name' ? 'Название места' : 'Назначение места'),
                Text(value),
                if (facts[key]!.aiFound)
                  ResearchProvenance(fact: facts[key])
                else
                  TextButton(
                    onPressed: () => launchUrl(source),
                    child: Text(
                      'Источник: ${facts[key]?.sourceTitle ?? source.host}',
                    ),
                  ),
              ],
      ],
    );
  }
}

/// This display-only source match is neither an architectural fact nor a
/// replacement for the unmodified OSM label shown above.
class _ReviewedSiteFacts extends StatelessWidget {
  const _ReviewedSiteFacts({required this.evidence});
  final ReviewedSiteEvidence evidence;

  @override
  Widget build(BuildContext context) {
    final secondary = TextStyle(
      color:
          Theme.of(context).extension<GlassColors>()?.secondaryLabel ??
          Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: 13,
    );
    final sameAddress =
        evidence.relationship == 'official_name_at_same_address';
    final former =
        evidence.relationship == 'operator_confirmed_former_site_name';
    final shrine = evidence.relationship == 'reviewed_public_shrine_site';
    final operatorSite = evidence.relationship == 'reviewed_operator_site';
    final category = _reviewedCategory(evidence.category);
    final license = switch (evidence.license) {
      'Creative Commons Attributions (version unspecified in catalog)' =>
        'Creative Commons Attribution (версия в каталоге не указана)',
      'public factual identifiers only; no content or image license asserted' =>
        'Только общедоступные факты; права на текст и изображения не заявлены',
      '' => 'Не указана; ссылка на источник без разрешения на копирование',
      _ => evidence.license,
    };
    final checked = evidence.checkedAt;
    return Column(
      key: const ValueKey('reviewed-site-evidence'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const Text(
          'Сведения о месте',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          operatorSite
              ? 'Оператор и независимый источник'
              : former
              ? 'Официальный сайт оператора указывает:'
              : shrine
              ? 'Местный источник описывает публичное святилище:'
              : sameAddress
              ? 'По этому адресу официальный сайт указывает:'
              : 'Место в государственном реестре:',
        ),
        Text(
          evidence.name,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        if (evidence.mapLabelNotice case final String notice)
          Text(notice, style: secondary),
        if (evidence.historicalName.isNotEmpty)
          Text('Прежнее название: ${evidence.historicalName}'),
        if (category != null) Text('Категория места: $category'),
        if (evidence.address.isNotEmpty) Text(evidence.address),
        const SizedBox(height: 5),
        Text(
          operatorSite
              ? 'Официальный сайт и независимый источник подтверждают место, а не контур отдельного здания. Это не сведения о здании целиком.'
              : former
              ? 'Подтверждено прежнее название места, не история конкретного здания или юридическая преемственность.'
              : shrine
              ? 'Сопоставлено публичное святилище по местному источнику, не государственному реестру и не отдельному зданию.'
              : sameAddress
              ? 'Совпадает адрес, но тождество конкретного здания или переименование не подтверждены.'
              : 'Сопоставлено публичное место, а не контур отдельного здания. Это не сведения о здании целиком.',
          style: secondary,
        ),
        const SizedBox(height: 6),
        Text('Издатель: ${evidence.publisher}', style: secondary),
        Text(
          'Проверено: ${checked.day}.${checked.month}.${checked.year}',
          style: secondary,
        ),
        Text('Лицензия: $license', style: secondary),
        TextButton(
          onPressed: () => launchUrl(evidence.source),
          child: Text(
            former || sameAddress || operatorSite
                ? 'Официальный сайт'
                : shrine
                ? 'Местный источник'
                : 'Запись в реестре',
          ),
        ),
        if (evidence.corroboratingSource case final Uri source)
          TextButton(
            onPressed: () => launchUrl(source),
            child: Text(
              'Независимый источник: ${evidence.corroboratingPublisher}',
            ),
          ),
        if (evidence.unresolvedLabel)
          const Text('Новый поиск по этой подписи карты недоступен.'),
        if (evidence.historicalNameSource case final Uri source)
          TextButton(
            onPressed: () => launchUrl(source),
            child: const Text('Источник прежнего названия'),
          ),
        if (evidence.addressSource case final Uri source)
          TextButton(
            onPressed: () => launchUrl(source),
            child: const Text('Источник адреса'),
          ),
        if (evidence.locationEvidence case final Uri source)
          TextButton(
            onPressed: () => launchUrl(source),
            child: const Text(
              'Опубликованный указатель места (не точная привязка здания)',
            ),
          ),
        if (evidence.catalog case final Uri catalog)
          TextButton(
            onPressed: () => launchUrl(catalog),
            child: const Text('Каталог и условия использования'),
          ),
      ],
    );
  }
}
