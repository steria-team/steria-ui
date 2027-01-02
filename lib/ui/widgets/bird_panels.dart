import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:steriaf/bloc/birds/birds.dart';
import 'package:steriaf/bloc/birds/bird_explorer.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

import 'bird_details.dart' show BirdDetails;
import 'bird_sources.dart';
import 'bird_flow.dart';
import 'bird_markers.dart';
import 'building_sheet_controls.dart';
import 'catalogue_loading.dart';
import 'map_home_filters.dart';
import 'map_home_search.dart';
import 'map_credits.dart';
import 'press_feedback.dart';
import 'steria_sheet.dart';

class BirdPanels extends StatelessWidget {
  const BirdPanels({
    super.key,
    required this.flow,
    this.fix,
    this.manual = false,
    this.creditExtra = 0,
  });
  final BirdFlow flow;
  final LatLng? fix;
  final bool manual;
  final double creditExtra;
  BirdExplorer get data => flow.data;
  BirdPanel get panel => flow.panel;
  bool get catalogue => panel == BirdPanel.catalogue;

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final bottom = MapHomeSearch.bottomInset(context);
    final bar = MapHomeSearch.barHeight(context);
    final bottomInset = flow.showBar ? bottom + bar + 10 : keyboard;
    final size = MediaQuery.sizeOf(context);
    final filters = panel == BirdPanel.filters;
    final large = MediaQuery.textScalerOf(context).scale(16) > 19;
    final room = math.max(0.0, size.height - safe.top - 8 - bottomInset);
    final desired = switch (panel) {
      BirdPanel.filters => large ? room : 484.0,
      BirdPanel.regions => large ? room : 520.0,
      BirdPanel.catalogue =>
        large
            ? room
            : data.region == null
            ? 680.0
            : 670.0,
      BirdPanel.search => large ? room : 668.0,
      _ => room,
    };
    final available = math.min(room, desired);
    flow.safeTop = safe.top;
    flow.available = available;
    flow.bottom = bottomInset;
    final area = panel == BirdPanel.nearby;
    final search = panel == BirdPanel.search;
    final layout = SteriaSheetLayout(
      available: available,
      compactHeight: 100,
      compactBottom: 0,
      includeCompact: false,
      mediumHeight: search
          ? 236
          : area
          ? BirdFlow.nearbyHeight(available)
          : 420,
      mediumInset: search ? 16 : mapSheetGutter,
      fullInset: filters ? 16 : mapSheetGutter,
      fullBottom: flow.showBar ? 0 : mapSheetGutter,
      includeMedium: !filters && !catalogue && panel != BirdPanel.regions,
      partialBottom: search ? 0 : mapSheetGutter,
      mediumLimit: search ? .52 : .66,
    );
    // Isolate the stable editor from reordered map marker and result
    // semantics. This is especially important for the browser's native input.
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Stack(
        children: [
          if (!flow.open) ...[
            Positioned(
              key: const ValueKey('bird-map-actions'),
              left: safe.left + 16,
              right: safe.right + 16,
              bottom: bottom + bar + 18,
              child: Align(
                alignment: Alignment.center,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Flexible(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: 32 + creditExtra),
                          child: Material(
                            color: birdGreen,
                            shape: const StadiumBorder(),
                            elevation: 3,
                            child: SteriaPressable(
                              key: const ValueKey('bird-nearby'),
                              label: 'Птицы рядом',
                              onTap: () =>
                                  flow.findPlaces(point: fix, manual: manual),
                              child: const ExcludeSemantics(
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 11,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      BirdBinoculars(),
                                      SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          'Птицы рядом',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      BirdLocateButton(flow: flow),
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (flow.showBar)
            Positioned(
              key: const ValueKey('bird-search-position'),
              left: safe.left + 16,
              right: safe.right + 16,
              bottom: bottom,
              child: Align(
                alignment: Alignment.center,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Semantics(
                    container: true,
                    explicitChildNodes: true,
                    child: _searchBar(context),
                  ),
                ),
              ),
            ),
          if (panel != BirdPanel.none && available > 90)
            Positioned.fill(
              key: const ValueKey('bird-sheet-position'),
              bottom: bottomInset,
              child: Semantics(
                container: true,
                explicitChildNodes: true,
                child: SteriaSheetHost(
                  key: const ValueKey('bird-panel'),
                  controller: flow.sheet,
                  maxHeight: available,
                  cityMockup: true,
                  cityBodyTop: search
                      ? citySheetBodyTop
                      : filters
                      ? 22
                      : 18,
                  panelColor: BuildingSheetMetrics.page(context),
                  layout: layout,
                  onDismissed: flow.reset,
                  onBack: flow.back,
                  autoFocus: !search,
                  contentIdentity: (panel, data.region),
                  builder: (context, scroll) => _body(context, scroll),
                ),
              ),
            ),
          if (flow.detail)
            BirdDetails(
              api: data.api,
              origin: fix ?? flow.selectionOrigin ?? flow.camera().center,
              region: flow.selectionRegion ?? data.province,
              species: flow.bird,
              place: flow.place,
              onClose: flow.reset,
              onSpecies: flow.openSpecies,
              onPlace: flow.openPlace,
              onHeight: flow.detailHeight,
            ),
        ],
      ),
    );
  }

  Widget _searchBar(BuildContext context, {bool inside = false}) {
    final theme = Theme.of(context);
    final colors = theme.extension<GlassColors>();
    final active = panel == BirdPanel.search;
    final accent = CupertinoColors.activeBlue.resolveFrom(context);
    final highlighted = panel == BirdPanel.filters || data.filtered;
    final compact = MediaQuery.textScalerOf(context).scale(16) > 20;
    final height = inside
        ? math.max(46.0, MediaQuery.textScalerOf(context).scale(22) + 16)
        : MapHomeSearch.barHeight(context);
    Widget field = CupertinoTextField(
      key: const ValueKey('bird-search-input'),
      controller: flow.input,
      focusNode: flow.focus,
      onTap: () {
        if (panel == BirdPanel.none || panel == BirdPanel.filters) {
          flow.show(BirdPanel.search);
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted && panel == BirdPanel.search)
            flow.requestSearchKeyboard();
        });
      },
      onChanged: flow.setQuery,
      onSubmitted: (_) {
        if (active) flow.sheet.showFull();
      },
      autocorrect: false,
      textInputAction: TextInputAction.search,
      cursorOpacityAnimates: false,
      keyboardAppearance: theme.brightness,
      placeholder: 'Название птицы',
      placeholderStyle: TextStyle(
        color: theme.colorScheme.onSurfaceVariant,
        fontSize: 17,
      ),
      prefix: Padding(
        padding: const EdgeInsets.only(left: 14, right: 3),
        child: Icon(
          CupertinoIcons.search,
          size: 21,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      style: TextStyle(color: theme.colorScheme.onSurface, fontSize: 17),
      decoration: null,
      padding: EdgeInsets.fromLTRB(7, 7, flow.input.text.isEmpty ? 7 : 51, 7),
    );
    // Keep the native web editor's semantic role stable while typing. A
    // conditional CupertinoTextField suffix adds an actionable descendant to
    // its merging Semantics node, which can replace the focused HTML input.
    // Keep the sibling's semantic identity when it becomes empty, too. The
    // hidden disabled slot reserves no space in the empty placeholder; padding
    // keeps text out of the visible 44px target when there is a query.
    field = TextFieldTapRegion(
      child: Stack(
        children: [
          Positioned.fill(
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              child: field,
            ),
          ),
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: 44,
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: flow.input,
              builder: (context, value, _) {
                final enabled = value.text.isNotEmpty;
                return Semantics(
                  container: true,
                  button: true,
                  enabled: enabled,
                  label: 'Очистить поиск',
                  onTap: enabled ? flow.clearSearch : null,
                  child: ExcludeSemantics(
                    child: IgnorePointer(
                      ignoring: !enabled,
                      child: Opacity(
                        opacity: enabled ? 1 : 0,
                        child: SteriaPressable(
                          key: enabled ? const ValueKey('bird-clear') : null,
                          onTap: enabled ? flow.clearSearch : null,
                          child: const Center(
                            child: Icon(
                              CupertinoIcons.xmark_circle_fill,
                              color: Color(0xff808b9a),
                              size: 21,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
    final separate = inside && !active;
    if (separate) {
      field = Material(
        color: theme.colorScheme.surfaceContainer,
        shape: const StadiumBorder(),
        child: field,
      );
    }
    final bar = SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: field),
          if (active)
            compact
                ? IconButton(
                    tooltip: 'Отмена',
                    onPressed: flow.close,
                    icon: const Icon(CupertinoIcons.chevron_down),
                  )
                : TextButton(
                    onPressed: flow.close,
                    style: TextButton.styleFrom(
                      foregroundColor: accent,
                      minimumSize: const Size(44, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      textStyle: const TextStyle(
                        fontSize: 17,
                        letterSpacing: 0,
                      ),
                    ),
                    child: const Text('Отмена'),
                  )
          else ...[
            if (separate)
              const SizedBox(width: 8)
            else
              Center(
                child: SizedBox(
                  height: 22,
                  child: VerticalDivider(
                    width: 1,
                    thickness: .5,
                    color: theme.colorScheme.outlineVariant,
                  ),
                ),
              ),
            IconButton(
              key: const ValueKey('bird-filters'),
              tooltip: 'Фильтры',
              style: IconButton.styleFrom(
                fixedSize: Size.square(separate ? height : 46),
                shape: const CircleBorder(),
                backgroundColor: separate
                    ? theme.colorScheme.surfaceContainer
                    : null,
              ),
              onPressed: () {
                if (panel == BirdPanel.filters) {
                  flow.close();
                } else {
                  flow.show(BirdPanel.filters);
                }
              },
              icon: Stack(
                clipBehavior: Clip.none,
                children: [
                  CustomPaint(
                    size: const Size.square(23),
                    painter: _BirdSliders(
                      highlighted || separate
                          ? accent
                          : theme.colorScheme.onSurface,
                    ),
                  ),
                  if (highlighted)
                    Positioned(
                      right: -5,
                      top: -4,
                      child: Container(
                        key: const ValueKey('bird-filter-dot'),
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (!separate) const SizedBox(width: 5),
        ],
      ),
    );
    if (separate) return bar;
    if (inside)
      return Material(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(30),
        child: bar,
      );
    return colors == null
        ? Material(
            elevation: 4,
            color: theme.colorScheme.surface,
            shape: const StadiumBorder(),
            child: bar,
          )
        : GlassSurface(radius: height / 2, minTint: .91, child: bar);
  }

  Widget _body(BuildContext context, ScrollController scroll) {
    final now = birdToday;
    final search = panel == BirdPanel.search;
    final fromRegion = panel == BirdPanel.regions;
    final filters = panel == BirdPanel.filters;
    final area = panel == BirdPanel.nearby;
    final title = switch (panel) {
      BirdPanel.regions => 'Регион',
      BirdPanel.catalogue => 'Птицы Таиланда',
      BirdPanel.nearby => 'Места наблюдения',
      BirdPanel.cluster => 'В этой точке',
      _ => '',
    };
    final pieces = <Widget>[];
    final accent = birdLinkColor(context);
    final hasHeader = title.isNotEmpty || filters;
    if (hasHeader) {
      pieces.add(
        Padding(
          padding: EdgeInsets.only(
            left: filters ? 10 : 6,
            right: filters ? 10 : 6,
            bottom: filters
                ? 4
                : catalogue && data.region != null
                ? 2
                : 8,
          ),
          child: Row(
            children: [
              if (fromRegion || catalogue)
                SteriaPressable(
                  key: const ValueKey('bird-back'),
                  label: 'Назад',
                  onTap: flow.back,
                  child: Center(
                    child: Icon(
                      CupertinoIcons.chevron_left,
                      size: 21,
                      color: accent,
                    ),
                  ),
                )
              else
                const SizedBox(width: 44),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    filters ? 'Фильтры' : title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 17,
                      height: 22 / 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              SteriaPressable(
                key: ValueKey(filters ? 'map-home-filter-close' : 'bird-close'),
                label: filters ? 'Закрыть фильтры' : 'Закрыть',
                onTap: flow.close,
                child: Center(
                  child: CircleAvatar(
                    radius: 17,
                    backgroundColor: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
                    child: Icon(
                      CupertinoIcons.xmark,
                      size: 21,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (filters) {
      pieces.addAll([
        ListTileTheme(
          data: ListTileTheme.of(context).copyWith(
            minTileHeight: 48,
            titleTextStyle: TextStyle(
              fontSize: 17,
              height: 22 / 17,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          child: MapHomeFilters(birds: data),
        ),
        _areaLink(context),
      ]);
    }
    if (fromRegion) {
      pieces.add(
        CupertinoSearchTextField(
          key: const ValueKey('bird-region-search'),
          borderRadius: BorderRadius.circular(24),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
          prefixInsets: const EdgeInsetsDirectional.only(start: 14),
          placeholder: 'Найти провинцию',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontSize: 16,
          ),
          onChanged: (value) =>
              data.change(() => flow.searchRegion = value.trim().toLowerCase()),
        ),
      );
      final rows =
          data.regions
              .where(
                (r) =>
                    r.code != 'TH' &&
                    r.name.toLowerCase().contains(flow.searchRegion),
              )
              .toList()
            ..sort((a, b) => a.name.compareTo(b.name));
      if (flow.searchRegion.isEmpty) {
        pieces.add(_regionRow('TH', 'Весь Таиланд'));
      }
      if (data.choosingRegions) pieces.add(_waiting());
      if (data.regionsFailed) pieces.add(_failure(data.loadRegions));
      final current = rows.where((r) => r.code == data.province).firstOrNull;
      if (current != null)
        pieces.addAll([
          _heading('Текущая провинция'),
          _regionRow(current.code, current.name, city: data.cityName),
        ]);
      if (rows.any((r) => r != current))
        pieces.add(_heading('Другие провинции'));
      for (final region in rows.where((r) => r != current))
        pieces.add(_regionRow(region.code, region.name));
      if (rows.isEmpty && !data.choosingRegions && !data.regionsFailed)
        pieces.add(_notice('Провинции не найдены'));
    }
    if (area) {
      pieces.add(_radius(context));
      pieces.add(
        _heading(data.manual ? 'Рядом с точкой' : 'Рядом со мной', 'По прямой'),
      );
      if (data.nearbyPending) pieces.add(_waiting());
      if (data.locationFailed)
        pieces.addAll([
          _notice(
            'Не удалось определить ваше положение в этом городе. Выберите центр карты или повторите попытку.',
          ),
          TextButton(
            onPressed: () => flow.findPlaces(),
            child: const Text('Определить ещё раз'),
          ),
        ]);
      if (data.nearbyFailed)
        pieces.add(_failure(() => data.refreshNearby(retry: true)));
      if (!data.locationFailed &&
          !data.nearbyPending &&
          !data.nearbyFailed &&
          data.nearby.isEmpty)
        pieces.add(
          _notice(
            'В этом радиусе нет мест наблюдения. Увеличьте радиус или выберите другую точку.',
          ),
        );
      for (final p in data.nearby) pieces.add(_place(context, p));
      pieces.add(_areaLink(context));
      if (!data.locationFailed)
        pieces.addAll([
          _sources(context),
          SizedBox(height: MediaQuery.paddingOf(context).bottom + 6),
        ]);
      pieces.add(
        TextButton(
          key: const ValueKey('bird-use-center'),
          onPressed: () =>
              flow.findPlaces(point: flow.camera().center, manual: true),
          child: const Text('Искать от центра карты'),
        ),
      );
    }
    if (panel == BirdPanel.cluster) {
      for (final pin in flow.choices) {
        if (pin.place != null)
          pieces.add(_place(context, pin.place!, distance: false));
        else if (pin.bird != null)
          pieces.add(_species(context, pin.bird!, now, data.province));
      }
    }
    if (catalogue || search) {
      if (catalogue) pieces.add(_scope(context, data.regionName));
      if (catalogue || flow.expanded)
        pieces.add(_searchBar(context, inside: true));
      if (search && flow.expanded && !flow.national) {
        final region = data.regions
            .where((r) => r.code == data.province)
            .firstOrNull;
        pieces.add(_scope(context, region?.name ?? 'Текущая провинция'));
      }
      final bounds = flow.camera().visibleBounds;
      final onMap = data.onMap(bounds, now);
      final localSearch = search && (!flow.expanded || flow.national);
      final lookup = data.region ?? data.province;
      final birds = localSearch || (catalogue && data.region == null)
          ? onMap
          : data.matching(lookup);
      final shownCodes = {
        if (flow.national)
          for (final s in onMap) s.code,
      };
      final remote = flow.national
          ? data
                .matching('TH')
                .where((s) => !shownCodes.contains(s.code))
                .toList()
          : const <BirdSpecies>[];
      final pending = data.loading(
        catalogue: catalogue,
        national: flow.national,
      );
      final failed = data.failed(catalogue: catalogue, national: flow.national);
      if (pending) pieces.add(_waiting());
      if (failed)
        pieces.add(
          _failure(
            () => data.retryVisible(
              catalogue: catalogue,
              national: flow.national,
            ),
          ),
        );
      if (localSearch) {
        final heading = _heading('На карте', speciesCount(birds.length));
        pieces.add(
          !flow.expanded && birds.length >= 2
              ? SteriaPressable(
                  key: const ValueKey('bird-expand'),
                  label:
                      'На карте, ${speciesCount(birds.length)}. Развернуть поиск',
                  onTap: flow.sheet.showFull,
                  child: ExcludeSemantics(child: heading),
                )
              : heading,
        );
        for (final s in birds)
          pieces.add(_species(context, s, now, data.province));
        if (flow.national && remote.isNotEmpty) {
          pieces.add(
            _heading('В Таиланде', 'ещё ${speciesCount(remote.length)}'),
          );
          for (final s in remote) pieces.add(_species(context, s, now, 'TH'));
        }
        if (!flow.expanded && birds.length < 2)
          pieces.add(
            TextButton(
              key: const ValueKey('bird-expand'),
              onPressed: flow.sheet.showFull,
              child: Text(
                data.query.isEmpty
                    ? 'Все виды провинции'
                    : 'Искать во всём Таиланде',
              ),
            ),
          );
      } else {
        final recent = birds
            .where((s) => birdAge(s.lastSeen, now) <= 30)
            .toList();
        final older = birds
            .where((s) => birdAge(s.lastSeen, now) > 30)
            .toList();
        if (recent.isNotEmpty)
          pieces.add(
            _heading(
              catalogue && data.region == null
                  ? 'Виды на карте'
                  : lookup == 'TH'
                  ? 'Виды Таиланда'
                  : 'Виды провинции',
              'Последняя встреча',
            ),
          );
        for (final s in recent) pieces.add(_species(context, s, now, lookup));
        if (older.isNotEmpty)
          pieces.add(_heading('Давно не видели', speciesCount(older.length)));
        for (final s in older) pieces.add(_species(context, s, now, lookup));
      }
      if (!pending && !failed && birds.isEmpty && remote.isEmpty)
        pieces.add(
          _notice(
            data.query.isEmpty
                ? 'В этой области нет наблюдений.'
                : 'Совпадений не найдено',
          ),
        );
    }
    final stale = data.stale(
      nearby: area,
      catalogue: catalogue,
      national: flow.national,
    );
    if (stale != null && !fromRegion) {
      final retryShown = area
          ? data.nearbyFailed
          : (catalogue || search) &&
                data.failed(catalogue: catalogue, national: flow.national);
      pieces.insert(
        hasHeader ? 1 : 0,
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _notice(
              stale.updatedAt == null
                  ? 'Сохранённые данные'
                  : 'Обновлено: ${birdSeen(stale.updatedAt, now, stamp: true)}',
            ),
            if (!retryShown)
              TextButton(
                onPressed: () => area
                    ? data.refreshNearby(retry: true)
                    : data.retryVisible(
                        catalogue: catalogue,
                        national: flow.national,
                      ),
                child: const Text('Повторить'),
              ),
          ],
        ),
      );
    }
    final fixedSources =
        catalogue &&
        flow.available >= 400 &&
        MediaQuery.viewInsetsOf(context).bottom == 0 &&
        MediaQuery.textScalerOf(context).scale(16) <= 20;
    if (!fixedSources &&
        !fromRegion &&
        !filters &&
        (!area || data.locationFailed) &&
        !(search && !flow.expanded))
      pieces.add(_sources(context));
    final list = ListView.builder(
      key: ValueKey('bird-list-${panel.name}'),
      controller: scroll,
      padding: EdgeInsets.only(
        bottom: fixedSources ? 4 : MediaQuery.paddingOf(context).bottom + 12,
      ),
      itemCount: pieces.length,
      itemBuilder: (_, i) => hasHeader && i == 0
          ? pieces[i]
          : Padding(
              padding: EdgeInsets.symmetric(
                horizontal: search || filters ? 18 : 14,
              ),
              child: pieces[i],
            ),
    );
    if (!fixedSources) return list;
    // Keep attribution accessible when a long list scrolls. During a drag
    // the panel can be shorter than the footer, so constrain it as well.
    return LayoutBuilder(
      builder: (context, bounds) => Column(
        children: [
          Expanded(child: list),
          if (bounds.maxHeight >= 220)
            Padding(
              padding: EdgeInsets.fromLTRB(
                14,
                0,
                14,
                math.max(
                  8.0,
                  MediaQuery.paddingOf(context).bottom - mapSheetGutter,
                ),
              ),
              child: _sources(context),
            ),
        ],
      ),
    );
  }

  Widget _notice(String message) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Semantics(liveRegion: true, child: Text(message)),
  );
  Widget _failure(VoidCallback retry) => Column(
    children: [
      _notice('Не удалось обновить данные. Проверьте соединение.'),
      TextButton(onPressed: retry, child: const Text('Повторить')),
    ],
  );
  Widget _waiting() => DelayedStaticLoading(child: _notice('Загружаю данные…'));
  Widget _areaLink(BuildContext context) => ListTile(
    key: const ValueKey('bird-area'),
    contentPadding: EdgeInsets.zero,
    minTileHeight: 52,
    leading: panel == BirdPanel.nearby
        ? null
        : Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              CupertinoIcons.placemark,
              size: 21,
              color: birdLinkColor(context),
            ),
          ),
    horizontalTitleGap: 12,
    title: Text(
      'Птицы в этой области',
      style: TextStyle(
        fontSize: 16,
        color: panel == BirdPanel.nearby ? birdLinkColor(context) : null,
      ),
    ),
    trailing: Icon(
      CupertinoIcons.chevron_right,
      size: 15,
      color: birdLinkColor(context),
    ),
    onTap: () => flow.show(BirdPanel.catalogue),
  );
  Widget _heading(String title, [String info = '']) => Builder(
    builder: (context) => Padding(
      padding: panel == BirdPanel.search
          ? const EdgeInsets.only(top: 6, bottom: 6)
          : const EdgeInsets.only(top: 14, bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: TextStyle(
                  fontSize: panel == BirdPanel.search ? 17 : 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (info.isNotEmpty)
            Flexible(
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  info,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
  Widget _regionRow(String code, String name, {String? city}) {
    final selected = (data.region ?? data.province) == code;
    return Builder(
      builder: (context) => ListTile(
        key: ValueKey('bird-region-$code'),
        contentPadding: EdgeInsets.zero,
        selected: selected,
        selectedColor: Theme.of(context).colorScheme.onSurface,
        minTileHeight: 50,
        title: Text(
          name,
          style: TextStyle(
            fontSize: 17,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        subtitle: city == null
            ? null
            : Text(
                city,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
        trailing: selected
            ? Icon(
                CupertinoIcons.check_mark,
                size: 20,
                color: birdLinkColor(context),
              )
            : null,
        onTap: () => flow.chooseRegion(code),
      ),
    );
  }

  Widget _scope(BuildContext context, String title) {
    final accent = birdLinkColor(context);
    final area = catalogue && data.region == null;
    final orderLabel = area && data.order == BirdOrder.recent
        ? 'По дате'
        : data.order.label;
    final selector = SteriaPressable(
      key: const ValueKey('bird-region'),
      onTap: () => flow.show(BirdPanel.regions),
      child: Container(
        constraints: BoxConstraints(minHeight: 44, minWidth: area ? 170 : 0),
        padding: area
            ? const EdgeInsets.symmetric(horizontal: 10)
            : EdgeInsets.zero,
        decoration: area
            ? BoxDecoration(
                color: accent.withValues(alpha: .065),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: accent, width: 1.5),
              )
            : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -.3,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(width: 5),
            Icon(CupertinoIcons.chevron_down, size: 14, color: accent),
          ],
        ),
      ),
    );
    final sort = PopupMenuButton<BirdOrder>(
      key: const ValueKey('bird-order'),
      tooltip: 'Сортировка',
      initialValue: data.order,
      itemBuilder: (_) => [
        for (final opt in BirdOrder.values)
          PopupMenuItem(value: opt, child: Text(opt.label)),
      ],
      onSelected: (order) => data.change(() => data.order = order),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.arrow_up_arrow_down, color: accent, size: 17),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                orderLabel,
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: accent,
                  fontSize: 15,
                  letterSpacing: -.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: catalogue && !area ? 4 : 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        children: [selector, sort],
      ),
    );
  }

  Widget _radius(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final count =
            box.maxWidth < MediaQuery.textScalerOf(context).scale(14) * 17
            ? 2
            : 4;
        return Material(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(24),
          child: Wrap(
            children: [
              for (final km in [1, 5, 10, 50])
                SizedBox(
                  width: box.maxWidth / count,
                  child: SteriaPressable(
                    key: ValueKey('bird-radius-$km'),
                    semanticSelected: data.radius == km,
                    onTap: () {
                      flow.radius(km);
                    },
                    child: Container(
                      margin: const EdgeInsets.all(3),
                      constraints: const BoxConstraints(minHeight: 38),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(23),
                        color: data.radius == km ? scheme.surface : null,
                      ),
                      child: Text(
                        '$km км',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _place(BuildContext context, BirdPlace p, {bool distance = true}) {
    final text = p.distanceKm < 1
        ? '${(p.distanceKm * 1000).round()} м'
        : '${p.distanceKm.toStringAsFixed(1).replaceAll('.', ',')} км';
    return SteriaPressable(
      key: ValueKey('bird-place-${p.id}'),
      onTap: () => flow.openPlace(p),
      highlight: true,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              width: .5,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
        ),
        constraints: const BoxConstraints(minHeight: 61),
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xffe6f4f0),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const BirdBinoculars(color: birdGreen),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    style: const TextStyle(
                      fontSize: 17,
                      letterSpacing: -.3,
                      height: 1.28,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    '${speciesCount(p.speciesCount)} за всё время',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (distance)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 88),
                child: Text(
                  text,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            const SizedBox(width: 7),
            const Icon(CupertinoIcons.chevron_right, size: 14),
          ],
        ),
      ),
    );
  }

  Widget _species(
    BuildContext context,
    BirdSpecies s,
    DateTime now,
    String region,
  ) => _SpeciesRow(
    key: ValueKey('bird-species-${s.code}'),
    bird: s,
    photos: catalogue,
    date: birdSeen(s.lastSeen, now),
    onTap: () => flow.openSpecies(s, region: region),
  );
  Widget _sources(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      const EBirdCredit(),
      TextButton(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const BirdSourcesPage()),
        ),
        child: const Text('Источники и лицензии'),
      ),
    ],
  );
}

class _BirdSliders extends CustomPainter {
  const _BirdSliders(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final knob in const [Offset(8, 6.5), Offset(15, 16.5)]) {
      canvas.drawLine(Offset(3, knob.dy), knob.translate(-2.5, 0), line);
      canvas.drawCircle(knob, 2.5, line);
      canvas.drawLine(knob.translate(2.5, 0), Offset(20, knob.dy), line);
    }
  }

  @override
  bool shouldRepaint(_BirdSliders oldDelegate) => oldDelegate.color != color;
}

class _SpeciesRow extends StatelessWidget {
  const _SpeciesRow({
    super.key,
    required this.bird,
    required this.photos,
    required this.date,
    required this.onTap,
  });
  final BirdSpecies bird;
  final bool photos;
  final String date;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final credit = photos ? bird.photos.firstOrNull : null;
    final compact =
        MediaQuery.sizeOf(context).width <= 350 ||
        MediaQuery.textScalerOf(context).scale(16) > 20;
    final when = Text(
      photos && date.startsWith('Сегодня') ? 'Сегодня' : date,
      style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
    );
    final title = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          bird.name,
          style: TextStyle(
            fontSize: photos ? 16 : 17,
            height: photos ? 1.18 : 1.3,
            letterSpacing: -.28,
            fontWeight: FontWeight.w500,
          ),
        ),
        if (!bird.translated)
          const Text('Нет русского названия', style: TextStyle(fontSize: 12)),
        if (bird.scientific.isNotEmpty && bird.scientific != bird.name)
          Text(
            bird.scientific,
            style: TextStyle(
              fontStyle: FontStyle.italic,
              color: scheme.onSurfaceVariant,
              fontSize: photos ? 14 : 15,
              height: photos ? 1.2 : 1.3,
            ),
          ),
        if (compact && photos) when,
      ],
    );
    final divider = Border(
      bottom: BorderSide(width: .5, color: scheme.outlineVariant),
    );
    final nameAction = SteriaPressable(
      onTap: onTap,
      highlight: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: photos ? 44 : 66),
        child: Row(
          children: [
            Expanded(child: title),
            if (!photos)
              Icon(
                CupertinoIcons.chevron_right,
                size: 15,
                color: scheme.primary,
              ),
          ],
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(border: photos ? null : divider),
      child: Row(
        children: [
          SteriaPressable(
            onTap: onTap,
            label: bird.name,
            child: SizedBox(
              width: photos ? 76 : 46,
              child: Center(
                child: BirdThumbnail(
                  bird,
                  photo: photos,
                  size: photos ? 76 : 44,
                ),
              ),
            ),
          ),
          SizedBox(width: photos ? 12 : 10),
          Expanded(
            child: Container(
              constraints: BoxConstraints(minHeight: photos ? 76 : 0),
              decoration: BoxDecoration(border: photos ? divider : null),
              padding: EdgeInsets.symmetric(vertical: photos ? 0 : 5),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        nameAction,
                        if (credit != null) _RowCredit(credit),
                      ],
                    ),
                  ),
                  if (photos && !compact)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 74),
                        child: when,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Each credit is a distinct link. Only the space the text actually needs
/// separates the links, including when they move to another line.
class _RowCredit extends StatelessWidget {
  const _RowCredit(this.media);
  final BirdMedia media;
  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: 11,
      height: 1.25,
      letterSpacing: 0,
    );
    Widget link(String title, String uri, {bool last = false}) =>
        SteriaPressable(
          onTap: () => openBirdLink(context, uri),
          link: true,
          label: title,
          child: ExcludeSemantics(
            child: Align(
              widthFactor: 1,
              heightFactor: 1,
              alignment: Alignment.topLeft,
              child: Text(last ? title : '$title · ', style: style),
            ),
          ),
        );
    return Wrap(
      children: [
        link(media.author, media.sourceUrl),
        link(media.license, media.licenseUrl),
        link(media.source, media.sourceUrl, last: true),
      ],
    );
  }
}

class BirdMapStatus extends StatelessWidget {
  const BirdMapStatus(this.data, {super.key});
  final BirdExplorer data;
  @override
  Widget build(BuildContext context) {
    final stale = data.stale();
    final failed = data.failed();
    final loading = data.loading();
    final stamp = stale?.updatedAt;
    final text = failed
        ? stamp == null
              ? 'Не удалось обновить данные о птицах.'
              : 'Не удалось обновить данные о птицах. Обновлено: ${birdSeen(stamp, birdToday, stamp: true)}'
        : loading
        ? 'Загружаю данные о птицах…'
        : stale != null
        ? stale.updatedAt == null
              ? 'Сохранённые данные'
              : 'Обновлено: ${birdSeen(stale.updatedAt, birdToday, stamp: true)}'
        : data.local.isEmpty || data.observations.isEmpty && data.places.isEmpty
        ? 'В этой области нет наблюдений.'
        : null;
    if (text == null) return const SizedBox.shrink();
    final note = Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    text,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
              if (failed || stale != null)
                TextButton(
                  onPressed: () => data.retryVisible(),
                  child: const Text('Повторить'),
                ),
            ],
          ),
        ),
      ),
    );
    return loading && !failed ? DelayedStaticLoading(child: note) : note;
  }
}

class BirdMapCredits extends StatelessWidget {
  const BirdMapCredits({super.key, required this.city, required this.vector});
  final String city;
  final bool vector;

  // Both source targets are at least 44 pt high. If the actual scaled text
  // cannot fit side by side, stack the same two pills instead of losing the
  // provider's name or truncating a required attribution.
  static ({bool stacked, double extra}) layoutFor(
    BuildContext context,
    double maxWidth,
  ) {
    final style = DefaultTextStyle.of(context).style.copyWith(fontSize: 11);
    Size measure(TextSpan text, double maxWidth) {
      final painter = TextPainter(
        text: text,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: math.max(1.0, maxWidth));
      final measured = painter.size;
      painter.dispose();
      return measured;
    }

    final osm = TextSpan(
      text: '© OpenStreetMap',
      style: style.copyWith(height: 1.3),
    );
    final ebird = TextSpan(
      text: 'Данные: ',
      style: style.copyWith(fontWeight: FontWeight.w400),
      children: const [
        TextSpan(
          text: 'eBird.org',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ],
    );
    final stack =
        measure(osm, double.infinity).width +
            40 +
            measure(ebird, double.infinity).width +
            12 +
            3 >
        maxWidth;
    if (!stack) return (stacked: false, extra: 0);
    final osmHeight = math.max(
      MapCredits.height,
      measure(osm, maxWidth - 40).height + 12,
    );
    final ebirdHeight = math.max(
      MapCredits.height,
      measure(ebird, maxWidth - 12).height + 8,
    );
    // This uses the actual scaled text height even if a third line is needed.
    return (
      stacked: true,
      extra: osmHeight + ebirdHeight + 3 - MapCredits.height + 6,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final osm = MapCredits(
      city: city,
      vector: vector,
      dataset: false,
      wrapText: true,
    );
    final birds = SteriaPressable(
      key: const ValueKey('bird-ebird-credit'),
      label: 'Данные: eBird.org',
      link: true,
      onTap: () => openBirdLink(context, 'https://ebird.org/'),
      child: ExcludeSemantics(
        child: Align(
          widthFactor: 1,
          heightFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface.withValues(alpha: .94),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: EBirdCreditText(fontSize: 11),
            ),
          ),
        ),
      ),
    );
    return LayoutBuilder(
      key: const ValueKey('bird-map-credit-box'),
      builder: (context, constraints) =>
          layoutFor(context, constraints.maxWidth).stacked
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [osm, const SizedBox(height: 3), birds],
            )
          : Wrap(
              spacing: 3,
              runSpacing: 3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [osm, birds],
            ),
    );
  }
}

class BirdLocateButton extends StatelessWidget {
  const BirdLocateButton({super.key, required this.flow});
  final BirdFlow flow;
  @override
  Widget build(BuildContext context) => Material(
    shape: const CircleBorder(),
    elevation: 3,
    color: Theme.of(context).colorScheme.surface,
    child: IconButton(
      key: const ValueKey('geo-locate'),
      tooltip: 'Моё местоположение',
      onPressed: flow.aroundMe,
      icon: Icon(
        CupertinoIcons.location_fill,
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}
