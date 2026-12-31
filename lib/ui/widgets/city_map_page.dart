import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:steriaf/ui/widgets/house_map.dart' show darkMapFilter;
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/widgets/city_controls.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/city/city_identity.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';

import 'osm_tiles.dart';

class CityMapPage extends StatefulWidget {
  const CityMapPage({
    super.key,
    required this.city,
    required this.onOpen,
    this.embedded = false,
  });
  final City city;
  final ValueChanged<HouseData> onOpen;
  final bool embedded;

  @override
  State<CityMapPage> createState() => _CityMapPageState();
}

enum _MapLoadStatus { ready, loading, failed }

enum _MapInfoFilter {
  all, withInfo, outlines;

  bool includes(CityFeature feature) => switch (this) {
    all => true,
    withInfo => feature.hasMeaningfulInfo == true,
    outlines => feature.hasMeaningfulInfo == false,
  };

  String label(String city) => switch (this) {
    all => 'Все здания',
    withInfo => 'Со сведениями',
    outlines => ['msk', 'samui', 'bangkok'].contains(city)
        ? 'Только OSM' : 'Только контуры',
  };
}

String _infoLabel(CityFeature feature) => switch (feature.hasMeaningfulInfo) {
  true => 'Есть сведения',
  false => 'Контур без сведений',
  null => 'Наличие сведений неизвестно',
};

({Color color, double fill, double stroke, IconData icon}) _mapStyle(
  bool? info, bool dark,
) => switch (info) {
  true => (color: dark ? const Color(0xff5ee5c4) : const Color(0xff00796b),
      fill: .55, stroke: 2.6, icon: Icons.location_on),
  false => (color: dark ? const Color(0xffb4bfcc) : const Color(0xff536373),
      fill: .18, stroke: 1.4, icon: Icons.location_on_outlined),
  null => (color: dark ? const Color(0xffd8b883) : const Color(0xff806342),
      fill: .10, stroke: 1.2, icon: Icons.help_outline),
};

class _CityMapPageState extends State<CityMapPage> {
  final _controller = MapController();
  final _repository = CityFeatureRepository();
  final LayerHitNotifier<String> _hits = ValueNotifier(null);
  final _cache = <String, FeaturePage>{};
  late final CityCubit _cities;
  Timer? _debounce;
  Timer? _factDebounce;
  StreamSubscription<({String city, String id, String revision})>? _factChanges;
  final _pendingFactIds = <String>{};
  int? _activeGeneration;
  bool _mapReady = false;
  int _generation = 0;
  String? _wanted;
  FeaturePage? _page;
  final _status = ValueNotifier(_MapLoadStatus.ready);
  bool _showing = false;
  ({FeaturePage page, String city, String? viewport, double offset})?
  _loadedListScroll;
  _MapInfoFilter _filter = _MapInfoFilter.all;
  List<CityFeature> get _allFeatures => _page?.features ?? const [];
  List<CityFeature> get _features => _filter == _MapInfoFilter.all
      ? _allFeatures : _allFeatures.where(_filter.includes).toList(growable: false);

  void _changeFilter(_MapInfoFilter value) {
    if (_filter == value) return;
    _cities.rememberMapFilter(widget.city.id, value.name);
    setState(() {
      _filter = value;
      _loadedListScroll = null;
    });
  }

  @override
  void initState() {
    super.initState();
    _cities = context.read<CityCubit>();
    _filter = _MapInfoFilter.values.asNameMap()[_cities.mapFilter(widget.city.id)] ?? _MapInfoFilter.all;
    _factChanges = _cities.committedBuildingFacts.listen(_onCommittedFacts);
  }

  // Only a real committed revision on an exact building invalidates a cached
  // viewport that included it. Ordinary navigation and filter changes do not.
  void _onCommittedFacts(({String city, String id, String revision}) event) {
    if (!mounted || event.city != widget.city.id) return;
    _cache.removeWhere((key, page) => key.startsWith('${event.city}|') &&
        page.features.any((it) => it.id == event.id));
    if (_activeGeneration != null || _allFeatures.any((it) => it.id == event.id)) {
      _pendingFactIds.add(event.id);
      _scheduleFactRefresh();
    }
  }

