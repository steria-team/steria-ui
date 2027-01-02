import 'press_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable, listEquals, setEquals;
import 'package:steriaf/bloc/house/building_research.dart';
import 'steria_motion.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

import 'fact_accuracy_badge.dart';
import 'building_reliability.dart';
import 'sheet_fact_group.dart';
import 'research_provenance.dart';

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
    if (house.accuracy('address_candidate') case final fact? when fact.displayConfidence != BuildingFactConfidence.unknown)
      CardFact(
        field: 'address_candidate',
        title: 'Адрес по источнику',
        value: fact.value ?? {for (final source in fact.sources) ?source.value}.join(' или '),
        note: 'Отдельный адрес из источника; адрес на карте и маршрут не изменены.',
        accuracy: fact,
      ),
    if (house.fact('site_address') case final site?)
      CardFact(
        field: 'site_address',
        title: 'Адрес места (не здания)',
        value: site.value ?? '',
        note: 'Вероятное соответствие публичного места, не адрес отдельного здания.',
        accuracy: reliabilityFact(site.value, null, site),
      ),
    plain(
      'architect',
      house.architectOrBuilder ? 'Архитекторы или строители' : 'Архитекторы',
      house.architect,
    ),
    plain('years', 'Год постройки', house.year),
    if (house.accuracy('year_candidate') case final fact? when fact.displayConfidence != BuildingFactConfidence.unknown)
      CardFact(
        field: 'year_candidate',
        title: 'Возможный год постройки',
        value: fact.value ?? {for (final source in fact.sources) ?source.value}.join(' или '),
        note: fact.conflict
            ? 'Источники расходятся; эти даты не подтверждены.'
            : 'Кандидат для проверки, не установленный год постройки.',
        accuracy: fact,
      ),
    plain('style', 'Стиль', house.style),
    // Only registers of apartment houses have these. Nobody searches for
    // them, so they are not listed among the unknown.
    for (final (field, title) in const [('floors', 'Этажей'), ('series', 'Серия дома')])
      if (house.accuracy(field) case final fact? when fact.displayConfidence != BuildingFactConfidence.unknown)
        plain(field, title, fact.value),
    // Thai register notices identify a record, not a construction date.
    for (final (field, title) in const [('heritage_status', 'Реестр памятников'), ('condominium_registered', 'Регистрация кондоминиума')])
      if (house.accuracy(field) case final fact? when fact.displayConfidence != BuildingFactConfidence.unknown)
        plain(field, title, fact.value ?? {for (final source in fact.sources) ?source.value}.join(' или ')),
    // The opening is never the year of construction. Two sources may differ.
    if (house.accuracy('opened') case final fact? when fact.displayConfidence != BuildingFactConfidence.unknown)
      plain('opened', 'Торговый центр открыт',
          fact.value ?? {for (final source in fact.sources) ?source.value}.join(' или ')),
  ];
  // Construction year is the foremost architectural fact in every city.
  const order = ['years', 'year_candidate', 'opened', 'heritage_status', 'condominium_registered', 'floors', 'series', 'style', 'purpose', 'original_purpose', 'address', 'address_candidate', 'site_address', 'architect'];
  result.sort((a, b) => order.indexOf(a.field).compareTo(order.indexOf(b.field)));
  return result;
}

/// Treat only an explicit usable year literal as the prominent value. A
/// legacy sentinel or a canonical unknown stays an honest empty year.
String primaryYearText(CardFact fact) {
  if (fact.field != 'years' || !fact.known) return '';
  final value = fact.value.trim();
  if (RegExp(r'^(?:[-–—?]+|неизвест(?:но|ен|на|ный)?|не установл(?:ен|ено|ена)|не определ[её]н(?:о|а)?|not determined|unknown|n/a)$',
      caseSensitive: false).hasMatch(value)) return '';
  return value;
}

