import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'city_controls.dart';
import 'steria_sheet.dart';
import 'map_building_sheet.dart';
import 'map_filter_controls.dart';
import 'map_geo_scope.dart';

/// One city sheet shared by map and search. Guard remains active until the
/// actual closing animation finishes, including if selection changes city.
class CitySheetCoordinator extends ChangeNotifier {
  final sheet = SteriaSheetController();
  bool _active = false;
  bool _selecting = false;
  MapFilterSheetSession? _filter;
  MapFilterSheetSession? get filter=>_filter;
  VoidCallback? _afterFilterClosed;
  VoidCallback? _closeMapPreview;
  Rect? _openerBounds;
  MapBuildingSheetSession? _building;
  MapBuildingSheetSession? get building=>_building;
  void registerBuilding(MapBuildingSheetSession session){
    if(identical(_building,session))return;
    _building?.removeListener(_buildingChanged);
    _building=session;
    session.addListener(_buildingChanged);
  }
  void unregisterBuilding(MapBuildingSheetSession session){
    if(!identical(_building,session))return;
    _building?.removeListener(_buildingChanged);_building=null;
  }
  void _buildingChanged()=>notifyListeners();
  void dismissAll(){_afterFilterClosed=null;dismiss();_building?.forceClose();}
  bool back(){if(_active){dismiss();return true;}return _building?.back()??false;}


  bool get active => _active;
  void registerMapPreview(VoidCallback close) => _closeMapPreview = close;
  void unregisterMapPreview(VoidCallback close) {
    if (_closeMapPreview == close) _closeMapPreview = null;
  }

  bool open({Rect? openerBounds}) {
    if (_active) return false;
    _openerBounds = openerBounds;
    _building?.forceClose();
    _closeMapPreview?.call();
    _active = true;
    _selecting = false;
    sheet.showMedium();
    notifyListeners();
    return true;
  }
  bool openFilter(MapFilterSheetSession session,{Rect? openerBounds}) {
    if(_active)return false;
    _openerBounds=openerBounds;
    _building?.forceClose();
    _closeMapPreview?.call();
    _filter=session;_active=true;_selecting=false;
    sheet.showMedium();notifyListeners();return true;
  }
  void dismissFilterThen(MapFilterSheetSession session,VoidCallback? task) {
    if(!identical(_filter,session))return;
    _afterFilterClosed=task;dismiss();
  }
  bool beginSelection() {
    if (!_active || _filter!=null || _selecting || sheet.detent == SteriaSheetDetent.closed) return false;
    _selecting = true;
    return true;
  }
  void dismiss() { if (_active) sheet.dismiss(); }
  // Repeated taps at the initiating control are not interpreted as a new
  // outside-dismiss gesture after the overlay has reached its first frame.
  void outsideTap(Offset position) {
    if (_openerBounds?.contains(position) != true) dismiss();
  }
  void settledClosed() {
    if (!_active || sheet.detent != SteriaSheetDetent.closed) return;
    _active = false;
    _selecting = false;
    _openerBounds = null;
    final filter=_filter,after=_afterFilterClosed;
    _filter=null;_afterFilterClosed=null;
    notifyListeners();
    if(filter!=null)WidgetsBinding.instance.addPostFrameCallback((_) {
      filter.onClosed();filter.dispose();after?.call();
    });
  }
  @override
  void dispose() { _building?.removeListener(_buildingChanged); _filter?.onClosed(); _filter?.dispose(); sheet.dispose(); super.dispose(); }
}

class CitySheetScope extends InheritedWidget {
  const CitySheetScope({super.key, required this.coordinator, required this.layout,
    required this.active, required super.child});
  final CitySheetCoordinator coordinator;
  final SteriaSheetLayout layout;
  final bool active;
  static CitySheetScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CitySheetScope>();
  @override
  bool updateShouldNotify(CitySheetScope oldWidget) =>
      oldWidget.coordinator != coordinator || oldWidget.active != active ||
      oldWidget.layout.available != layout.available ||
      oldWidget.layout.compactEdge != layout.compactEdge ||
      oldWidget.layout.mediumEdge != layout.mediumEdge;
}

/// Tab pages and their scroll/camera state remain mounted under the shell
/// overlay. Only presentation of the single sheet/tab bar moves per frame.
class CitySheetShell extends StatefulWidget {
  const CitySheetShell({super.key, required this.body, required this.tabBar,
    required this.tabBottom, this.mapHome = false, this.onDetectCity});
  final VoidCallback? onDetectCity;
  final Widget body, tabBar;
  final double tabBottom;
  final bool mapHome;
  @override
  State<CitySheetShell> createState() => _CitySheetShellState();
}

