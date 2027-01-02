import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng, Distance;
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/birds/bird_explorer.dart' show birdAge;
import 'package:steriaf/bloc/birds/birds.dart';
import 'package:steriaf/ui/glass/glass_house_morph.dart';

import 'bird_markers.dart';
import 'bird_player.dart';
import 'bird_sources.dart';
import 'building_card_header.dart' show shareBuilding, openBuildingDirections;
import 'building_sheet_controls.dart';
import 'catalogue_loading.dart';
import 'map_basemap.dart';
import 'map_building_preview.dart';
import 'map_building_sheet.dart';
import 'map_credits.dart';
import 'steria_sheet.dart';
export 'bird_sources.dart';

String _when(DateTime? date, {bool observation = true}) {
  if (date == null || observation && birdAge(date, birdToday) > 30)
    return 'Не видели больше 30 дней';
  String pad(int n) => n.toString().padLeft(2, '0');
  final now = birdToday;
  final day = DateUtils.isSameDay(now, date)
      ? 'Сегодня'
      : DateUtils.isSameDay(now.subtract(const Duration(days: 1)), date)
      ? 'Вчера'
      : '${pad(date.day)}.${pad(date.month)}.${date.year}';
  return date.hour == 0 && date.minute == 0
      ? day
      : '$day в ${pad(date.hour)}:${pad(date.minute)}';
}

class BirdDetails extends StatefulWidget {
  const BirdDetails({
    super.key,
    required this.api,
    required this.region,
    this.origin,
    this.now = DateTime.now,
    this.species,
    this.place,
    required this.onClose,
    required this.onSpecies,
    required this.onPlace,
    required this.onHeight,
  }) : assert((species == null) != (place == null));
  final BirdApi api;
  final String region;
  final LatLng? origin;
  final DateTime Function() now;
  final BirdSpecies? species;
  final BirdPlace? place;
  final VoidCallback onClose;
  final ValueChanged<BirdSpecies> onSpecies;
  final ValueChanged<BirdPlace> onPlace;
  final ValueChanged<double> onHeight;
  @override
  State<BirdDetails> createState() => _BirdDetailsState();
}