/// One year label shared by the map sheet's compact, medium and full card.
String buildingSheetYearText(CardFact fact,Set<String> filtered) {
  if(fact.accuracy?.conflict==true)return 'Год: разночтения';
  final value=primaryYearText(fact);
  if(value.isNotEmpty)return value;
  if(filtered.contains('years'))return 'Год скрыт точностью';
  return 'Год неизвестен';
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
          sourceId: legacy.sourceId,
          evidence: legacy.precision == 'associated_site_address'
              ? legacy.siteAddressEvidence ?? 'source_dataset'
              : null,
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
    fact: reliabilityFact(
      (house.name.trim() == house.address.trim() ||
          house.name == 'Здание без названия') &&
          house.fact('name')?.value?.trim() != house.name.trim()
          ? null : house.name,
      house.accuracy('name'), house.fact('name')),
    filtered: filteredFields.contains('name'),
  ),
  for (final fact in facts)
    if (fact.field != 'address_candidate' || !filteredFields.contains(fact.field))
    ReliabilityField(
      field: fact.field,
      title: fact.title,
      fact: reliabilityFact(fact.value, fact.accuracy, fact.provenance,
          purpose: fact.purpose),
      filtered: filteredFields.contains(fact.field),
      note: fact.note,
    ),
  // Raw OSM start_date metadata is contextual evidence only: do not add
  // a CardFact, change the prominent year, or count it as a search result.
  if (!filteredFields.contains('osm_start_date_milestone'))
    if (house.accuracy('osm_start_date_milestone') case final fact? when fact.displayConfidence != BuildingFactConfidence.unknown)
      ReliabilityField(
        field: 'osm_start_date_milestone',
        title: 'Дата из OpenStreetMap (start_date)',
        fact: fact,
        note: 'Не год постройки: исходная дата OpenStreetMap, её смысл не подтверждён.',
      ),
  if (filteredFields.contains('osm_start_date_milestone'))
    const ReliabilityField(
      field: 'osm_start_date_milestone',
      title: 'Дата из OpenStreetMap (start_date)',
      fact: BuildingFact(),
      filtered: true,
    ),
  for (final (field,title) in const [('address_candidate','Адрес по источнику'),('year_candidate','Возможный год постройки'),('opened','Торговый центр открыт'),('heritage_status','Реестр памятников'),('condominium_registered','Регистрация кондоминиума'),('floors','Этажей'),('series','Серия дома'),('site_address','Адрес места (не здания)')])
    if (filteredFields.contains(field) && (field == 'address_candidate' || !facts.any((fact)=>fact.field==field)))
      ReliabilityField(field:field,title:title,fact:const BuildingFact(),filtered:true),
];

/// Uses the exact facts currently displayed (including stabilized late facts).
typedef CardSearchResultBuilder = Widget Function(
  HouseData house, List<CardFact> facts, Set<String> filtered,
);

/// Unified research uses one always-expanded result; legacy stays unchanged.
class BuildingCardFacts extends StatefulWidget {
  const BuildingCardFacts({
    super.key,
    required this.house,
    required this.facts,
    required this.row,
    this.mode,
    this.filteredFields = const {},
    this.afterPrimary,
    this.stabilizeLateFacts = false,
    this.loading = false,
    this.scrollController,
    this.activeContact,
    this.beforePrimary,
    this.externalAnchor,
    this.searchResult,
    this.centeredSheetYear=false,this.sheetSupplement,this.sheetYearBuilder,
  });

  final HouseData house;
  final List<CardFact> facts;
  final ResearchAccuracy? mode;
  final Set<String> filteredFields;
  // Read status, place preview and explicit share/route actions; placing them
  // after the primary year/address keeps the facts above the fold.
  final Widget? afterPrimary;

