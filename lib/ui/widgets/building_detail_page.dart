import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:steriaf/api/owner_http.dart' show ownerActionsAllowed;
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_architect_page.dart';
import 'package:steriaf/ui/glass/glass_house_morph.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/glass/glass_surroundings.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/pages/architect_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';

import 'building_card_loader.dart';
import 'building_sheet_card_presentation.dart';
import 'building_sheet_full_body.dart';
import 'card_media_stretch.dart';
import 'house_map.dart';
import 'house_surroundings.dart';
import 'sheet_nearby_list.dart';
import 'steria_motion.dart';
import 'route_escape_back.dart';

/// One full card for search, shared links, architect works and map sheets.
/// Hosts retain their own navigation, entry lifecycle and scroll controller.
class BuildingDetailPage extends StatefulWidget {
  const BuildingDetailPage({
    super.key,
    required this.house,
    this.heroTag,
    this.drawingFirst = false,
    this.approximateFirst = false,
    this.allowEntry = false,
    this.sheet,
  });
  final HouseData house;
  final String? heroTag;
  final bool drawingFirst, approximateFirst, allowEntry;
  final BuildingSheetCardPresentation? sheet;
  @override
  State<BuildingDetailPage> createState() => _BuildingDetailPageState();
}

class _BuildingDetailPageState extends State<BuildingDetailPage>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _full = ValueNotifier(false);
  final _research = ValueNotifier(false);
  bool _supplementVisible = false;
  final _draw = ValueNotifier(0);
  final _stretch = ValueNotifier<double>(1);
  final _contact = ValueNotifier(false);
  final _pointers = <int>{};
  HouseSurroundingsMemo _nearby = HouseSurroundingsMemo();
  late final AnimationController _return = AnimationController(vsync: this)
    ..addListener(() {
      _stretch.value = 1 + (_returnFrom - 1) * (1 - _return.value);
    });
  ModalRoute<dynamic>? _route;
  double _pull = 0, _returnFrom = 1;
  bool _dragging = false;
  static const _maxStretch = .12, _stretchDistance = 80.0;

  @override
  void initState() {
    super.initState();
    widget.sheet?.fullSettled.addListener(_hostChanged);
  }

  void _hostChanged() => _routeChanged(AnimationStatus.completed);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (!identical(route, _route)) {
      _route?.animation?.removeStatusListener(_routeChanged);
      _route?.secondaryAnimation?.removeStatusListener(_routeChanged);
      _route = route;
      _route?.animation?.addStatusListener(_routeChanged);
      _route?.secondaryAnimation?.addStatusListener(_routeChanged);
    }
    _routeChanged(AnimationStatus.completed);
    if (!_dragging && _return.isAnimating && SteriaMotion.reduced(context)) {
      _return.stop();
      _stretch.value = 1;
    }
  }

  void _routeChanged(AnimationStatus _) {
    _full.value =
        (widget.sheet?.fullSettled.value ?? true) &&
        (_route == null || _route!.isCurrent) &&
        (_route?.animation == null ||
            _route!.animation!.status == AnimationStatus.completed);
    _research.value =
        (widget.sheet?.fullSettled.value ?? true) &&
        (_full.value || _supplementVisible);
  }

  void _supplementChanged(bool visible) {
    if (!mounted) return;
    _supplementVisible = visible;
    _hostChanged();
  }

  @override
  void didUpdateWidget(covariant BuildingDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sheet?.fullSettled != widget.sheet?.fullSettled) {
      oldWidget.sheet?.fullSettled.removeListener(_hostChanged);
      widget.sheet?.fullSettled.addListener(_hostChanged);
      _hostChanged();
    }
    if (oldWidget.house != widget.house) _nearby = HouseSurroundingsMemo();
  }

  void _setPull(double value) {
    _pull = value.clamp(0.0, 1000.0);
    _stretch.value = 1 + _maxStretch * _pull / (_pull + _stretchDistance);
  }

  void _interruptReturn() {
    if (_return.isAnimating) _return.stop();
    final overflow = (_stretch.value - 1).clamp(0.0, _maxStretch - .0001);
    _pull = _stretchDistance * overflow / (_maxStretch - overflow);
  }

  void _finishPull() {
    if (_return.isAnimating && !_dragging) return;
    _dragging = false;
    _pull = 0;
    if (_stretch.value <= 1) return;
    _return.stop();
    if (SteriaMotion.reduced(context)) {
      _stretch.value = 1;
      return;
    }
    _returnFrom = _stretch.value;
    _return.value = 0;
    _return.animateTo(
      1,
      duration: SteriaMotion.tapSettle,
      curve: SteriaMotion.curve,
    );
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical)
      return false;
    final metrics = notification.metrics;
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _interruptReturn();
      _dragging = true;
    }
    if (notification is OverscrollNotification &&
        notification.dragDetails != null &&
        _dragging &&
        notification.overscroll < 0 &&
        metrics.pixels <= metrics.minScrollExtent) {
      _setPull(_pull - notification.overscroll);
    } else if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null &&
        _dragging) {
      if (metrics.pixels < metrics.minScrollExtent)
        _setPull(metrics.minScrollExtent - metrics.pixels);
      else if ((notification.scrollDelta ?? 0) > 0 && _pull > 0)
        _setPull(_pull - (notification.scrollDelta ?? 0));
      else if (metrics.pixels > metrics.minScrollExtent)
        _setPull(0);
    }
    if (notification is ScrollEndNotification) _finishPull();
    return false;
  }

  void _release(int pointer) {
    _pointers.remove(pointer);
    _contact.value = _pointers.isNotEmpty;
    _finishPull();
  }

  void _openBuilding(HouseData house) {
    if (Theme.of(context).extension<GlassColors>() != null)
      GlassHousePage.open(context, house);
    else
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => HousePage(houseData: house, allowEntry: true),
        ),
      );
  }

  void _openArchitect(BuildContext context, String name, HouseData house) {
    if (Theme.of(context).extension<GlassColors>() != null)
      GlassArchitectPage.open(
        context,
        name,
        house: house.fullAddress,
        city: house.cityId,
        origin: house,
      );
    else
      ArchitectPage.open(
        context,
        name,
        house: house.fullAddress,
        city: house.cityId,
        origin: house,
      );
  }

  @override
  void dispose() {
    _route?.animation?.removeStatusListener(_routeChanged);
    _route?.secondaryAnimation?.removeStatusListener(_routeChanged);
    widget.sheet?.fullSettled.removeListener(_hostChanged);
    _return.dispose();
    _scroll.dispose();
    _full.dispose();
    _research.dispose();
    _draw.dispose();
    _stretch.dispose();
    _contact.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isGlass = Theme.of(context).extension<GlassColors>() != null;
    final host = widget.sheet;
    final presentation = host == null
        ? BuildingSheetCardPresentation(
            scroll: _scroll,
            fullSettled: _full,
            drawRequest: _draw,
            supplementVisibility: _supplementChanged,
            requestDrawing: () => _draw.value++,
            openBuilding: _openBuilding,
            openArchitect: _openArchitect,
            backLabel: 'Назад',
            back: () {
              Navigator.maybePop(context);
              return true;
            },
          )
        : BuildingSheetCardPresentation(
            scroll: host.scroll,
            fullSettled: _full,
            initialDetail: host.initialDetail,
            openBuilding: host.openBuilding,
            openArchitect: host.openArchitect,
            drawRequest: host.drawRequest,
            requestDrawing: host.requestDrawing,
            previousTitle: host.previousTitle,
            backLabel: host.backLabel,
            back: host.back,
            readyDrawings: host.readyDrawings,
            supplementVisibility: _supplementChanged,
          );
    return BuildingCardLoader(
      house: widget.house,
      allowEntry:
          widget.allowEntry &&
          ownerActionsAllowed &&
          !widget.drawingFirst &&
          !widget.approximateFirst,
      deferInitialLoad:
          widget.sheet == null && houseMorphEnabled(context, widget.heroTag),
      settledEntry: widget.sheet == null ? null : _research,
      initialFeatureDetail: widget.sheet?.initialDetail,
      builder: (context, card) {
        final morph =
            widget.sheet == null &&
                houseMorphEndpointsMatch(widget.house, card.house)
            ? widget.heroTag
            : null;
        Widget body = BuildingSheetFullBody(
          card: card,
          presentation: presentation,
          heroTag: morph,
          drawingFirst: widget.drawingFirst,
          approximateFirst: widget.approximateFirst,
          mediaWrapper: widget.sheet == null && isGlass
              ? (child) => CardMediaStretch(scale: _stretch, child: child)
              : null,
          activeContact: widget.sheet == null ? _contact : null,
          nearby: card.house.cityId == 'spb' || card.house.featureId != null
              ? BuildingDetailSurroundings(
                  house: card.house,
                  memo: _nearby,
                  open: presentation.openBuilding,
                  readGate: presentation.fullSettled,
                )
              : null,
        );
        if (widget.sheet != null) return body;
        body = NotificationListener<ScrollNotification>(
          onNotification: isGlass ? _onScroll : null,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (event) {
              _pointers.add(event.pointer);
              _contact.value = true;
              if (isGlass) _interruptReturn();
            },
            onPointerUp: (event) => _release(event.pointer),
            onPointerCancel: (event) => _release(event.pointer),
            child: body,
          ),
        );
        return RouteEscapeBack(child: Scaffold(body: body));
      },
    );
  }
}