  void _scheduleFactRefresh() {
    _factDebounce?.cancel();
    if (!_mapReady || _pendingFactIds.isEmpty) return;
    _factDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || _activeGeneration != null || _debounce?.isActive == true) return;
      // The user may have moved away while waiting; never refresh a viewport
      // that no longer includes an affected building.
      _pendingFactIds.removeWhere((id) => !_allFeatures.any((it) => it.id == id));
      if (_pendingFactIds.isNotEmpty) {
        _cache.remove(_wanted);
        _load(retry: true);
      }
    });
  }

  @override
  void didUpdateWidget(covariant CityMapPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.city.id != widget.city.id) {
      _filter = _MapInfoFilter.all;
      _loadedListScroll = null;
      _generation++;
      _activeGeneration = null;
      _factDebounce?.cancel();
      _pendingFactIds.clear();
      _wanted = null;
      _page = null;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _factDebounce?.cancel();
    _factChanges?.cancel();
    _status.dispose();
    _hits.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _showPage(FeaturePage? page, _MapLoadStatus status) {
    // An accepted replacement or a different viewport is a different list,
    // even if a cached page happens to contain the same buildings.
    if (!identical(_page, page) || _loadedListScroll?.viewport != _wanted) {
      _loadedListScroll = null;
    }
    if (!identical(_page, page)) setState(() => _page = page);
    _status.value = status;
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  Future<void> _load({bool retry = false}) async {
    if (!mounted) return;
    final camera = _controller.camera;
    final visible = camera.visibleBounds;
    final city = widget.city;
    _cities.rememberMapPosition(city.id, camera.center.latitude, camera.center.longitude, camera.zoom);
    final bounds = [
      math.max(visible.west, city.bounds[0]),
      math.max(visible.south, city.bounds[1]),
      math.min(visible.east, city.bounds[2]),
      math.min(visible.north, city.bounds[3]),
    ];
    final zoom = camera.zoom.floor();
    if (bounds[0] >= bounds[2] || bounds[1] >= bounds[3] || zoom < 15) {
      if (_wanted == null) return;
      _generation++;
      _activeGeneration = null;
      _pendingFactIds.clear();
      _factDebounce?.cancel();
      _wanted = null;
      _showPage(null, _MapLoadStatus.ready);
      return;
    }
    final key =
        '${city.id}|$zoom|${bounds.map((it) => it.toStringAsFixed(4)).join(',')}';
    if (key == _wanted && !retry) {
      _scheduleFactRefresh();
      return;
    }
    _wanted = key;
    final generation = ++_generation;
    final cached = _cache[key];
    _showPage(
      cached ?? _page,
      cached == null ? _MapLoadStatus.loading : _MapLoadStatus.ready,
    );
    if (cached != null && !retry) {
      _scheduleFactRefresh();
      return;
    }
    // Every bulk request started after these notifications already sees the
    // committed data. A newer notification during flight waits for settlement.
    _pendingFactIds.clear();
    _activeGeneration = generation;
    try {
      final page = await _repository.features(city.id, bounds, zoom);
      if (!mounted || generation != _generation) return;
      _cache[key] = page;
      if (_cache.length > 20) _cache.remove(_cache.keys.first);
      _showPage(page, _MapLoadStatus.ready);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      _status.value = _MapLoadStatus.failed;
    } finally {
      if (mounted && _activeGeneration == generation) {
        _activeGeneration = null;
        _scheduleFactRefresh();
      }
    }
  }

  Future<void> _select(
    String id, {
    CityFeature? snapshot,
    String? snapshotCity,
  }) async {
    if (_showing || !mounted || ModalRoute.of(context)?.isCurrent == false)
      return;
    // A list row was actually rendered from a read-only snapshot. A late
    // viewport response cannot invalidate that selection or substitute a
    // different object. Reject cross-city snapshots explicitly.
    if (snapshot != null) {
      final cities = context.read<CityCubit>();
      if (!cities.enabled ||
          snapshotCity != widget.city.id ||
          snapshotCity != cities.state.id ||
          snapshot.id != id)
        return;
    }
    final feature =
        snapshot ?? _features.where((it) => it.id == id).firstOrNull;
    if (feature == null) return;
    _showing = true;
    try {
      await openCityFeature(context, widget.city, feature, widget.onOpen);
    } finally {
      _showing = false;
    }
  }

  Future<void> _openLoadedObjects() async {
    if (_showing ||
        !mounted ||
        _status.value != _MapLoadStatus.ready ||
        _features.isEmpty)
      return;
    final page = _page!;
    final snapshotCity = widget.city.id;
    final snapshotViewport = _wanted;
    final previous = _loadedListScroll;
    final initialOffset =
        previous != null &&
            identical(previous.page, page) &&
            previous.city == snapshotCity &&
            previous.viewport == snapshotViewport
        ? previous.offset
        : 0.0;
    void rememberOffset(double offset) {
      // A closing sheet may still build/scroll while a delayed viewport or
      // city change has taken effect; never let it overwrite the new list.
      if (!mounted ||
          !identical(_page, page) ||
          _wanted != snapshotViewport ||
          widget.city.id != snapshotCity ||
          context.read<CityCubit>().state.id != snapshotCity ||
          !context.read<CityCubit>().enabled ||
          _status.value != _MapLoadStatus.ready) {
        return;
      }
      _loadedListScroll = (
        page: page,
        city: snapshotCity,
        viewport: snapshotViewport,
        offset: math.max(0.0, offset),
      );
    }

    // A local snapshot, not a new request or map-camera update. Named and
    // addressed objects are more useful first; the stable ID breaks ties.
    final items = List<CityFeature>.of(_features);
    int rank(CityFeature feature) => feature.name.trim().isNotEmpty
        ? 0
        : feature.address.trim().isNotEmpty
        ? 1
        : 2;
    items.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      if (byRank != 0) return byRank;
      final byName = (a.name.isNotEmpty ? a.name : a.address)
          .toLowerCase()
          .compareTo((b.name.isNotEmpty ? b.name : b.address).toLowerCase());
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });
    _showing = true;
    String? selected;
    try {
      selected = await showSteriaSheet<String>(
        context: context,
        builder: (sheetContext) => BlocListener<CityCubit, City>(
          listener: (context, current) {
            if (!context.read<CityCubit>().enabled ||
                current.id != snapshotCity)
              Navigator.of(sheetContext).maybePop();
          },
          child: _LoadedMapObjects(
            features: items,
            truncated: page.truncated,
            initialOffset: initialOffset,
            onOffsetChanged: rememberOffset,
          ),
        ),
      );
    } finally {
      _showing = false;
    }
    if (selected != null && mounted) {
      final selectedFeature = items
          .where((it) => it.id == selected)
          .firstOrNull;
      if (selectedFeature != null) {
        await _select(
          selected,
          snapshot: selectedFeature,
          snapshotCity: snapshotCity,
        );
      }
    }
  }

  /// Prefer the smallest containing outline, excluding holes.
  void _tapMap(LatLng point, {Set<String>? hitIds}) {
    if (_showing) return;
    CityFeature? best;
    double smallest = double.infinity;
    bool inside(List<LatLng> ring) {
      var result = false;
      for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
        final a = ring[i], b = ring[j];
        if ((a.latitude > point.latitude) != (b.latitude > point.latitude) &&
            point.longitude <
                (b.longitude - a.longitude) *
                        (point.latitude - a.latitude) /
                        (b.latitude - a.latitude) +
                    a.longitude) {
          result = !result;
        }
      }
      return result;
    }

    for (final feature in _features) {
      if (hitIds != null && !hitIds.contains(feature.id)) continue;
      for (final part in feature.rings) {
        if (!inside(part.first) || part.skip(1).any(inside)) continue;
        var area = 0.0;
        final ring = part.first;
        for (var i = 1; i < ring.length; i++) {
          area +=
              (ring[i - 1].longitude - point.longitude) *
                  (ring[i].latitude - point.latitude) -
              (ring[i].longitude - point.longitude) *
                  (ring[i - 1].latitude - point.latitude);
        }
        if (area.abs() < smallest) {
          smallest = area.abs();
          best = feature;
        }
      }
    }
    if (best != null) _select(best.id);
  }

  @override
  Widget build(BuildContext context) {
    final city = widget.city;
    final saved = _cities.mapPosition(city.id);
    final initial =
        (saved == null ? null : (LatLng(saved.lat, saved.lon), saved.zoom)) ??
        (city.id == 'samui' && city.zoom < 15
            ? (const LatLng(9.46582, 100.04539), 16.8)
            : (
                LatLng(city.lat, city.lon),
                city.metropolis && city.zoom < 15 ? 16.0 : city.zoom,
              ));
    final theme = Theme.of(context);
    final glassColors = theme.extension<GlassColors>();
    final insets = MediaQuery.paddingOf(context);
    final top = insets.top;
    final size = MediaQuery.sizeOf(context);
    // In landscape the vertical zoom stack can cover the map status panel.
    // Lay it beside attribution instead, retaining a usable centre.
    final compactWide =
        widget.embedded && size.height < 520 && size.width >= 620;
    final left = insets.left;
    final right = insets.right;
    final dark = theme.brightness == Brightness.dark;
    final visibleFeatures = _features;
    final hasUnknownInfo = _allFeatures.any((it) => it.hasMeaningfulInfo == null);
    final bottom = widget.embedded && glassColors != null
        ? math.max(
                MediaQuery.paddingOf(context).bottom,
                GlassTabBar.margin.bottom,
              ) +
              GlassTabBar.height +
              8
        : MediaQuery.paddingOf(context).bottom;
    return BlocListener<CityCubit, City>(
      listener: (context, value) {
        if (!widget.embedded &&
            (!context.read<CityCubit>().enabled || value.id != city.id)) {
          // Close map when disabled externally, not a different route.
          final route = ModalRoute.of(context);
          if (route != null) {
            final navigator = Navigator.of(context);
            navigator.popUntil(
              (candidate) => identical(candidate, route) || candidate.isFirst,
            );
            if (route.isCurrent && !route.isFirst) navigator.pop();
          }
        }
      },
      child: Scaffold(
        appBar: glassColors == null && !widget.embedded
            ? AppBar(title: Text(city.name))
            : null,
        body: Stack(
          children: [
            FlutterMap(
              mapController: _controller,
              options: MapOptions(
                initialCenter: initial.$1,
                initialZoom: initial.$2,
                minZoom: 10,
                maxZoom: 19,
                cameraConstraint: CameraConstraint.containCenter(
                  bounds: LatLngBounds(
                    LatLng(city.bounds[1], city.bounds[0]),
                    LatLng(city.bounds[3], city.bounds[2]),
                  ),
                ),
                onMapReady: () {
                  _mapReady = true;
                  _schedule();
                },
                onTap: (_, point) => _tapMap(point),
                onPositionChanged: (camera, _) {
                  _cities.rememberMapPosition(city.id, camera.center.latitude, camera.center.longitude, camera.zoom);
                  _schedule();
                },
              ),
              children: [
                if (glassColors != null && dark)
                  const ColorFiltered(
                    colorFilter: darkMapFilter,
                    child: OsmTiles(),
                  )
                else
                  const OsmTiles(),
                GestureDetector(
                  behavior: HitTestBehavior.deferToChild,
                  onTap: () {
                    final hit = _hits.value;
                    if (hit != null) {
                      _tapMap(hit.coordinate, hitIds: hit.hitValues.toSet());
                    }
                  },
                  child: PolygonLayer<String>(
                    hitNotifier: _hits,
                    polygons: [
                      for (final feature in visibleFeatures)
                        for (final part in feature.rings)
                          Polygon<String>(
                            points: part.first,
                            holePointsList: part.skip(1).toList(),
                            color: _mapStyle(feature.hasMeaningfulInfo, dark).color
                                .withValues(alpha: _mapStyle(feature.hasMeaningfulInfo, dark).fill),
                            borderColor: _mapStyle(feature.hasMeaningfulInfo, dark).color,
                            borderStrokeWidth: _mapStyle(feature.hasMeaningfulInfo, dark).stroke,
                            hitValue: feature.id,
                          ),
                    ],
                  ),
                ),
                MarkerLayer(
                  markers: [
                    for (final feature in visibleFeatures)
                      if (feature.point case final point?)
                        Marker(
                          point: point,
                          width: 42,
                          height: 42,
                          child: IconButton(
                            key: ValueKey('feature-${feature.id}'),
                            tooltip: '${feature.name.isEmpty ? 'Объект' : feature.name} · ${_infoLabel(feature)}',
                            icon: Icon(
                              _mapStyle(feature.hasMeaningfulInfo, dark).icon,
                              color: _mapStyle(feature.hasMeaningfulInfo, dark).color,
                            ),
                            onPressed: () => _select(feature.id),
                          ),
                        ),
                  ],
                ),
              ],
            ),
            if (widget.embedded)
              Positioned(
                top: top + 6,
                left: left + 12,
                right: right + 12,
                child: const CityControls(),
              )
            else if (glassColors != null)
              Positioned(
                top: top + 10,
                left: left + 12,
                right: right + 12,
                child: Row(
                  children: [
                    GlassIconButton(
                      icon: CupertinoIcons.chevron_back,
                      label: 'Назад',
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 10),
                    GlassSurface(
                      radius: 24,
                      minTint: .75,
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 18,
                      ),
                      child: Text(
                        city.name,
                        style: TextStyle(
                          color: glassColors.label,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Positioned(
              left: compactWide ? left + 12 : null,
              right: compactWide ? null : right + 12,
              bottom:
                  bottom +
                  (compactWide
                      ? 8
                      : city.id == 'samui'
                      ? 130
                      : 66),
              child: _MapPane(
                child: Flex(
                  direction: compactWide ? Axis.horizontal : Axis.vertical,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const ValueKey('map-zoom-in'),
                      tooltip: 'Приблизить карту',
                      onPressed: () {
                        final camera = _controller.camera;
                        _controller.move(
                          camera.center,
                          (camera.zoom + 1).clamp(10, 19).toDouble(),
                        );
                        _schedule();
                      },
                      icon: const Icon(CupertinoIcons.plus),
                    ),
                    IconButton(
                      key: const ValueKey('map-zoom-out'),
                      tooltip: 'Отдалить карту',
                      onPressed: () {
                        final camera = _controller.camera;
                        _controller.move(
                          camera.center,
                          (camera.zoom - 1).clamp(10, 19).toDouble(),
                        );
                        _schedule();
                      },
                      icon: const Icon(CupertinoIcons.minus),
                    ),
                  ],
                ),
              ),
            ),
            if (city.metropolis)
              Positioned(
                left: left + 12,
                right: right + 68,
                bottom: bottom + (city.id == 'nyc' ? 56 : 48),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _MapPane(
                    child: TextButton(
                      key: const ValueKey('map-city-coverage'),
                      onPressed: () => showSteriaSheet<void>(
                        context: context,
                        builder: (_) => CityAdditionalInformation(
                          cities: [city],
                          initiallyExpanded: true,
                        ),
                      ),
                      child: const Text('Доп. информация'),
                    ),
                  ),
                ),
              ),
            if (city.id == 'samui')
              Positioned(
                bottom: bottom + 58,
                left: left + 10,
                right: right + 10,
                child: _MapPane(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final area in [
                          ('Ламай', const LatLng(9.46582, 100.04539), 16.8),
                          ('Чавенг', const LatLng(9.52311, 100.04856), 16.8),
                          ('Банграк', const LatLng(9.55654, 100.05388), 16.8),
                          ('Остров', LatLng(city.lat, city.lon), city.zoom),
                        ])
                          TextButton(
                            key: ValueKey('samui-area-${area.$1}'),
                            onPressed: () {
                              _controller.move(area.$2, area.$3);
                              _schedule();
                            },
                            child: Text(area.$1),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            Positioned(
              top: glassColors == null && !widget.embedded ? 12 : top + 66,
              left: left + 12,
              right: right + 12,
              child: _MapPane(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: ValueListenableBuilder<_MapLoadStatus>(
                    valueListenable: _status,
                    builder: (context, status, _) => Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            if (status == _MapLoadStatus.loading)
                              const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            if (status == _MapLoadStatus.loading)
                              const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                status == _MapLoadStatus.failed
                                    ? (_page == null
                                          ? 'Не удалось загрузить объекты.'
                                          : 'Не удалось загрузить объекты. Последние данные сохранены.')
                                    : status == _MapLoadStatus.loading
                                    ? 'Загружаем объекты…'
                                    : _page?.truncated == true &&
                                          _allFeatures.isEmpty
                                    ? 'Увеличьте масштаб, чтобы появились контуры.'
                                    : _page == null
                                    ? 'Приблизьте карту, чтобы увидеть объекты.'
                                    : _filter != _MapInfoFilter.all && visibleFeatures.isEmpty
                                    ? (_allFeatures.isNotEmpty && _allFeatures.every((it) => it.hasMeaningfulInfo == null)
                                        ? 'Наличие сведений пока неизвестно. Выберите «Все здания».'
                                        : _page?.truncated == true
                                        ? 'В загруженной части нет совпадений. Приблизьте карту.'
                                        : 'Нет совпадений в загруженной области. Смените фильтр или район.')
                                    : _page?.truncated == true
                                    ? 'Нажмите на контур. Увеличьте масштаб для остальных объектов.'
                                    : _allFeatures.isEmpty
                                    ? 'Здесь нет контуров в базе. Попробуйте соседний район.'
                                    : 'Нажмите на выделенный контур здания или отметку.',
                              ),
                            ),
                            if (status == _MapLoadStatus.failed)
                              TextButton(
                                onPressed: () => _load(retry: true),
                                child: const Text('Повторить'),
                              ),
                          ],
                        ),
                        _MapInformationControls(
                          city: city.id,
                          selection: _filter,
                          onChanged: _changeFilter,
                          dark: dark,
                          hasUnknown: hasUnknownInfo,
                        ),
                        if (status == _MapLoadStatus.ready &&
                            visibleFeatures.isNotEmpty)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              key: const ValueKey('map-loaded-objects'),
                              onPressed: _openLoadedObjects,
                              icon: const Icon(
                                CupertinoIcons.list_bullet,
                                size: 18,
                              ),
                              label: const Text('Объекты в этой области'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: bottom + 8,
              right: right + 8,
              child: _MapPane(
                child: Wrap(
                  children: [
                    if (_allFeatures.any(
                      (feature) =>
                          feature.source.contains('how-old-is-this.house'),
                    ))
                      TextButton(
                        onPressed: () => launchUrl(
                          Uri.parse('https://how-old-is-this.house/'),
                        ),
                        child: const Text('© how-old-is-this.house · ODbL'),
                      ),
                    if (city.id == 'nyc')
                      TextButton(
                        onPressed: () => launchUrl(NycSources.footprints),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          textStyle: const TextStyle(fontSize: 11),
                        ),
                        child: const Text('NYC Open Data · OTI / LPC'),
                      ),
                    TextButton(
                      onPressed: () => launchUrl(
                        Uri.parse('https://www.openstreetmap.org/copyright'),
                      ),
                      style: city.id == 'nyc'
                          ? TextButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              textStyle: const TextStyle(fontSize: 11),
                            )
                          : null,
                      child: const Text('© OpenStreetMap'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapInformationControls extends StatelessWidget {
  const _MapInformationControls({
    required this.city, required this.selection, required this.onChanged,
    required this.dark, required this.hasUnknown,
  });
  final String city;
  final _MapInfoFilter selection;
  final ValueChanged<_MapInfoFilter> onChanged;
  final bool dark, hasUnknown;

  @override
  Widget build(BuildContext context) {
    Widget symbol(bool? info, String label) {
      final style = _mapStyle(info, dark);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(child: Container(
            width: 16, height: 13,
            decoration: BoxDecoration(
              color: style.color.withValues(alpha: style.fill),
              border: Border.all(color: style.color, width: style.stroke),
              borderRadius: BorderRadius.circular(2),
            ),
          )),
          const SizedBox(width: 4),
          Flexible(child: Text(label, style: Theme.of(context).textTheme.labelSmall)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PopupMenuButton<_MapInfoFilter>(
          key: const ValueKey('map-information-filter'),
          tooltip: 'Фильтр зданий: ${selection.label(city)}',
          initialValue: selection,
          onSelected: onChanged,
          itemBuilder: (context) => [
            for (final item in _MapInfoFilter.values)
              PopupMenuItem<_MapInfoFilter>(
                key: ValueKey('map-information-filter-${item.name}'),
                value: item,
                child: Row(children: [
                  Expanded(child: Text(item.label(city))),
                  if (item == selection) const Icon(Icons.check, size: 20),
                ]),
              ),
          ],
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.filter_alt_outlined, size: 20),
              const SizedBox(width: 8),
              Flexible(child: Text(selection.label(city),
                style: Theme.of(context).textTheme.labelLarge)),
              const Icon(Icons.arrow_drop_down),
            ]),
          ),
        ),
        Wrap(
          spacing: 12, runSpacing: 4,
          children: [
            symbol(true, 'Со сведениями'),
            symbol(false, 'Без сведений'),
            if (hasUnknown) symbol(null, 'Неизвестно'),
          ],
        ),
      ],
    );
  }
}

/// List only the actual loaded snapshot. The server may truncate a viewport;
/// never imply the count covers every building in the area.
class _LoadedMapObjects extends StatefulWidget {
  const _LoadedMapObjects({
    required this.features,
    required this.truncated,
    required this.initialOffset,
    required this.onOffsetChanged,
  });
  final List<CityFeature> features;
  final bool truncated;
  final double initialOffset;
  final ValueChanged<double> onOffsetChanged;

  @override
  State<_LoadedMapObjects> createState() => _LoadedMapObjectsState();
}

class _LoadedMapObjectsState extends State<_LoadedMapObjects> {
  double _drag = 0;
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    _scroll = ScrollController(
      initialScrollOffset: widget.initialOffset,
      keepScrollOffset: false,
    )..addListener(_rememberOffset);
  }

  void _rememberOffset() {
    if (_scroll.hasClients) widget.onOffsetChanged(_scroll.offset);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final features = widget.features;
    final truncated = widget.truncated;
    final glass = Theme.of(context).extension<GlassColors>();
    final color = glass?.label ?? Theme.of(context).colorScheme.onSurface;
    final secondary =
        glass?.secondaryLabel ?? Theme.of(context).colorScheme.onSurfaceVariant;
    // Flutter's no-animation bottom sheet may not advance its route's
    // drag animation. Keep the exact downward-dismiss affordance functional
    // under Reduce Motion without adding decorative movement.
    Widget headerGesture(Widget child) =>
        MediaQuery.disableAnimationsOf(context)
        ? GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: (_) => _drag = 0,
            onVerticalDragUpdate: (event) => _drag += event.delta.dy,
            onVerticalDragCancel: () => _drag = 0,
            onVerticalDragEnd: (event) {
              final dismiss =
                  _drag > 84 ||
                  (_drag > 20 &&
                      event.primaryVelocity != null &&
                      event.primaryVelocity! > 650);
              _drag = 0;
              if (dismiss && mounted) Navigator.of(context).maybePop();
            },
            child: child,
          )
        : child;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .66,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          headerGesture(
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 10, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Объекты в этой области',
                        style: TextStyle(
                          color: color,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  if (glass == null)
                    IconButton(
                      tooltip: 'Закрыть',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: Text(
              truncated
                  ? 'Загружено: ${features.length}. Список неполный — приблизьте карту.'
                  : 'Загружено: ${features.length}. Только последняя загруженная область.',
              style: TextStyle(color: secondary, fontSize: 13),
            ),
          ),
          Flexible(
            child: ListView.separated(
              key: const ValueKey('map-loaded-objects-list'),
              controller: _scroll,
              primary: false,
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 12),
              itemCount: features.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final feature = features[index];
                final title = feature.name.trim().isNotEmpty
                    ? feature.name
                    : feature.address.trim().isNotEmpty
                    ? feature.address
                    : 'Здание без названия';
                return ListTile(
                  key: ValueKey('map-list-${feature.id}'),
                  title: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      if (feature.address.isNotEmpty &&
                          feature.address != title)
                        feature.address,
                      _infoLabel(feature),
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(CupertinoIcons.chevron_right, size: 18),
                  onTap: () => Navigator.pop(context, feature.id),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _MapPane extends StatelessWidget {
  const _MapPane({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      Theme.of(context).extension<GlassColors>() != null
      ? GlassSurface(radius: 22, minTint: .78, child: child)
      : Card(child: child);
}

Future<void> openCityFeature(
  BuildContext context,
  City city,
  CityFeature feature,
  ValueChanged<HouseData> onOpen,
) async {
  if (city.id != 'spb') {
    if (city.id == 'nyc' && !CityIdentity.isExactFeature(city.id, feature.id))
      return;
    var point = feature.point;
    if (point == null && feature.rings.isNotEmpty) {
      final points = feature.rings.first.first;
      point = LatLng(
        points.map((p) => p.latitude).reduce((a, b) => a + b) / points.length,
        points.map((p) => p.longitude).reduce((a, b) => a + b) / points.length,
      );
    }
    final seed = HouseData(
      name: feature.name.isNotEmpty ? feature.name : 'Здание без названия',
      address: feature.address,
      cityId: city.id,
      featureId: feature.id,
      lat: point?.latitude,
      lon: point?.longitude,
    );
    final accepted = await showSteriaSheet<bool>(
      context: context,
      builder: (sheetContext) => BlocListener<CityCubit, City>(
        listener: (context, current) {
          if (!context.read<CityCubit>().enabled || current.id != city.id)
            Navigator.of(sheetContext).maybePop();
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                seed.name,
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              if (seed.address.isNotEmpty) Text(seed.address),
              const SizedBox(height: 10),
              if (city.id == 'nyc')
                TextButton(
                  onPressed: () => launchUrl(NycSources.footprints),
                  child: const Text(NycSources.credit),
                )
              else
                const Text('© OpenStreetMap'),
              _FeatureAction(
                onPressed: () => Navigator.of(sheetContext).pop(true),
                child: const Text('Подробнее'),
              ),
            ],
          ),
        ),
      ),
    );
    if (accepted == true &&
        context.mounted &&
        context.read<CityCubit>().state.id == city.id)
      onOpen(seed);
    return;
  }
  await showSteriaSheet<void>(
    context: context,
    builder: (sheetContext) {
      final content = _FeatureSheet(
        city: city,
        feature: feature,
        onOpen: (house) {
          Navigator.of(sheetContext).pop();
          onOpen(house);
        },
      );
      final guarded = BlocListener<CityCubit, City>(
        listener: (context, value) {
          if (!context.read<CityCubit>().enabled || value.id != city.id) {
            final route = ModalRoute.of(sheetContext);
            if (route?.isCurrent == true) Navigator.of(sheetContext).pop();
          }
        },
        child: content,
      );
      return guarded;
    },
  );
}

Future<void> openCitySearchResult(
  BuildContext context,
  HouseData house,
  ValueChanged<HouseData> onOpen,
) async {
  final cubit = context.read<CityCubit>();
  if (!cubit.showControls ||
      cubit.state.id != house.cityId ||
      house.featureId == null)
    return;
  if (house.cityId != 'spb') {
    onOpen(house);
    return;
  }
  await openCityFeature(
    context,
    cubit.state,
    CityFeature(
      id: house.featureId!,
      name: house.name,
      address: house.address,
      source: '',
      hasInfo: false,
      rings: const [],
    ),
    onOpen,
  );
}

class _FeatureSheet extends StatefulWidget {
  const _FeatureSheet({
    required this.city,
    required this.feature,
    required this.onOpen,
  });
  final City city;
  final CityFeature feature;
  final ValueChanged<HouseData> onOpen;

  @override
  State<_FeatureSheet> createState() => _FeatureSheetState();
}

class _FeatureSheetState extends State<_FeatureSheet> {
  final _repository = CityFeatureRepository();
  FeatureDetail? _detail;
  bool _busy = true, _failed = false;
  Timer? _timer;
  int _polls = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({String? session}) async {
    if (!mounted ||
        !context.read<CityCubit>().enabled ||
        context.read<CityCubit>().state.id != widget.city.id)
      return;
    if (session != null)
      setState(() {
        _busy = true;
        _failed = false;
      });
    try {
      final detail = await _repository.detail(
        widget.city.id,
        widget.feature.id,
        session: session,
      );
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _busy = false;
        _failed = false;
      });
      if (detail.status == 'researching') {
        if (++_polls <= 40) {
          _timer = Timer(const Duration(seconds: 3), _load);
        } else {
          setState(() => _failed = true);
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failed = true;
      });
    }
  }

  static String _factLabel(dynamic key) => switch (key) {
    'architect' => 'Архитектор',
    'style' => 'Стиль',
    'year' || 'years' || 'built' || 'construction_year' => 'Год постройки',
    'purpose' || 'use' => 'Назначение',
    'description' => 'Описание',
    'history' => 'История',
    'name' => 'Название',
    'type' => 'Тип',
    _ => 'Сведения',
  };

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountCubit>().state;
    final detail = _detail;
    final status = detail?.status;
    final house = detail?.house;
    final canonical = house?.hasCanonicalFacts == true;
    final name = canonical
        ? house!.name
        : detail?.name.isNotEmpty == true
        ? detail!.name
        : widget.feature.name;
    final address = canonical
        ? house!.address
        : detail?.address.isNotEmpty == true
        ? detail!.address
        : widget.feature.address;
    final info = detail?.json['info'];
    final unidentified = detail?.reason == 'unidentified_building';
    final coords = (detail?.json['lat'], detail?.json['lon']);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name.isNotEmpty
              ? name
              : unidentified
              ? 'Здание без названия'
              : 'Объект на карте',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (address.isNotEmpty) Text(address),
        if (widget.feature.source.isNotEmpty)
          Text('Источник: ${widget.feature.source}'),
        if (_busy) const LinearProgressIndicator(),
        if (_failed)
          TextButton(
            onPressed: () {
              _polls = 0;
              _load();
            },
            child: const Text('Не удалось загрузить. Повторить'),
          ),
        if (status == 'researching') const Text('Ищем сведения…'),
        if (status == 'partial') const Text('Найдена часть сведений'),
        if (status == 'metadata_only' || status == 'not_found')
          const Text('Дополнительных сведений пока нет'),
        if (status == 'failed') const Text('Не удалось найти сведения'),
        if (unidentified)
          const Text(
            'В OpenStreetMap есть только контур. Пока нет названия или адреса, по которым можно надёжно найти историю здания.',
          ),
        if (coords case (final num lat, final num lon))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Координаты: ${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}',
            ),
          ),
        if (detail?.reason.isNotEmpty == true && !unidentified)
          const Text(
            'Для этого объекта пока недостаточно подтверждённых сведений.',
          ),
        if (!canonical && info is Map)
          for (final item in info.entries)
            if (item.value case final Map fact)
              if (fact['value'] case final String value when value.isNotEmpty)
                if (fact['source'] case final Map source)
                  if (Uri.tryParse(source['url']?.toString() ?? '')
                      case final url?
                      when url.isScheme('https') || url.isScheme('http')) ...[
                    const SizedBox(height: 8),
                    Text(
                      _factLabel(item.key),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(value),
                    TextButton(
                      onPressed: () => launchUrl(url),
                      child: Text(source['title']?.toString() ?? url.host),
                    ),
                    if (fact['checked_at'] case final String checked)
                      if (DateTime.tryParse(checked) case final date?)
                        Text(
                          'Проверено: ${date.toLocal().day}.${date.toLocal().month}.${date.toLocal().year}',
                        ),
                  ],
        if (detail != null)
          for (final source in detail.sources)
            if (Uri.tryParse(source['url']?.toString() ?? '') case final url?
                when url.isScheme('https') || url.isScheme('http'))
              TextButton(
                onPressed: () => launchUrl(url),
                child: Text(source['title']?.toString() ?? url.host),
              ),
        if (house != null && status == 'known')
          _FeatureAction(
            onPressed: () => widget.onOpen(house),
            child: const Text('Подробнее'),
          ),
        if (!_busy &&
            !unidentified &&
            status != 'researching' &&
            status != 'known' &&
            detail != null)
          if (account.signedIn)
            _FeatureAction(
              onPressed: () {
                _polls = 0;
                _load(session: account.session);
              },
              child: const Text('Найти сведения'),
            )
          else
            const Text('Войдите в аккаунт в настройках, чтобы найти сведения.'),
      ],
    );
    final animate =
        Theme.of(context).extension<GlassColors>() != null &&
        !MediaQuery.disableAnimationsOf(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: animate
          ? TweenAnimationBuilder<double>(
              key: ValueKey('feature-status-${status ?? 'loading'}'),
              tween: Tween(begin: .7, end: 1),
              duration: GlassMotion.of(context, 220),
              builder: (_, opacity, child) =>
                  Opacity(opacity: opacity, child: child),
              child: content,
            )
          : content,
    );
  }
}

class _FeatureAction extends StatelessWidget {
  const _FeatureAction({required this.onPressed, required this.child});
  final VoidCallback onPressed;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    if (colors == null) return FilledButton(onPressed: onPressed, child: child);
    return Pressable(
      onTap: onPressed,
      child: GlassSurface(
        radius: 22,
        minTint: .85,
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 18),
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color: colors.accent,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
          child: Center(child: child),
        ),
      ),
    );
  }
}