  /// Glass details preserve the reading anchor while genuinely late values
  /// arrive. Classic retains its existing layout and immediate projection.
  final bool stabilizeLateFacts, loading;
  final ScrollController? scrollController;
  /// Raw card contacts may outlive a paused scroll activity on web/touch.
  final ValueListenable<bool>? activeContact;
  /// The name's actual evidence follows the same projection as other facts.
  final Widget? Function(HouseData shown)? beforePrimary;
  final GlobalKey? externalAnchor;
  final CardSearchResultBuilder? searchResult;
  final bool centeredSheetYear;
  final VoidCallback? sheetSupplement;
  final Widget Function(String text)? sheetYearBuilder;


  /// Draws a field in the current design.
  final Widget Function(int index, CardFact fact) row;

  @override
  State<BuildingCardFacts> createState() => _BuildingCardFactsState();
}

class _BuildingCardFactsState extends State<BuildingCardFacts> {
  late HouseData _shownHouse;
  late List<CardFact> _shownFacts;
  late ResearchAccuracy? _shownMode;
  late Set<String> _shownFiltered;
  late bool _shownLoading;
  final _anchors = <String, GlobalKey>{};
  final _late = <String, int>{};
  int _revision = 0, _anchorRevision = 0;
  ScrollPosition? _position;
  bool _pending = false, _settleScheduled = false;
  double? _reservedAfterPrimary;

  String? _identity(HouseData house) => BuildingResearchIdentity.of(house)?.key;