class BuildingDetailSurroundings extends StatelessWidget {
  const BuildingDetailSurroundings({
    super.key,
    required this.house,
    required this.memo,
    required this.open,
    required this.readGate,
  });
  final HouseData house;
  final HouseSurroundingsMemo memo;
  final ValueChanged<HouseData> open;
  final ValueListenable<bool> readGate;
  @override
  Widget build(BuildContext context) {
    if (Theme.of(context).extension<GlassColors>() != null)
      return GlassSurroundings(
        house: house,
        memo: memo,
        sheetOpen: open,
        readGate: readGate,
      );
    return HouseSurroundingsLoader(
      house: house,
      memo: memo,
      readGate: readGate,
      builder: (context, snapshot, retry) {
        if (snapshot.connectionState != ConnectionState.done)
          return const SizedBox(
            height: HouseMap.height,
            child: Center(child: CircularProgressIndicator()),
          );
        final located = locatedHouse(house, snapshot.data);
        final nearby = snapshot.data?.nearby ?? const <NearbyHouse>[];
        final accent = Theme.of(context).colorScheme.primary;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (located != null) ...[
              const SheetNearbyTitle(),
              HouseMap(
                house: located,
                nearby: nearby,
                accent: accent,
                onOpen: open,
                sheet: true,
              ),
            ] else if (!snapshot.hasError) ...[
              const SheetNearbyTitle(),
              Text(
                'Местоположение пока неизвестно.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (snapshot.hasError)
              TextButton(
                onPressed: retry,
                child: const Text(
                  'Не удалось загрузить соседние здания. Повторить',
                ),
              ),
            if (nearby.isNotEmpty)
              SheetNearbyList(nearby: nearby, accent: accent, onOpen: open),
          ],
        );
      },
    );
  }
}