class _BirdDetailsState extends State<BirdDetails> with WidgetsBindingObserver {
  DateTime? _loadedAt;
  DateTime? _loadingSince;
  bool _backgrounded = false;
  // The server caches recent observations for 30 min. Re-read only on a real
  // return to the app or revealing an old compact card. Never poll in the
  // background or restart audio. Retain the current sheet while offline.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _backgrounded = true;
    } else if (state == AppLifecycleState.resumed && _backgrounded) {
      _backgrounded = false;
      _refreshIfOld();
    }
  }

  void _refreshIfOld() {
    if (!mounted ||
        _backgrounded ||
        sheet.detent == SteriaSheetDetent.closed ||
        sheet.detent == SteriaSheetDetent.compact)
      return;
    // Browsers can freeze timers, including a pending HTTP timeout.
    // An over-age request loses its generation just like a replaced bird.
    final read = _loadingSince ?? _loadedAt;
    final age = read == null ? null : widget.now().difference(read);
    if (age == null || age.isNegative || age >= const Duration(minutes: 30)) {
      _load();
    }
  }

  final sheet = SteriaSheetController()..showMedium();
  final voice = BirdVoice();
  final fullScroll = ScrollController(keepScrollOffset: false);
  final sticky = ValueNotifier(false);
  bool fullReady = false;
  void _scrollHeader() {
    if (mounted && fullScroll.hasClients)
      sticky.value =
          fullScroll.offset >=
          BuildingSheetMetrics.fullPicture(context) +
              BuildingSheetMetrics.fullTitleTop +
              28 -
              BuildingSheetMetrics.headerHeight(context);
  }

  BirdData? result;
  bool failed = false, settled = false;
  int generation = 0, index = 0;
  late SteriaSheetLayout currentLayout;
  BirdPlace? get nearest {
    final places = result?.hotspots ?? const <BirdPlace>[];
    final origin = widget.origin;
    if (places.length < 2 || origin == null) return places.firstOrNull;
    double distance(BirdPlace h) =>
        const Distance()(origin, LatLng(h.lat, h.lng));
    return places.reduce((a, b) => distance(a) <= distance(b) ? a : b);
  }

  BirdSpecies? get bird => widget.species == null
      ? null
      : result?.species.firstOrNull ?? widget.species;
  BirdPlace? get place => widget.place == null
      ? null
      : result?.hotspots.firstOrNull ?? widget.place;
  String get title => bird?.name ?? place!.name;
  String get subtitle => bird != null
      ? (bird!.scientific == title ? '' : bird!.scientific)
      : '${place!.speciesCount} видов за всё время';
  Uri get link => Uri.https(
    'ebird.org',
    bird == null ? '/hotspot/${place!.id}' : '/species/${bird!.code}',
  );
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    sheet.height.addListener(_height);
    sheet.addListener(_request);
    fullScroll.addListener(_scrollHeader);
    _load();
  }

  void _request() {
    if ((currentLayout.fraction(sheet.detent) - sheet.heightFraction).abs() >
        .001) {
      settled = false;
    }
    if (sheet.detent == SteriaSheetDetent.closed) voice.stop();
  }

  void _height() {
    widget.onHeight(currentLayout.available * sheet.heightFraction);
  }

  @override
  void didUpdateWidget(BirdDetails old) {
    super.didUpdateWidget(old);
    if (widget.species?.code != old.species?.code ||
        widget.place?.id != old.place?.id ||
        widget.region != old.region) {
      voice.stop(notify: false);
      settled =
          sheet.detent == SteriaSheetDetent.medium &&
          (currentLayout.fraction(sheet.detent) - sheet.heightFraction).abs() <
              .001;
      admittedPhotos = const [];
      fullReady = false;
      sticky.value = false;
      _loadedAt = null;
      result = null;
      failed = false;
      index = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) sheet.showMedium();
      });
      _load();
    }
  }

  Future<void> _load() async {
    final ticket = ++generation;
    final started = _loadingSince = widget.now();
    try {
      final data = widget.species != null
          ? await widget.api.detail(widget.species!.code, widget.region)
          : await widget.api.place(widget.place!.id);
      if (mounted && ticket == generation)
        setState(() {
          final photos =
              data.species.firstOrNull?.photos ?? const <BirdMedia>[];
          if (index >= photos.length)
            index = photos.isEmpty ? 0 : photos.length - 1;
          final active = voice.current;
          if (active != null &&
              !(data.species.firstOrNull?.recordings.any(
                    (m) => m.url == active.url,
                  ) ??
                  false)) {
            voice.stop();
          }
          result = data;
          _loadedAt = started;
          failed = false;
        });
    } catch (_) {
      if (mounted && ticket == generation) setState(() => failed = true);
    } finally {
      if (ticket == generation) _loadingSince = null;
    }
  }

  @override
  void dispose() {
    ++generation;
    WidgetsBinding.instance.removeObserver(this);
    fullScroll.dispose();
    sticky.dispose();
    voice.dispose();
    sheet.removeListener(_request);
    sheet.height.removeListener(_height);
    sheet.dispose();
    super.dispose();
  }

  void _dismiss() {
    sheet.dismiss();
  }

  bool _back() {
    if (collapseMapCard(sheet, currentLayout)) return true;
    _dismiss();
    return true;
  }

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: LayoutBuilder(
      builder: (context, bounds) {
        final available = bounds.maxHeight;
        final safe = MediaQuery.paddingOf(context);
        final base = mapBuildingSheetLayout(
          context,
          available: available,
          compactBottom: safe.bottom + 8,
          partialBottom: safe.bottom,
          ambiguous: false,
        );
        final layout = bird != null
            ? base
            : SteriaSheetLayout(
                available: available,
                compactHeight: base.compactHeight,
                compactBottom: base.compactBottom,
                mediumInset: mapSheetGutter,
                partialBottom: mapSheetGutter,
                mediumHeight: 516 + safe.bottom - mapSheetGutter,
                mediumLimit: .72,
              );
        currentLayout = layout;
        return SteriaSheetHost(
          key: const ValueKey('bird-detail'),
          controller: sheet,
          maxHeight: available,
          layout: layout,
          buildingMockup: true,
          gripOverPhoto: bird != null,
          onDismissed: widget.onClose,
          atTopOverride: bird == null
              ? null
              : () =>
                    sheet.detent != SteriaSheetDetent.full ||
                    !fullScroll.hasClients ||
                    fullScroll.offset <= .5,
          onBack: _back,
          contentIdentity: (
            widget.species?.code,
            widget.place?.id,
            widget.region,
          ),
          onMoving: () => settled = false,
          onSettled: (d) {
            if (!failed &&
                (d == SteriaSheetDetent.medium ||
                    d == SteriaSheetDetent.full)) {
              _refreshIfOld();
            }
            if (mounted && d == SteriaSheetDetent.full && !fullReady)
              setState(() => fullReady = true);
            if (mounted &&
                !settled &&
                (d == SteriaSheetDetent.medium || d == SteriaSheetDetent.full))
              setState(() => settled = true);
          },
          builder: (context, scroll) {
            final detent = layout.resolve(sheet.detent);
            final compact = detent == SteriaSheetDetent.compact;
            final full = detent == SteriaSheetDetent.full;
            if (bird case final item?) {
              if (settled && !compact) admittedPhotos = item.photos;
              return BlockSemantics(
                blocking: full,
                child: MapCardTransition(
                  active: true,
                  short: compact,
                  showFull: full && fullReady,
                  layout: layout,
                  sheet: sheet,
                  hasSeen: () => true,
                  markSeen: () {},
                  capsule: _compact(),
                  preview: (progress) =>
                      _preview(item, scroll, progress, layout, full),
                  fullPage: fullReady ? _full(item) : null,
                ),
              );
            }
            Widget layer(
              bool active,
              double Function(double) alpha,
              Widget child,
            ) {
              final opacity = Animation.fromValueListenable(sheet.height)
                  .drive(Animatable.fromCallback(alpha));
              return IgnorePointer(
                ignoring: !active,
                child: ExcludeFocus(
                  excluding: !active,
                  child: ExcludeSemantics(
                    excluding: !active,
                    child: AnimatedBuilder(
                      animation: opacity,
                      builder: (c, content) => Offstage(
                        offstage: opacity.value <= 0,
                        child: content,
                      ),
                      child: FadeTransition(opacity: opacity, child: child),
                    ),
                  ),
                ),
              );
            }

            return Stack(
              fit: StackFit.expand,
              children: [
                layer(
                  compact,
                  (v) => (layout.tabVisibility(v) * 2 - 1).clamp(0.0, 1.0),
                  Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(
                        top: buildingCapsuleGripSlop,
                      ),
                      child: _compact(),
                    ),
                  ),
                ),
                layer(
                  !compact,
                  (v) => ((1 - layout.tabVisibility(v)) * 2).clamp(0.0, 1.0),
                  Material(
                    color: BuildingSheetMetrics.page(context),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        SingleChildScrollView(
                          controller: scroll,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ..._place(place!, full),
                              if (result == null && !failed)
                                const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: Text(
                                    'Загрузка…',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              if (failed)
                                TextButton(
                                  onPressed: _retry,
                                  child: Text(_retryLabel),
                                ),
                              if (result?.stale == true)
                                Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Text(
                                    _stale,
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              Padding(
                                padding: EdgeInsets.only(
                                  left: 16,
                                  right: 16,
                                  bottom: safe.bottom + 4,
                                ),
                                child: Wrap(
                                  alignment: WrapAlignment.start,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    const EBirdCredit(),
                                    if (full)
                                      TextButton(
                                        onPressed: () {
                                          voice.stop();
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  const BirdSourcesPage(),
                                            ),
                                          );
                                        },
                                        child: const Text(
                                          'Источники и лицензии',
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        _controls(full),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    ),
  );
  Widget _compact() => MapCardCapsule(
    compactText: true,
    title: title,
    titleKey: const ValueKey('bird-short-title'),
    closeKey: const ValueKey('bird-short-close'),
    subtitle: Text(
      subtitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 16,
        height: 1.16,
        fontStyle: bird == null ? null : FontStyle.italic,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
    onOpen: sheet.showMedium,
    onClose: _dismiss,
  );
  Widget _controls(bool full) {
    return Positioned(
      top: full ? BuildingSheetMetrics.headerTop(context) : 17,
      left: 16,
      right: 16,
      child: Row(
        children: [
          if (full)
            BuildingSheetButton(
              key: const ValueKey('bird-back'),
              label: 'Назад',
              icon: CupertinoIcons.chevron_back,
              onTap: _back,
            ),
          const Spacer(),
          if (full)
            BuildingSheetButton(
              label: 'Поделиться',
              icon: CupertinoIcons.share,
              onTap: () => shareBuilding(context, link),
            )
          else
            BuildingSheetButton(
              key: const ValueKey('bird-detail-close'),
              label: 'Закрыть',
              icon: CupertinoIcons.xmark,
              onTap: _dismiss,
              onGlass: true,
            ),
        ],
      ),
    );
  }

  List<BirdMedia> admittedPhotos = const [];
  Widget _cover(BirdSpecies item, bool full) {
    final photos = admittedPhotos;
    final selected = photos.isEmpty
        ? null
        : photos[index.clamp(0, photos.length - 1)];
    final placeholder = Center(
      child: Semantics(
        label: 'Фото пока нет',
        child: const BirdGlyph(size: 78),
      ),
    );
    Widget photo(int i) => Image.network(
      photos[i].url,
      key: ValueKey((item.code, photos[i].sourceUrl)),
      gaplessPlayback: true,
      fit: BoxFit.contain,
      alignment: Alignment.bottomCenter,
      frameBuilder: (_, image, frame, immediate) => frame != null || immediate
          ? image
          : const Center(
              child: DelayedStaticLoading(
                child: Text(
                  'Загрузка фото…',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ),
      semanticLabel: '${item.name}, фото ${photos[i].author}',
      errorBuilder: (_, _, _) => placeholder,
    );
    return ColoredBox(
      color: const Color(0xff1a272c),
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            key: const ValueKey('bird-cover'),
            behavior: HitTestBehavior.opaque,
            onTap: full ? null : sheet.showFull,
            child: photos.isEmpty
                ? placeholder
                : !full
                ? photo(index.clamp(0, photos.length - 1))
                : PageView.builder(
                    key: ValueKey(item.code),
                    itemCount: photos.length,
                    onPageChanged: (i) => setState(() => index = i),
                    itemBuilder: (_, i) => photo(i),
                  ),
          ),
          if (!full && selected != null && !_separateCredit)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 14),
                  child: BirdCredit(media: selected, overlay: true),
                ),
              ),
            ),
        ],
      ),
    );
  }

  bool get _separateCredit =>
      MediaQuery.sizeOf(context).width < 355 ||
      MediaQuery.textScalerOf(context).scale(12) > 14 ||
      admittedPhotos.any(
        (m) => m.author.length + m.license.length + m.source.length > 43,
      );

  Widget _actions(Animation<double> progress, bool expanded) {
    final rec = bird?.recordings.firstOrNull;
    return BuildingSheetControls(
      progress: progress,
      title: title,
      year: subtitle,
      onClose: _dismiss,
      onBack: _back,
      backLabel: 'Назад',
      onShare: () => shareBuilding(context, link),
      scrolled: expanded ? sticky : null,
      primaryAction: rec == null
          ? null
          : (flat) => ListenableBuilder(
              listenable: voice,
              builder: (c, _) {
                final clip = voice.current ?? rec;
                return BuildingSheetButton(
                  key: const ValueKey('bird-voice'),
                  label:
                      '${voice.playing ? "Приостановить" : "Послушать"}: ${voiceKind(clip.type)}',
                  icon: voice.playing
                      ? CupertinoIcons.pause_fill
                      : CupertinoIcons.waveform,
                  onTap: () => voice.toggle(clip),
                  flat: flat,
                );
              },
            ),
    );
  }

  List<Widget> _title(bool full) => [
    Semantics(
      header: true,
      child: Text(
        title,
        key: ValueKey(full ? 'bird-full-title' : 'bird-title'),
        textAlign: TextAlign.center,
        maxLines: full ? null : 2,
        overflow: full ? null : TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 24,
          letterSpacing: -.32,
          height: 1.16,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    if (subtitle.isNotEmpty) ...[
      const SizedBox(height: 3),
      Text(
        subtitle,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 19,
          height: 1.16,
          fontStyle: FontStyle.italic,
        ),
      ),
    ],
    if (!bird!.translated)
      const Text('Нет русского названия', textAlign: TextAlign.center),
  ];

  Widget _preview(
    BirdSpecies item,
    ScrollController scroll,
    Animation<double> progress,
    SteriaSheetLayout layout,
    bool full,
  ) {
    final info = [
      item.family,
      _when(item.lastSeen),
    ].where((v) => v.isNotEmpty).join(' · ');
    return MapCardFrame(
      progress: progress,
      height: layout.visibleHeight(layout.fraction(SteriaSheetDetent.medium)),
      controls: _actions(progress, false),
      // The common frame grows behind the rounded page. Keep the entire
      // photograph in the visible area throughout the transition.
      cover: ColoredBox(
        color: const Color(0xff1a272c),
        child: AnimatedBuilder(
          animation: progress,
          child: _cover(item, false),
          builder: (_, child) => Padding(
            padding: EdgeInsets.only(
              bottom: progress.value * BuildingSheetMetrics.overlap,
            ),
            child: child,
          ),
        ),
      ),
      text: SingleChildScrollView(
        controller: scroll,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: full ? null : sheet.showFull,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              20,
              BuildingSheetMetrics.titleTop,
              20,
              18,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ..._title(false),
                const SizedBox(height: 6),
                FadeTransition(
                  opacity: progress.drive(
                    Animatable.fromCallback((t) => (1 - t * 2).clamp(0.0, 1.0)),
                  ),
                  child: Text(
                    [info, item.location].where((v) => v.isNotEmpty).join('\n'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.2,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (_separateCredit && admittedPhotos.isNotEmpty)
                  BirdCredit(
                    media:
                        admittedPhotos[index.clamp(
                          0,
                          admittedPhotos.length - 1,
                        )],
                  ),
                if (failed)
                  TextButton(onPressed: _retry, child: Text(_retryLabel)),
                if (!failed && result == null)
                  const DelayedStaticLoading(child: Text('Загрузка…')),
                if (result?.stale == true) Text(_stale),
                ListenableBuilder(
                  listenable: voice,
                  builder: (_, _) => voice.failed
                      ? const Text('Запись недоступна')
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String get _retryLabel => result == null
      ? 'Нет данных. Повторить'
      : 'Не удалось обновить. Повторить';

  void _retry() {
    if (_loadingSince != null) return;
    setState(() => failed = false);
    _load();
  }

  String get _stale =>
      'Сохранённые данные${result?.updatedAt == null ? "" : ". Обновлено ${_when(result?.updatedAt, observation: false)}"}';

  Widget _full(BirdSpecies item) {
    final picture = BuildingSheetMetrics.fullPicture(context);
    const overlap = BuildingSheetMetrics.overlap;
    final color = BuildingSheetMetrics.page(context);
    final data = result;
    final VoidCallback? seeMap = data != null && data.observations.isNotEmpty
        ? () => _showObservations(item, data)
        : null;
    return Material(
      color: color,
      child: Stack(
        children: [
          ListView(
            controller: fullScroll,
            physics: const ClampingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 32,
            ),
            children: [
              SizedBox(
                height: picture,
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: picture + overlap,
                  maxHeight: picture + overlap,
                  child: ColoredBox(
                    color: const Color(0xff1a272c),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: overlap),
                      child: _cover(item, true),
                    ),
                  ),
                ),
              ),
              GlassHouseMorphPanel(
                identity: null,
                radius: overlap,
                minTint: 1,
                solidColor: color,
                blur: false,
                shadow: false,
                padding: const EdgeInsets.fromLTRB(
                  20,
                  BuildingSheetMetrics.fullTitleTop,
                  20,
                  0,
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ..._title(true),
                      if (admittedPhotos.isNotEmpty)
                        Center(
                          child: BirdCredit(
                            media:
                                admittedPhotos[index.clamp(
                                  0,
                                  admittedPhotos.length - 1,
                                )],
                          ),
                        ),
                      if (admittedPhotos.length > 1)
                        Text(
                          'Фото ${index + 1} из ${admittedPhotos.length}',
                          textAlign: TextAlign.center,
                        ),
                      if (failed)
                        TextButton(onPressed: _retry, child: Text(_retryLabel)),
                      if (!failed && result == null)
                        const DelayedStaticLoading(child: Text('Загрузка…')),
                      if (result?.stale == true) Text(_stale),
                      for (final clip in item.recordings)
                        BirdPlayerRow(voice: voice, item: clip),
                      if (item.family.isNotEmpty)
                        _fact('Семейство', item.family),
                      _fact(
                        'Последняя встреча',
                        [
                          item.location,
                          _when(item.lastSeen),
                        ].where((s) => s.isNotEmpty).join(' · '),
                        seeMap: seeMap,
                      ),
                      if (seeMap != null) ...[
                        Divider(
                          key: const ValueKey('bird-observations-divider'),
                          height: .5,
                          thickness: .5,
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Наблюдения на карте',
                            style: TextStyle(
                              fontSize: 17,
                              color: birdLinkColor(context),
                            ),
                          ),
                          trailing: const Icon(
                            CupertinoIcons.chevron_right,
                            size: 18,
                          ),
                          onTap: seeMap,
                        ),
                      ],
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const EBirdCredit(),
                          TextButton(
                            onPressed: () {
                              voice.stop();
                              Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => const BirdSourcesPage(),
                                ),
                              );
                            },
                            child: const Text('Источники и лицензии'),
                          ),
                        ],
                      ),
                      if (nearest case final h?)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(h.name),
                          subtitle: Text(
                            widget.origin == null
                                ? 'Место наблюдения'
                                : 'Ближайшее место наблюдения',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => widget.onPlace(h),
                        ),
                      const SizedBox(height: 16),
                      TextButton(
                        onPressed: () => openBirdLink(context, link.toString()),
                        child: const Text('Вид на eBird'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: BuildingSheetMetrics.headerHeight(context),
            child: _actions(const AlwaysStoppedAnimation(1), true),
          ),
        ],
      ),
    );
  }

  void _showObservations(BirdSpecies item, BirdData data) {
    voice.stop();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (route) => Scaffold(
          appBar: AppBar(title: Text(item.name)),
          body: SafeArea(
            child: ListView(
              children: [
                _Observations(points: data.observations),
                const EBirdCredit(),
                for (final p in data.hotspots)
                  ListTile(
                    title: Text(p.name),
                    onTap: () {
                      Navigator.pop(route);
                      if (mounted) widget.onPlace(p);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _fact(String caption, String value, {VoidCallback? seeMap}) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant, width: .5),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    caption,
                    style: TextStyle(
                      fontSize: 13,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(value, style: const TextStyle(fontSize: 17)),
                ],
              ),
            ),
          ),
          if (seeMap != null)
            IconButton(
              tooltip: 'Показать встречи на карте',
              icon: Icon(
                Icons.location_on_outlined,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              onPressed: seeMap,
            ),
        ],
      ),
    );
  }

  List<Widget> _place(BirdPlace h, bool full) {
    final list = result?.species ?? const <BirdSpecies>[];
    final palette = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final text = MediaQuery.textScalerOf(context);
    final narrow =
        MediaQuery.sizeOf(context).width < 355 || text.scale(16) > 18;
    final accent = dark ? const Color(0xff8bc4ff) : const Color(0xff0062c9);
    final subdued = palette.onSurfaceVariant;
    const inset = EdgeInsets.symmetric(horizontal: 20);
    final route = FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 46),
        shape: const StadiumBorder(),
        visualDensity: VisualDensity.standard,
        backgroundColor: const Color(0xff0063cc),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        textStyle: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -.25,
        ),
      ),
      onPressed: () => openBuildingDirections(
        context,
        Uri.https('www.google.com', '/maps/dir/', {
          'api': '1',
          'destination': '${h.lat},${h.lng}',
        }),
      ),
      icon: const Icon(CupertinoIcons.location_fill, size: 19),
      label: const Text('Маршрут'),
    );
    final share = FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 46),
        shape: const StadiumBorder(),
        visualDensity: VisualDensity.standard,
        foregroundColor: accent,
        backgroundColor: dark
            ? palette.surfaceContainerHighest
            : const Color(0xffeff2f6),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        textStyle: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -.25,
        ),
      ),
      onPressed: () => shareBuilding(context, link),
      icon: const Icon(CupertinoIcons.share, size: 19),
      label: const Text('Поделиться'),
    );
    return [
      Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          full ? BuildingSheetMetrics.headerHeight(context) : 20,
          full ? 20 : 68,
          12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                h.name,
                style: const TextStyle(
                  fontSize: 23,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.6,
                ),
              ),
            ),
            Text(
              subtitle,
              style: TextStyle(color: subdued, fontSize: 15, height: 1.35),
            ),
          ],
        ),
      ),
      Padding(
        padding: inset,
        child: full
            ? route
            : narrow
            ? Wrap(spacing: 8, runSpacing: 6, children: [route, share])
            : Row(
                children: [
                  Expanded(child: route),
                  const SizedBox(width: 10),
                  Expanded(child: share),
                ],
              ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Последние встречи',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 16,
                height: 1.25,
              ),
            ),
            Text('За 14 дней', style: TextStyle(color: subdued, fontSize: 14)),
          ],
        ),
      ),
      if (list.isEmpty && result != null && !result!.stale)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('За этот период встреч нет'),
        ),
      for (final s in list.take(full ? list.length : 5)) ...[
        Padding(
          padding: inset,
          child: InkWell(
            onTap: () => widget.onSpecies(s),
            child: Container(
              constraints: const BoxConstraints(minHeight: 54),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(width: .5, color: palette.outlineVariant),
                ),
              ),
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  BirdThumbnail(s, photo: full, size: 42),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          s.name,
                          style: const TextStyle(
                            fontSize: 16,
                            height: 1.22,
                            fontWeight: FontWeight.w500,
                            letterSpacing: -.32,
                          ),
                        ),
                        if (s.scientific.isNotEmpty && s.scientific != s.name)
                          Text(
                            s.scientific,
                            style: TextStyle(
                              fontStyle: FontStyle.italic,
                              color: subdued,
                              fontSize: 14,
                              height: 1.24,
                            ),
                          ),
                        if (narrow)
                          Text(
                            _when(s.lastSeen),
                            style: TextStyle(color: subdued, fontSize: 13),
                          ),
                      ],
                    ),
                  ),
                  if (!narrow) ...[
                    const SizedBox(width: 5),
                    Text(
                      _shortDate(s.lastSeen),
                      style: TextStyle(fontSize: 13, color: subdued),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (full && s.photos.isNotEmpty) BirdCredit(media: s.photos.first),
      ],
      if (!full)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: accent,
              minimumSize: const Size(44, 44),
              padding: EdgeInsets.zero,
            ),
            onPressed: sheet.showFull,
            child: const Row(
              children: [
                Expanded(
                  child: Text(
                    'Все виды и наблюдения',
                    style: TextStyle(fontSize: 15),
                  ),
                ),
                Icon(CupertinoIcons.chevron_right, size: 17),
              ],
            ),
          ),
        )
      else
        TextButton(
          onPressed: () => openBirdLink(context, link.toString()),
          child: const Text('Открыть место на eBird'),
        ),
    ];
  }

  String _shortDate(DateTime? v) {
    if (v == null) return '—';
    final today = birdToday;
    if (DateUtils.isSameDay(today, v)) return 'Сегодня';
    if (DateUtils.isSameDay(today.subtract(const Duration(days: 1)), v))
      return 'Вчера';
    const months = [
      'янв.',
      'февр.',
      'мар.',
      'апр.',
      'мая',
      'июн.',
      'июл.',
      'авг.',
      'сент.',
      'окт.',
      'нояб.',
      'дек.',
    ];
    return '${v.day} ${months[v.month - 1]}';
  }
}