  @override
  void initState() {
    super.initState();
    _readLatest();
    widget.activeContact?.addListener(_activityChanged);
    if (widget.stabilizeLateFacts) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _bindPosition();
      });
    }
  }

  void _readLatest() {
    _shownHouse = widget.house;
    _shownFacts = widget.facts;
    _shownMode = widget.mode;
    _shownFiltered = widget.filteredFields;
    _shownLoading = widget.loading;
  }

  void _bindPosition() {
    final controller = widget.scrollController;
    final next = widget.stabilizeLateFacts &&
        controller != null && controller.hasClients &&
        controller.positions.length == 1 ? controller.position : null;
    if (identical(next, _position)) return;
    _position?.isScrollingNotifier.removeListener(_activityChanged);
    _position = next;
    _position?.isScrollingNotifier.addListener(_activityChanged);
  }

  static Map<String, CardFact> _byField(List<CardFact> facts) =>
      {for (final fact in facts) fact.field: fact};

  // Compare actual displayed values and evidence, not object identity or
  // guessed fields. A correction/conflict/inaccuracy must never be held.
  static List<Object?> _signature(CardFact f) {
    final a = f.accuracy;
    final p = f.provenance;
    final purpose = f.purpose;
    return [
      f.field, f.title, f.value, f.note, f.known,
      a?.value, a?.confidence, a?.conflict, a?.checkedAt,
      for (final source in a?.sources ?? const <BuildingFactSource>[])
        (source.value, source.url, source.title, source.license,
         source.licenseUrl, source.match, source.snapshot, source.checkedAt,
         source.confidence, source.evidence, source.precision),
      p?.value, p?.aiFound, p?.sourceReported, p?.verifiedPurpose,
      p?.source, p?.sourceTitle, p?.sourceLicense, p?.sourceLicenseUrl,
      p?.sourceMatch, p?.sourceSnapshot, p?.precision,
      purpose?.now, purpose?.was, purpose?.ai,
      ...?purpose?.sources,
    ];
  }

  bool _sameFact(CardFact a, CardFact b) =>
      listEquals(_signature(a), _signature(b));

  bool _sameFacts(List<CardFact> a, List<CardFact> b) =>
      a.length == b.length &&
      List.generate(a.length, (i) => _sameFact(a[i], b[i])).every((v) => v);

  bool get _sameIdentity {
    final old = _identity(_shownHouse);
    return old != null && old == _identity(widget.house);
  }

  static Object? _photoSignature(HousePhoto? photo) => photo == null ? null :
      (photo.url, photo.asset, photo.page, photo.author, photo.license,
       photo.licenseUrl, photo.captureDate, photo.visualScope, photo.currentAppearanceVerified);

  CardFact _nameFact(HouseData h) => CardFact(
    field: 'name', title: 'Название', value: h.name,
    accuracy: h.accuracy('name'), provenance: h.fact('name'),
  );

  CardFact _milestoneFact(HouseData h) => CardFact(
    field: 'osm_start_date_milestone',
    title: 'Дата из OpenStreetMap (start_date)',
    value: h.accuracy('osm_start_date_milestone')?.value ?? '',
    accuracy: h.accuracy('osm_start_date_milestone'),
  );

  bool get _readingActive => widget.activeContact?.value == true ||
      _position?.isScrollingNotifier.value == true;

  // First partial canonical answer promotes old bare legacy literals to
  // source_reported facts in applyBuildingResearch. That representation
  // change is not a correction: only the precise no-evidence/no-conflict
  // legacy fallback with identical literal and label qualifies. In particular
  // a real source replacement, conflict, hidden value, or checked date wins
  // immediately; do not infer that all confidence changes are additive.
  bool _sameReadingFact(CardFact old, CardFact next) {
    if (_sameFact(old, next)) return true;
    final a = next.accuracy;
    return !_shownHouse.hasCanonicalFacts && widget.house.hasCanonicalFacts &&
        old.accuracy == null && old.provenance == null && next.provenance == null &&
        old.purpose == null && next.purpose == null &&
        old.field == next.field && old.title == next.title &&
        old.value.isNotEmpty && old.value == next.value && old.note == next.note &&
        old.known && next.known &&
        a != null && a.value == next.value &&
        a.confidence == (petersburgCatalogue(_shownHouse, old.field)
            ? BuildingFactConfidence.verified
            : BuildingFactConfidence.sourceReported) &&
        !a.conflict && a.checkedAt == null && a.sources.isEmpty;
  }

  bool _additionOnly() {
    if (!_sameIdentity || _shownMode != widget.mode ||
        !setEquals(_shownFiltered, widget.filteredFields) ||
        !_sameReadingFact(_nameFact(_shownHouse), _nameFact(widget.house)) ||
        (_milestoneFact(_shownHouse).known &&
          !_sameFact(_milestoneFact(_shownHouse), _milestoneFact(widget.house))) ||
        _photoSignature(_shownHouse.photo) != _photoSignature(widget.house.photo)) return false;
    final old = _byField(_shownFacts);
    final next = _byField(widget.facts);
    if (old.values.where((f) => f.known).any((f) =>
        next[f.field] == null || !next[f.field]!.known ||
        !_sameReadingFact(f, next[f.field]!))) return false;
    return next.values.any((f) => f.known && old[f.field]?.known != true);
  }

  Rect? _rect(GlobalKey? key) {
    final box = key?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final origin = box.localToGlobal(Offset.zero);
    if (!origin.dx.isFinite || !origin.dy.isFinite) return null;
    return origin & box.size;
  }

  /// New rows keep their canonical slots. Before the next layout, remember
  /// the exact unchanged visible row (or nearby section) and its screen Y.
  /// Compensate only an idle position; never pull against real user input.
  ({GlobalKey key, double top, double pixels, ScrollPosition position})? _captureAnchor() {
    final pos = _position;
    if (pos == null || !pos.hasPixels || _readingActive ||
        pos.pixels <= pos.minScrollExtent || !_sameIdentity) return null;
    final next = _byField(widget.facts);
    final old = _byField(_shownFacts);
    final top = MediaQuery.paddingOf(context).top + 58;
    final bottom = MediaQuery.sizeOf(context).height -
        MediaQuery.paddingOf(context).bottom;
    // Match the actual rendered order (year/address first, then known
    // secondary facts). When a new row is inserted above an already visible
    // unchanged fact, keep the downstream reading row in place instead of
    // anchoring above the insertion and pushing the visible reader down.
    // If nothing downstream is visible, keep the first visible old row.
    final order = [
      if (next.containsKey('years')) 'years',
      if (next['address']?.known == true) 'address',
      for (final fact in widget.facts)
        if (fact.known && fact.field != 'years' && fact.field != 'address')
          fact.field,
    ];
    final lastAdded = order.lastIndexWhere((field) =>
        next[field]?.known == true && old[field]?.known != true);
    GlobalKey? chosen;
    double? chosenTop;
    var chosenDownstream = false;
    void consider(GlobalKey? key, {bool downstream = false}) {
      if (key == null) return;
      final rect = _rect(key);
      if (rect == null || rect.bottom <= top || rect.top >= bottom) return;
      if (chosenTop == null || (downstream && !chosenDownstream) ||
          (downstream == chosenDownstream && rect.top < chosenTop!)) {
        chosen = key;
        chosenTop = rect.top;
        chosenDownstream = downstream;
      }
    }
    for (final entry in old.entries) {
      final updated = next[entry.key];
      if (entry.value.known && updated?.known == true &&
          _sameReadingFact(entry.value, updated!)) {
        consider(_anchors[entry.key], downstream:
          lastAdded >= 0 && order.indexOf(entry.key) > lastAdded);
      }
    }
    if (chosen == null) consider(widget.externalAnchor);
    if (chosen == null && _shownLoading == widget.loading)
      consider(_anchors['after-primary']);
    if (chosen == null) consider(_anchors['reliability']);
    if (chosen == null) return null;
    return (key: chosen!, top: chosenTop!, pixels: pos.pixels, position: pos);
  }

  void _restoreAnchor(
      ({GlobalKey key, double top, double pixels, ScrollPosition position})? anchor) {
    if (anchor == null) return;
    final revision = ++_anchorRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || revision != _anchorRevision ||
          !identical(_position, anchor.position)) return;
      final pos = anchor.position;
      if (!pos.hasPixels || !pos.hasContentDimensions ||
          _readingActive || (pos.pixels - anchor.pixels).abs() > .75) return;
      final rect = _rect(anchor.key);
      if (rect == null) return;
      final target = (pos.pixels + rect.top - anchor.top)
          .clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble();
      if ((pos.pixels - target).abs() > .75) pos.jumpTo(target);
    });
  }

  void _projectLatest({bool anchor = true}) {
    ++_anchorRevision; // invalidate any earlier layout callback
    final old = _byField(_shownFacts);
    final same = _sameIdentity;
    final sameMode = _shownMode == widget.mode;
    final changed = !_sameFacts(_shownFacts, widget.facts) ||
        !_sameFact(_nameFact(_shownHouse), _nameFact(widget.house)) ||
        !_sameFact(_milestoneFact(_shownHouse), _milestoneFact(widget.house)) ||
        _photoSignature(_shownHouse.photo) != _photoSignature(widget.house.photo) ||
        _shownLoading != widget.loading ||
        !setEquals(_shownFiltered, widget.filteredFields);
    final captured = anchor && changed ? _captureAnchor() : null;
    if (!same || !sameMode) _late.clear();
    if (!same) {
      _anchors.clear();
      ++_anchorRevision;
    }
    if (same && sameMode && widget.stabilizeLateFacts) {
      for (final fact in widget.facts) {
        if (fact.known && old[fact.field]?.known != true) {
          _late[fact.field] = ++_revision;
        } else if (!fact.known) {
          _late.remove(fact.field);
        }
      }
    }
    _readLatest();
    _pending = false;
    _reservedAfterPrimary = null;
    _restoreAnchor(captured);
  }

  @override
  void didUpdateWidget(covariant BuildingCardFacts oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.activeContact, widget.activeContact)) {
      oldWidget.activeContact?.removeListener(_activityChanged);
      widget.activeContact?.addListener(_activityChanged);
    }
    _bindPosition();
    if (!widget.stabilizeLateFacts) {
      _late.clear();
      _pending = false;
      _readLatest();
      return;
    }
    if (_additionOnly() && _readingActive) {
      // Only additive exact facts may wait until the gesture settles. A
      // mode change, correction, identity change or hidden/conflicting old
      // field immediately wins. Keep space for a shrinking load/status row
      // without pretending an unknown fact has a value.
      _reservedAfterPrimary ??= _rect(_anchors['after-primary'])?.height;
      _pending = true;
    } else {
      _projectLatest();
    }
  }

  void _activityChanged() {
    if (!_pending || _readingActive || _settleScheduled) return;
    _settleScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _settleScheduled = false;
      if (!mounted || !_pending || _readingActive) return;
      setState(() => _projectLatest());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _position?.isScrollingNotifier.removeListener(_activityChanged);
    widget.activeContact?.removeListener(_activityChanged);
    super.dispose();
  }

  Widget _anchored(String id, Widget child) => !widget.stabilizeLateFacts
      ? child
      : KeyedSubtree(key: _anchors.putIfAbsent(id, () => GlobalKey()), child: child);

  Widget _factRow(int index, CardFact fact) {
    Widget child = widget.row(index, fact);
    final arrived = _late[fact.field];
    // The old value is never cross-faded; only the newly approved literal
    // fades in. Initial facts and accuracy-mode filtering are immediate.
    if (arrived != null && fact.known && widget.stabilizeLateFacts) {
      child = TweenAnimationBuilder<double>(
        key: ValueKey(('late-fact', fact.field, arrived)),
        tween: Tween(begin: 0, end: 1),
        duration: SteriaMotion.reducedFade,
        builder: (context, value, child) => Opacity(opacity: value, child: child),
        child: child,
      );
    }
    return _anchored(fact.field, child);
  }

  static String _short(String field) => switch (field) {
    'purpose' => 'назначение',
    'original_purpose' => 'первоначальное назначение',
    'address' => 'адрес',
    'site_address' => 'адрес места',
    'architect' => 'архитектор',
    'years' => 'год',
    'style' => 'стиль',
    'opened' => 'год открытия',
    'floors' => 'этажи',
    'series' => 'серия',
    _ => field,
  };

  @override
  Widget build(BuildContext context) {
    final house = _shownHouse;
    final filteredFields = _shownFiltered;
    final facts = filteredFields.contains('address_candidate')
        ? _shownFacts.where((fact) => fact.field != 'address_candidate').toList()
        : _shownFacts;
    final mode = _shownMode;
    final beforePrimary = widget.beforePrimary?.call(house);
    final afterPrimary = widget.afterPrimary;
    final primaryStatus = afterPrimary == null && _reservedAfterPrimary == null
        ? null
        : KeyedSubtree(
            key: const ValueKey('building-card-after-primary'),
            child: _anchored('after-primary',
              _reservedAfterPrimary == null
                  ? afterPrimary!
                  : ConstrainedBox(
                      constraints: BoxConstraints(minHeight: _reservedAfterPrimary!),
                      child: afterPrimary ?? const SizedBox.shrink(),
                    ),
            ),
          );
    final row = widget.row;
    final year = facts.where((fact) => fact.field == 'years').firstOrNull;
    final address = facts.where((fact) => fact.field == 'address' && fact.known).firstOrNull;
    // Primary facts are rendered once, not a second copy of a text summary.
    final primary = [if (year != null) year, if (address != null) address];
    final known = [
      for (final fact in facts)
        if (fact.known && !primary.contains(fact)) fact,
    ];
    final unknown = [
      for (final fact in facts)
        if (!fact.known && !primary.contains(fact)) fact,
    ];
    final hidden = unknown.where((f) => filteredFields.contains(f.field)).toList();
    final missing = unknown.where((f) => !filteredFields.contains(f.field)).toList();
    final folded = [
      if (missing.isNotEmpty)
        widget.stabilizeLateFacts && _shownLoading
            ? 'Уточняются сведения о здании'
            : !facts.any((fact) => fact.known && fact.field != 'site_address' && fact.field != 'year_candidate' && fact.field != 'address_candidate') && hidden.isEmpty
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
      for (final fact in facts.where((fact) => fact.known)) fact.accuracy,
    ].any((fact) => fact != null && fact.displayConfidence.unchecked);
    if(widget.centeredSheetYear){
      // Shared canonical facts in the order of the owner's mock-up, followed
      // by reliability and completion in the same list.
      final sheetFacts=[if(address!=null)address,...known];
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(beforePrimary!=null)beforePrimary,
        if(year!=null)KeyedSubtree(key:const ValueKey('building-primary-year'),child:_anchored('years',Column(children:[
          Semantics(container:true,child:widget.sheetYearBuilder?.call(buildingSheetYearText(year,filteredFields))??Text(buildingSheetYearText(year,filteredFields),textAlign:TextAlign.center,
            style:const TextStyle(fontSize:19,height:1.16,fontWeight:FontWeight.w600))),
          if(year.accuracy case final evidence?)...[
            if(evidence.displayConfidence!=BuildingFactConfidence.verified)FactStatusText(fact:evidence),
          ]else if(year.provenance?.needsLabel==true)ResearchProvenance(fact:year.provenance),
        ]))),
        ?primaryStatus,
        const SizedBox(height:14),
        SheetFactGroup(children:[
          for(final (index,fact) in sheetFacts.indexed)_factRow(index,fact),
          _anchored('reliability',BuildingReliabilitySummary(fields:buildingReliabilityFields(house,facts,filteredFields:filteredFields),
            mode:mode,photo:house.photo,sheetMode:true)),
          if(widget.sheetSupplement!=null)ListTile(key:const ValueKey('building-sheet-completion'),
            title:const Text('Дополнить карточку'),trailing:const Icon(Icons.chevron_right,size:20),
            contentPadding:const EdgeInsets.symmetric(horizontal:2),minTileHeight:48,onTap:widget.sheetSupplement),
        ]),
        if(unchecked)Padding(padding:const EdgeInsets.only(top:8),child:Text(
          'Непроверенные сведения отмечены отдельно. Источники и проверка — в надёжности сведений.',
          style:TextStyle(color:muted,fontSize:13))),
        if(widget.sheetSupplement==null && widget.searchResult!=null)widget.searchResult!(house,facts,filteredFields),
        if(widget.sheetSupplement==null && widget.searchResult==null && unknown.isNotEmpty)
          Padding(padding:const EdgeInsets.only(top:8),child:Text(folded,style:TextStyle(color:muted,fontSize:13))),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (beforePrimary != null) beforePrimary,
        if (year != null)
          KeyedSubtree(
            key: const ValueKey('building-primary-year'),
            child: filteredFields.contains(year.field) && !year.known
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text('Год постройки: скрыто настройкой точности', style: TextStyle(color: muted)),
                  )
                : _factRow(0, year),
          ),
        if (address != null)
          KeyedSubtree(key: const ValueKey('building-primary-address'), child: _factRow(1, address)),
        ?primaryStatus,
        _anchored('reliability', BuildingReliabilitySummary(
          fields: buildingReliabilityFields(house, facts,
              filteredFields: filteredFields),
          mode: mode,
          photo: house.photo,
        )),
        for (final (i, fact) in known.indexed) _factRow(i + primary.length, fact),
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
        if (widget.searchResult case final result?)
          result(house, facts, filteredFields)
        else if (unknown.isNotEmpty)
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
                  row(primary.length + known.length + i, fact),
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
              SteriaPressable(
                link: true, scale: 1, highlight: true,
                  onTap: () => launchUrl(page),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      page.host.replaceFirst('www.', ''),
                      style: noteStyle.copyWith(color: accent),
                    ),
                  ),
              ),
          ],
        ),
    ],
  );
}