class _CitySheetShellState extends State<CitySheetShell> {
  final _coordinator = CitySheetCoordinator();
  @override
  void initState() {
    super.initState();
    _coordinator.addListener(_changed);
  }
  @override
  void dispose() {
    _coordinator.removeListener(_changed);
    _coordinator.dispose();
    super.dispose();
  }
  void _changed() { if (mounted) setState(() {}); }

  void _choose(City city) {
    final cubit = context.read<CityCubit>();
    if (!_coordinator.beginSelection()) return;
    _coordinator.dismiss();
    if (cubit.isClosed || !cubit.enabled || city.id == cubit.state.id ||
        !cubit.cities.any((item) => item.id == city.id)) return;
    context.read<HouseBloc>().add(const ResetHouseSearch());
    unawaited(cubit.choose(city));
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<CityCubit>();
    final destination = widget.mapHome
        ? SteriaDestination.map
        : context.watch<NavigatorBloc>().state;
    final safe = MediaQuery.paddingOf(context);
    final font = MediaQuery.textScalerOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      // A browser tab has no status bar: keep a strip of the page visible
      // above the full sheet, it shows the sheet's edge and closes it.
      final available = math.max(0.0, constraints.maxHeight - math.max(safe.top, 16.0));
      // The handle and every city chip retain their actual 44pt hit target.
      final compact = 44.0 + math.max(44.0, font.scale(15) * 1.4 + 20) + 10;
      final rowHeight = math.max(48.0, font.scale(16) * 1.4 + 20);
      final hasAccuracy = cubit.publicScope || cubit.cities.any((city) => city.buildingResearchEnabled == true);
      final narrow = cityAccuracyNeedsRows(context, math.min(640.0, constraints.maxWidth) - 48,
        mapHome: widget.mapHome);
      // Header's real hit area is 44pt, not its visual grabber height.
      // Budget all list padding and title gaps as well as measured row size.
      // Longer catalogues can still scroll or expand to the full sheet.
      final medium = 120 + (widget.onDetectCity == null ? 0 : rowHeight + 14) +
          (rowHeight + 1) * cubit.cities.length +
          (hasAccuracy ? (narrow ? 3 * rowHeight + 84 : 96) : 0);
      final layout = SteriaSheetLayout(available: available,
        mediumLimit: widget.mapHome ? .76 : .56,
        fullInset: mapSheetGutter, fullBottom: mapSheetGutter,
        compactHeight: compact, mediumHeight: medium,
        compactBottom: widget.tabBottom + 8, partialBottom: safe.bottom + 8);
      final building=_coordinator.building;
      final buildingActive=!_coordinator.active && destination==SteriaDestination.map && building?.active==true;
      final buildingLayout=building==null?null:mapBuildingSheetLayout(context,available:constraints.maxHeight,
        compactBottom:widget.tabBottom+8,partialBottom:safe.bottom,ambiguous:building.ambiguous);
      if(building!=null)building.layout=buildingLayout;
      final filter=_coordinator.filter;
      final filterLayout=filter==null?null:mapFilterSheetLayout(context,filter.value,available:available,tabBottom:widget.tabBottom,safeBottom:safe.bottom);
      final sharedLayout=filterLayout??layout;
      final activeLayout=buildingActive?buildingLayout!:sharedLayout;
      final activeExtent=buildingActive?building!.sheet.height:_coordinator.sheet.height;
      return CitySheetScope(coordinator: _coordinator, layout: sharedLayout,
        active: _coordinator.active,
        child: BlocListener<NavigatorBloc, int>(listener: (_, _) {
          if (!widget.mapHome) _coordinator.dismissAll();
        },
          child: BlocListener<CityCubit, City>(listener: (_, current) {
            if (!cubit.showControls || (_coordinator.filter!=null&&_coordinator.filter!.cityId!=current.id)) _coordinator.dismissAll();
          }, child: PopScope(
            canPop: !_coordinator.active&&!buildingActive,
            onPopInvokedWithResult: (didPop, _) { if (!didPop) _coordinator.back(); },
            child: Focus(canRequestFocus: false, skipTraversal: true,
              onKeyEvent: (_, event) {
                if ((_coordinator.active||buildingActive) && event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.escape) {
                  _coordinator.back();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Stack(children: [
              Positioned.fill(child: ValueListenableBuilder<double>(
                valueListenable: activeExtent,
                child: widget.body,
                builder: (context, extent, body) {
                  final inactive = (_coordinator.active||buildingActive) &&
                    (destination != SteriaDestination.map || activeLayout.fullProgress(extent) >= .99);
                  return ExcludeSemantics(excluding: inactive,
                    child: ExcludeFocus(excluding: inactive,
                      child: IgnorePointer(ignoring: inactive, child: body)));
                },
              )),
              if (!widget.mapHome) ValueListenableBuilder<double>(valueListenable: activeExtent,
                child: widget.tabBar,
                builder: (context, extent, tabBar) {
                  final visibility = _coordinator.active||buildingActive ? activeLayout.tabVisibility(extent) : 1.0;
                  return Align(alignment: Alignment.bottomCenter,
                    child: ExcludeSemantics(excluding: visibility < .999,
                      child: ExcludeFocus(excluding: visibility < .999,
                        child: IgnorePointer(ignoring: visibility < .999,
                          child: Opacity(opacity: visibility,
                            child: Transform.translate(
                              offset: Offset(0, (1-visibility)*widget.tabBottom), child: tabBar,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              if(buildingActive)...[
                Positioned.fill(child:ValueListenableBuilder<double>(valueListenable:building!.sheet.height,
                  builder:(context,extent,_) {
                    final opacity=buildingLayout!.fullProgress(extent);
                    return IgnorePointer(ignoring:opacity<.99,child:GestureDetector(
                      behavior:HitTestBehavior.opaque,excludeFromSemantics:true,
                      onTapUp:(_)=>building!.back(),child:ColoredBox(color:Colors.black.withValues(alpha:opacity*.30))));
                  })),
                Positioned.fill(child:MapBuildingSheetHost(session:building!,layout:buildingLayout!)),
              ],
              if (_coordinator.active) ...[
                if (destination != SteriaDestination.map)
                  Positioned.fill(child: GestureDetector(
                    behavior: HitTestBehavior.opaque, excludeFromSemantics: true,
                    onTapUp: (details) => _coordinator.outsideTap(details.globalPosition), child: const SizedBox.expand())),
                Positioned.fill(child: ValueListenableBuilder<double>(
                  valueListenable: _coordinator.sheet.height,
                  builder: (context, extent, _) {
                    final opacity = sharedLayout.fullProgress(extent);
                    return IgnorePointer(ignoring: opacity < .99,
                      child: GestureDetector(behavior: HitTestBehavior.opaque,
                        onTapUp: (details) => _coordinator.outsideTap(details.globalPosition), excludeFromSemantics: true,
                        child: ColoredBox(color: Colors.black.withValues(alpha: opacity*.30))));
                  })),
                if(filter!=null) Positioned.fill(child: SteriaSheetHost(
                  key: const ValueKey('map-filter-sheet-host'), controller: _coordinator.sheet,
                  layout: sharedLayout, maxHeight: available, cityMockup: true,
                  closeLabel:'Закрыть фильтры',expandLabel:'Развернуть фильтры',collapseLabel:'Свернуть фильтры',
                  onDismissed: _coordinator.settledClosed,
                  onSettled:(detent){if(detent==SteriaSheetDetent.closed)_coordinator.settledClosed();},
                  builder:(context,scroll)=>MapFilterSheetPanel(session:filter,scroll:scroll),
                )) else Positioned.fill(child: SteriaSheetHost(
                  key: const ValueKey('city-sheet-host'), controller: _coordinator.sheet,
                  layout: layout, maxHeight: available, cityMockup: true,
                  onDismissed: _coordinator.settledClosed,
                  onSettled: (detent) {
                    if (detent == SteriaSheetDetent.closed) _coordinator.settledClosed();
                  },
                  builder: (context, scroll) {
                    final content = CitySheetContent(
                      mapHome: widget.mapHome,
                      controller: _coordinator.sheet, layout: layout,
                      cities: cubit.cities, cubit: cubit, scroll: scroll, onChoose: _choose,
                    );
                    final detect = widget.onDetectCity;
                    if (detect == null) return content;
                    return MapGeoScope(detectCity: () {
                      if (!_coordinator.beginSelection()) return;
                      _coordinator.dismiss();
                      detect();
                    }, child: content);
                  },
                )),
              ],
            ]),
            ),
          )),
        ),
      );
    });
  }
}