class _Observations extends StatefulWidget {
  const _Observations({required this.points});
  final List<BirdObservation> points;
  @override
  State<_Observations> createState() => _ObservationsState();
}

class _ObservationsState extends State<_Observations> {
  bool vector = false;
  @override
  Widget build(BuildContext context) {
    final coords = widget.points
        .map((p) => LatLng(p.lat, p.lng))
        .toSet()
        .toList();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final style =
        context.watch<AppearanceCubit?>()?.state.mapStyle ?? SteriaMapStyle.osm;
    return Column(
      children: [
        const ListTile(title: Text('Наблюдения на карте')),
        SizedBox(
          height: 210,
          child: FlutterMap(
            options: MapOptions(
              initialCenter: coords.first,
              initialZoom: 13,
              initialCameraFit: coords.length < 2
                  ? null
                  : CameraFit.coordinates(
                      coordinates: coords,
                      padding: const EdgeInsets.all(28),
                      maxZoom: 14,
                    ),
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.none,
              ),
            ),
            children: [
              MapBasemap(
                style: style,
                dark: dark,
                legacyDark: dark,
                onSnapshot: (snapshot) {
                  if (mounted && snapshot.ready != vector)
                    setState(() => vector = snapshot.ready);
                },
              ),
              MarkerLayer(
                markers: [
                  for (final pt in coords)
                    Marker(
                      point: pt,
                      child: const Icon(Icons.location_pin, color: birdGreen),
                    ),
                ],
              ),
              Align(
                alignment: Alignment.bottomLeft,
                child: MapCredits(
                  city: 'samui',
                  vector: vector,
                  dataset: false,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
