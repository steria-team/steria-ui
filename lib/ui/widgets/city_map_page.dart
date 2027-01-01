import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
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
import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/bloc/map/city_features.dart';

import 'map_basemap.dart';
import 'map_contour_layer.dart';
import 'map_style_visuals.dart';
import 'rounded_map_geometry.dart';
import 'map_hit_target.dart';
import 'steria_motion.dart';
import 'steria_sheet.dart';
import 'city_sheet_shell.dart';
import 'map_building_sheet.dart';
import 'map_building_read.dart';
import 'press_feedback.dart';

// CityCubit outlives either map tab and the Classic/Glass presentation.
// Listen even while the map is unmounted so a committed fact from Search
// cannot resurrect a stale exact record on return.
final _sessionReadCaches=Expando<_MapSessionReadCache>('map exact building JSON');
class _MapSessionReadCache {
  _MapSessionReadCache(CityCubit cities,this.account){
    var city=cities.state.id;
    var session=account?.state.session;
    _city=cities.stream.listen((next){if(next.id!=city){city=next.id;cache.reset();}},onDone:dispose);
    _facts=cities.committedBuildingFacts.listen((event)=>cache.invalidate(event.city,event.id,event.revision));
    _account=account?.stream.listen((next){if(next.session!=session){session=next.session;cache.reset();}});
  }
  final AccountCubit? account;
  final cache=MapBuildingReadCache();
  late final StreamSubscription<City> _city;
  late final StreamSubscription<({String city,String id,String revision})> _facts;
  StreamSubscription<AccountState>? _account;
  void dispose(){_city.cancel();_facts.cancel();_account?.cancel();cache.reset();}
}
MapBuildingReadCache _sessionCache(CityCubit cities,AccountCubit? account){
  final existing=_sessionReadCaches[cities];
  if(existing!=null&&identical(existing.account,account))return existing.cache;
  existing?.dispose();
  final created=_MapSessionReadCache(cities,account);
  _sessionReadCaches[cities]=created;return created.cache;
}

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

class _CityMapPageState extends State<CityMapPage> with SingleTickerProviderStateMixin {
  final _controller = MapController();
  final _roundedGeometry = RoundedMapGeometry();
  BasemapSnapshot? _basemapSnapshot;
  void _onBasemapSnapshot(BasemapSnapshot value) {
    if (mounted && _basemapSnapshot != value) setState(() => _basemapSnapshot = value);
  }
  final _repository = CityFeatureRepository();
  final _cache = <String, FeaturePage>{};
  late final CityCubit _cities;
  Timer? _debounce;
  Timer? _factDebounce;
  StreamSubscription<({String city, String id, String revision})>? _factChanges;
  StreamSubscription<AccountState>? _accountChanges;
  String? _readSession;
  final _pendingFactIds = <String>{};
  int? _activeGeneration;
  bool _mapReady = false;
  int _generation = 0;
  String? _wanted;
  FeaturePage? _page;
  final _status = ValueNotifier(_MapLoadStatus.ready);
  bool _showing = false;
  final _legacySheet = SteriaSheetController();
  late final MapBuildingReadCache _sharedReadCache;
  late final MapBuildingSheetSession _building=MapBuildingSheetSession(
    read:_repository.detail,cache:_sharedReadCache,onClose:_clearSelection,onChoose:_chooseBuildingInside,onRestore:_restoreBuildingHighlight,
    onPartialSettled:(){if(mounted&&_selected!=null)_revealSelection(_selected!,_selectionAnchor);});
  SteriaSheetController get _sheet=>_citySheet==null?_legacySheet:_building.sheet;
  LatLng? _selectionAnchor;
  final _selectionFeatures=<String,CityFeature>{};

  CitySheetCoordinator? _citySheet;
  final _mapLayoutKey = GlobalKey();
  final _statusPaneKey = GlobalKey();
  final _creditsPaneKey = GlobalKey();
  double _creditsHeight = 0;

  void _measureCredits() {
    if (!mounted) return;
    final pane = _creditsPaneKey.currentContext?.findRenderObject();
    if (pane is RenderBox && pane.hasSize && pane.size.height != _creditsHeight) {
      setState(() => _creditsHeight = pane.size.height);
    }
  }
  /// On a low screen the risen sheet leaves no room between the attribution and
  /// the panel above: a secondary control hides there instead of overlapping.
  Widget _whereRoom(double fromBottom, Widget child) {
    final pane = _statusPaneKey.currentContext?.findRenderObject();
    final map = _mapLayoutKey.currentContext?.findRenderObject();
    final shown = _citySheet == null || !_citySheet!.active && !_building.active || pane is! RenderBox || !pane.hasSize ||
        map is! RenderBox || !map.hasSize ||
        map.size.height - fromBottom - SteriaMotion.minimumTarget - 4 >=
            pane.localToGlobal(Offset(0, pane.size.height), ancestor: map).dy;
    return Visibility(visible: shown, maintainState: true, maintainAnimation: true,
      maintainSize: true, child: child);
  }
  CityFeature? _selected;
  List<CityFeature> _ambiguous = const [];
  int _selectionGeneration = 0;
  bool _opening = false;
  String? _previewError;
  Size _viewport = Size.zero;
  double _sheetBottom = 0;
  double get _sheetHeight => math.max(0.0, _viewport.height - _sheetBottom - MediaQuery.paddingOf(context).top - 12);
  double get _sheetWidth => math.min(640.0, _viewport.width);
  late final _cameraMotion = AnimationController(vsync: this, duration: const Duration(milliseconds: 300))
    ..addListener(_cameraTick)
    ..addStatusListener((status) { if (status == AnimationStatus.completed) _cameraFinished(); });
  bool _cameraMoving = false, _selectionCamera = false;
  LatLng? _cameraFrom, _cameraTo;
  double _zoomFrom = 0, _zoomTo = 0;
  double? _zoomTarget;
  final _mapPointers = <int>{};
  Offset? _pointerOffset;
  int _pointerRevision = 0;
  bool _mapTapEligible = false;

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
    if (_selected case final selected? when !value.includes(selected)) _dismissSelection();
    if (_ambiguous.isNotEmpty) _dismissSelection();
  }

  @override
  void initState() {
    super.initState();
    _cities = context.read<CityCubit>();
    _filter = _MapInfoFilter.values.asNameMap()[_cities.mapFilter(widget.city.id)] ?? _MapInfoFilter.all;
    _factChanges = _cities.committedBuildingFacts.listen(_onCommittedFacts);
    final account=context.read<AccountCubit?>();_readSession=account?.state.session;
    _sharedReadCache=_sessionCache(_cities,account);
    _accountChanges=account?.stream.listen((next){
      if(!mounted||next.session==_readSession)return;
      _readSession=next.session;
      if(_citySheet!=null)_building.forceClose();else _dismissSelection();
      _building.read.resetScope();
    });
  }

  // Only a real committed revision on an exact building invalidates a cached
  // viewport that included it. Ordinary navigation and filter changes do not.
  void _onCommittedFacts(({String city, String id, String revision}) event) {
    if (!mounted || event.city != widget.city.id) return;
    _building.read.invalidate(event.city,event.id,event.revision);
    _cache.removeWhere((key, page) => key.startsWith('${event.city}|') &&
        page.features.any((it) => it.id == event.id));
    if (_activeGeneration != null || _allFeatures.any((it) => it.id == event.id)) {
      _pendingFactIds.add(event.id);
      _scheduleFactRefresh();
    }
  }

  void _scheduleFactRefresh() {
    _factDebounce?.cancel();
    if (!_mapReady || _pendingFactIds.isEmpty || _cameraMoving || _mapPointers.isNotEmpty) return;
    _factDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || _activeGeneration != null || _debounce?.isActive == true || _cameraMoving || _mapPointers.isNotEmpty) return;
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
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = CitySheetScope.maybeOf(context);
    if (_citySheet != scope?.coordinator) {
      _citySheet?.unregisterMapPreview(_dismissSelection);
      _citySheet?.unregisterBuilding(_building);
      _citySheet = scope?.coordinator;
      _citySheet?.registerMapPreview(_dismissSelection);
      _citySheet?.registerBuilding(_building);
    }
  }

  @override
  void didUpdateWidget(covariant CityMapPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.city.id != widget.city.id) {
      _filter = _MapInfoFilter.all;
      if(_citySheet!=null)_building.forceClose();else _dismissSelection();
      _building.read.resetScope();
      _stopCamera();
      _debounce?.cancel();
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
    _citySheet?.unregisterMapPreview(_dismissSelection);
    _citySheet?.unregisterBuilding(_building);
    _debounce?.cancel();
    _factDebounce?.cancel();
    _factChanges?.cancel();_accountChanges?.cancel();
    _cameraMotion.dispose();
    _legacySheet.dispose();
    _building.dispose();
    _status.dispose();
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
    if (!_mapReady || _cameraMoving || _mapPointers.isNotEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  void _rememberCamera() {
    if (!_mapReady || !mounted) return;
    final camera = _controller.camera;
    _cities.rememberMapPosition(widget.city.id, camera.center.latitude, camera.center.longitude, camera.zoom);
  }
  void _cameraTick() {
    if (!_cameraMoving || _cameraFrom == null || _cameraTo == null) return;
    final t = SteriaMotion.curve.transform(_cameraMotion.value);
    final from = _cameraFrom!, to = _cameraTo!;
    final center = LatLng(from.latitude + (to.latitude-from.latitude)*t,
        from.longitude + (to.longitude-from.longitude)*t);
    _controller.move(center, _zoomFrom + (_zoomTo-_zoomFrom)*t);
  }
  void _cameraFinished() {
    _cameraMoving = false;
    _selectionCamera = false;
    _zoomTarget = null;
    _rememberCamera();
    _schedule();
  }
  void _stopCamera() {
    if (!_cameraMoving) return;
    _cameraMoving = false;
    _selectionCamera = false;
    _cameraMotion.stop();
    _zoomTarget = null;
    _rememberCamera();
  }
  void _invalidateMovingRead() {
    if (_activeGeneration == null) return;
    _generation++;
    _activeGeneration = null;
    _wanted = null;
  }
  void _animateCamera(LatLng center, double zoom, {bool zoomStep = false, bool selectionPan = false}) {
    if (!_mapReady || !mounted) return;
    final camera = _controller.camera;
    final targetZoom = zoom.clamp(10.0, 19.0).toDouble();
    if (camera.center == center && camera.zoom == targetZoom && !_cameraMoving) return;
    _stopCamera();
    _invalidateMovingRead();
    _debounce?.cancel();
    _factDebounce?.cancel();
    _selectionCamera = selectionPan;
    if (SteriaMotion.reduced(context)) {
      _cameraMoving = true;
      _controller.move(center, targetZoom);
      _cameraFinished();
      return;
    }
    _cameraFrom = camera.center;
    _cameraTo = center;
    _zoomFrom = camera.zoom;
    _zoomTo = targetZoom;
    _zoomTarget = zoomStep ? targetZoom : null;
    _cameraMoving = true;
    _cameraMotion.forward(from: 0);
  }
  void _zoomBy(int delta) {
    if (!_mapReady) return;
    final camera = _controller.camera;
    _animateCamera(camera.center, (_zoomTarget ?? camera.zoom) + delta, zoomStep: true);
  }
  void _mapDown(PointerDownEvent event) {
    _mapTapEligible = _mapPointers.isEmpty;
    _pointerRevision++;
    _pointerOffset = event.localPosition;
    _mapPointers.add(event.pointer);
    _stopCamera();
    _debounce?.cancel();
  }
  void _mapUp(PointerEvent event) {
    _mapPointers.remove(event.pointer);
    final revision = _pointerRevision;
    _pointerOffset = event.localPosition;
    // Keep the exact pointer location only for this tap's marker callback.
    scheduleMicrotask(() { if (_pointerRevision == revision) _pointerOffset = null; });
    _schedule();
  }
  void _markerTap(CityFeature marker) {
    if (_citySheet?.active == true) { _citySheet!.dismiss(); return; }
    final tap = _pointerOffset;
    if (tap == null) { _select(marker.id); return; } // keyboard/accessibility
    if (!_mapTapEligible || _mapPointers.length > 1) return;
    _mapTapEligible = false;
    final camera = _controller.camera;
    final nearest = nearestMapTargets(tap, _features.where((feature) => feature.point != null),
        (feature) => camera.latLngToScreenOffset(feature.point!));
    if (nearest.length > 1) { _chooseAmbiguous(nearest); return; }
    _select(nearest.isEmpty ? marker.id : nearest.single.id);
  }

  Future<void> _load({bool retry = false}) async {
    if (!mounted || !_mapReady || _cameraMoving || _mapPointers.isNotEmpty) return;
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
      if (_wanted == null && _page == null) return;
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

  bool _validSelection(CityFeature feature) => mounted && _cities.enabled &&
      _cities.state.id == widget.city.id && CityIdentity.acceptsFeature(widget.city.id, feature.id);

  void _select(String id, {CityFeature? snapshot, String? snapshotCity, LatLng? anchor,bool internal=false}) {
    if (_showing || !mounted || ModalRoute.of(context)?.isCurrent == false) return;
    if (snapshot != null && (snapshotCity != widget.city.id || snapshot.id != id)) return;
    final feature = snapshot ?? _features.where((it) => it.id == id).firstOrNull;
    if (feature == null || !_validSelection(feature)) return;
    if (_selectionCamera) { _stopCamera(); _schedule(); }
    _selectionGeneration++;
    setState(() {
      _selected = feature;
      _ambiguous = const [];
      _opening = false;
      _previewError = null;
    });
    _selectionAnchor=anchor;
    if(_citySheet!=null){
      final settled=_sheet.detent!=SteriaSheetDetent.closed &&
        _building.layout!=null && (_sheet.heightFraction-_building.layout!.fraction(_sheet.detent)).abs()<.001;
      _selectionFeatures[feature.id]=feature;
      _building.select(_seed(feature),internal:internal);
      if(settled && _sheet.detent!=SteriaSheetDetent.full)WidgetsBinding.instance.addPostFrameCallback((_) {
        if(mounted&&_selected?.id==feature.id)_revealSelection(feature,anchor);
      });
    }else{
      if (_sheet.detent == SteriaSheetDetent.closed) _sheet.showHalf();
      _revealSelection(feature, anchor);
    }
  }

  void _chooseAmbiguous(List<CityFeature> features) {
    if (_showing || !mounted || ModalRoute.of(context)?.isCurrent == false) return;
    final valid = features.where(_validSelection).toList(growable: false);
    if (valid.length <= 1) {
      if (valid.isNotEmpty) _select(valid.single.id);
      return;
    }
    if (_selectionCamera) { _stopCamera(); _schedule(); }
    _selectionGeneration++;
    setState(() {
      _selected = null;
      _ambiguous = valid;
      _opening = false;
      _previewError = null;
    });
    if(_citySheet!=null)_building.showChoices(valid.map(_seed).toList(growable:false));
    else if (_sheet.detent == SteriaSheetDetent.closed) _sheet.showHalf();
  }

  HouseData _seed(CityFeature feature){
    final point=_anchor(feature);
    return HouseData(name:feature.name,address:feature.address,cityId:widget.city.id,
      featureId:feature.id,districtId:feature.districtId,lat:point?.latitude,lon:point?.longitude);
  }
  CityFeature? _featureForHouse(HouseData house){
    if(house.cityId!=widget.city.id)return null;
    final exact=house.featureId;
    if(exact==null && (house.cityId!='spb'||BuildingShareTarget.forHouse(house)==null))return null;
    if(exact!=null&&!CityIdentity.acceptsFeature(widget.city.id,exact))return null;
    final key=exact??'sheet-legacy-${house.legacyId}';
    final known=_selectionFeatures[key]??_allFeatures.where((item)=>item.id==exact).firstOrNull??
      _ambiguous.where((item)=>item.id==exact).firstOrNull;
    if(known!=null)return known;
    // For a legacy architectural list record with no contour ID, keep an
    // explicitly exact point only if supplied; never infer another OSM ID.
    final point=house.lat!=null&&house.lon!=null?LatLng(house.lat!,house.lon!):null;
    return CityFeature(id:key,name:house.name,address:house.fullAddress,districtId:house.districtId,
      source:'',hasInfo:false,rings:const [],point:point);
  }
  void _chooseBuildingInside(HouseData house,{required bool internal}){
    if(!mounted)return;
    final target=_featureForHouse(house);
    if(target==null)return;
    if(house.featureId==null){
      _selectionFeatures[target.id]=target;
      setState((){_selected=target;_ambiguous=const [];});
      _building.select(house,internal:internal);return;
    }
    _select(target.id,snapshot:target,snapshotCity:widget.city.id,internal:internal);
  }
  void _restoreBuildingHighlight(HouseData house){
    if(!mounted)return;
    final target=_featureForHouse(house);
    if(target!=null)setState((){_selected=target;_ambiguous=const [];});
  }

  static LatLng? _anchor(CityFeature feature) {
    if (feature.point != null) return feature.point;
    if (feature.rings.isEmpty) return null;
    final points = feature.rings.first.first;
    return LatLng(points.map((p) => p.latitude).reduce((a,b) => a+b) / points.length,
        points.map((p) => p.longitude).reduce((a,b) => a+b) / points.length);
  }
  void _revealSelection(CityFeature feature, LatLng? anchor) {
    if (!_mapReady || _viewport.isEmpty || _sheet.detent == SteriaSheetDetent.full) return;
    final point = anchor ?? _anchor(feature);
    if (point == null) return;
    final camera = _controller.camera;
    final screen = camera.latLngToScreenOffset(point);
    final buildingLayout=_citySheet==null?null:_building.layout;
    final reserved=widget.embedded&&Theme.of(context).extension<GlassColors>()==null?100.0:0.0;
    final occupied=buildingLayout==null?_sheetBottom+_sheetHeight*.5:
      math.max(0.0,buildingLayout.available*buildingLayout.fraction(_sheet.detent)-reserved);
    final sheetTop=_viewport.height-occupied;
    final left=(_viewport.width-_sheetWidth)/2;
    final sheet=Rect.fromLTWH(left,sheetTop,_sheetWidth,occupied);
    final pane = _statusPaneKey.currentContext?.findRenderObject();
    final map = _mapLayoutKey.currentContext?.findRenderObject();
    Rect? topControls;
    if (pane is RenderBox && map is RenderBox && pane.hasSize) {
      topControls = map.globalToLocal(pane.localToGlobal(Offset.zero)) & pane.size;
    }
    final visible = mapPreviewVisibleTarget(viewport: _viewport, sheet: sheet,
      target: screen, topControls: topControls, clearance: widget.city.id == 'samui' ? 145 : 120);
    if (visible == null) return;
    final center = camera.screenOffsetToLatLng(_viewport.center(Offset.zero) + screen - visible);
    _animateCamera(center, camera.zoom, selectionPan: true);
  }

  void _clearSelection() {
    if (_selectionCamera) { _stopCamera(); _schedule(); }
    _selectionGeneration++;
    _selectionFeatures.clear();
    if (!mounted || (_selected == null && _ambiguous.isEmpty && !_opening)) return;
    setState(() {
      _selected = null;
      _ambiguous = const [];
      _opening = false;
      _previewError = null;
    });
  }
  void _dismissSelection(){
    if(_citySheet!=null){_building.dismiss();return;}
    _clearSelection();_sheet.dismiss();
  }

  Future<void> _openSelected() async {
    final feature = _selected;
    if (_opening || feature == null || !_validSelection(feature)) return;
    final city = widget.city.id;
    final generation = _selectionGeneration;
    final point = _anchor(feature);
    var house = HouseData(name: feature.displayTitle,
        address: feature.address, cityId: city, featureId: feature.id,
        districtId: feature.districtId,
        lat: point?.latitude, lon: point?.longitude);
    setState(() { _opening = true; _previewError = null; });
    try {
      // The Petersburg legacy ID is established by an exact detail GET only
      // after the deliberate Details action. Merely previewing never calls it.
      if (city == 'spb') {
        final detail = await _repository.detail(city, feature.id);
        if (detail.json['city'] != city || detail.json['id'] != feature.id) {
          throw const FormatException('mismatched feature identity');
        }
        if (detail.house case final known?) house = known;
      }
      if (!mounted || generation != _selectionGeneration || !_validSelection(feature)) return;
      _dismissSelection();
      widget.onOpen(house);
    } catch (_) {
      if (!mounted || generation != _selectionGeneration) return;
      setState(() { _opening = false; _previewError = 'Не удалось прочитать карточку. Повторите открытие.'; });
    }
  }

  Future<void> _openLoadedObjects() async {
    if (_citySheet?.active == true) { _citySheet!.dismiss(); return; }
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
    // A root building panel must disappear before the separate map-list
    // overlay opens; do not leave two panels or a stalled closing host.
    if(_citySheet!=null)_building.forceClose();else _dismissSelection();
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
        _select(
          selected,
          snapshot: selectedFeature,
          snapshotCity: snapshotCity,
        );
      }
    }
  }

  // TapUpDetails is an actual pointer event, never a semantic action with
  // a stale/null polygon hit. The map projection belongs to this frame.
  void _tapContour(TapUpDetails details) {
    if (!_mapReady || !_mapTapEligible || _mapPointers.length > 1) return;
    _mapTapEligible = false;
    final box = _mapLayoutKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final point = box.globalToLocal(details.globalPosition);
    if (!(Offset.zero & box.size).contains(point)) return;
    _tapMap(_controller.camera.screenOffsetToLatLng(point));
  }

  /// Prefer the smallest containing outline, excluding holes.
  void _tapMap(LatLng point) {
    if (_citySheet?.active == true) { _citySheet!.dismiss(); return; }
    if (_showing) return;
    final best = <CityFeature>[];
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
        final value = area.abs();
        if (value < smallest - 1e-14) {
          smallest = value;
          best..clear()..add(feature);
        } else if ((value - smallest).abs() <= 1e-14 && !best.contains(feature)) {
          best.add(feature);
        }
      }
    }
    if (best.length > 1) _chooseAmbiguous(best);
    else if (best.isNotEmpty) _select(best.single.id, anchor: point);
    // The preview has no cross: an empty place on the map closes it.
    else _dismissSelection();
  }

  Object? _drawingKey;
  ({List<Polygon<String>> polygons, List<Marker> markers}) _drawing = (polygons: const [], markers: const []);

  /// Outlines and markers, rebuilt only when what they show has changed. The
  /// page itself is built anew also for a sheet, a credit line or a status.
  ({List<Polygon<String>> polygons, List<Marker> markers}) _drawingFor(
    CityFeature? selected, SteriaMapStyle style, bool dark, bool rounded,
  ) {
    final key = (_page, _filter, selected, style, dark, rounded);
    if (key == _drawingKey) return _drawing;
    _drawingKey = key;
    MapCategoryPaint look(CityFeature feature) =>
        mapCategoryStyle(style, feature.hasMeaningfulInfo, dark);
    // The selected exact object draws last, over its neighbours.
    final features = [
      for (final feature in _features) if (feature.id != selected?.id) feature,
      if (selected != null && _filter.includes(selected)) selected,
    ];
    return _drawing = (
      polygons: [
      for (final feature in features)
        for (final part in rounded ? _roundedGeometry.forDisplay(feature.rings) : feature.rings)
          Polygon<String>(
            points: part.first,
            holePointsList: part.skip(1).toList(),
            color: look(feature).color
                .withValues(alpha: feature.id == selected?.id
                    ? math.min(.85, look(feature).fill + .33)
                    : look(feature).fill),
            borderColor: look(feature).color,
            borderStrokeWidth: look(feature).stroke + (feature.id == selected?.id ? 2.8 : 0),
            hitValue: feature.id,
          ),
    ],
      markers: [
      for (final feature in features)
        if (feature.point case final point?)
          Marker(
            point: point,
            width: 44,
            height: 44,
            child: IconButton(
              key: ValueKey('feature-${feature.id}'),
              tooltip: '${feature.displayTitle} · ${_infoLabel(feature)}${feature.id == selected?.id ? ' · Выбрано' : ''}',
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              style: IconButton.styleFrom(
                minimumSize: const Size(44,44),
                backgroundColor: feature.id == selected?.id ? look(feature).color.withValues(alpha:.28) : null,
                side: feature.id == selected?.id ? BorderSide(color:look(feature).color,width:2) : null,
              ),
              icon: Icon(
                look(feature).icon,
                color: look(feature).color,
              ),
              onPressed: () => _markerTap(feature),
            ),
          ),
    ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final city = widget.city;
    final citySheet = CitySheetScope.maybeOf(context);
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
    final mapStyle = context.watch<AppearanceCubit?>()?.state.mapStyle ?? SteriaMapStyle.osm;
    final vectorReady = basemapReady(_basemapSnapshot, mapStyle, dark);
    final mapFailed = basemapFailed(_basemapSnapshot, mapStyle, dark);
    final effectiveMapStyle = vectorReady ? mapStyle : SteriaMapStyle.osm;
    // At narrow widths keep the map canvas usable with enlarged text.
    final compactControls = size.width < 380;
    final visibleFeatures = _features;
    final selected = _selected;
    final drawing = _drawingFor(selected, effectiveMapStyle, dark, vectorReady);
    final hasUnknownInfo = _allFeatures.any((it) => it.hasMeaningfulInfo == null);
    final bottom = widget.embedded && glassColors != null
        ? math.max(
                MediaQuery.paddingOf(context).bottom,
                GlassTabBar.margin.bottom,
              ) +
              GlassTabBar.height +
              8
        : MediaQuery.paddingOf(context).bottom;
    final sheetExtent = Listenable.merge([
      _sheet.height,
      if (citySheet != null) citySheet.coordinator.sheet.height,
    ]);
    double cityOffset() {
      if (citySheet?.active != true) return 0;
      final scope = citySheet!;
      final layout = scope.layout;
      // The controls rise with the sheet up to its middle position. A full
      // sheet covers the map, they must not run up into the panel above.
      final extent = math.min(scope.coordinator.sheet.heightFraction,
          layout.fraction(SteriaSheetDetent.medium));
      final occupied = extent * layout.available -
          layout.tabVisibility(extent) * steriaCapsuleGripSlop / 2;
      final reserved = widget.embedded && glassColors == null ? 100.0 : bottom;
      return math.max(0.0, occupied - reserved);
    }
    double buildingOffset(){
      final buildingLayout=_citySheet==null?null:_building.layout;
      if(buildingLayout==null)return _sheetHeight*math.min(.5,_sheet.heightFraction);
      final limited=math.min(_sheet.heightFraction,buildingLayout.fraction(SteriaSheetDetent.medium));
      final reserved=widget.embedded&&glassColors==null?100.0:bottom;
      return math.max(0.0,limited*buildingLayout.available-reserved);
    }
    double bottomOffset()=>math.max(buildingOffset(),cityOffset());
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
      child: PopScope(
        canPop: _citySheet!=null||(_selected == null && _ambiguous.isEmpty),
        onPopInvokedWithResult: (didPop, _) { if (!didPop && _citySheet==null) _dismissSelection(); },
        // Escape closes the preview wherever the focus is on this page.
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: (_, event) {
            if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.escape ||
                (_selected == null && _ambiguous.isEmpty)) return KeyEventResult.ignored;
            if(_citySheet!=null)return KeyEventResult.ignored;
            _dismissSelection();
            return KeyEventResult.handled;
          },
          child: Scaffold(
        appBar: glassColors == null && !widget.embedded
            ? AppBar(title: Text(city.name))
            : null,
        body: LayoutBuilder(builder: (context, constraints) {
          final nextViewport = constraints.biggest;
          if (_citySheet==null && _viewport != nextViewport && _selected != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) { if (_selected case final current?) _revealSelection(current, null); }
            });
          }
          _viewport = nextViewport;
          _sheetBottom = bottom;
          // A vector credit Wrap can occupy several rows in NYC, on a
          // narrow screen or at larger text sizes. Reserve its measured
          // height, preserving legacy OSM offsets and sheet movement.
          WidgetsBinding.instance.addPostFrameCallback((_) => _measureCredits());
          final creditClearance = vectorReady || compactControls && _selected!=null ? _creditsHeight + 14 : 0.0;
          // A tall full-width status panel at 320pt/large text can cover
          // the upper raised vertical zoom target. Keep the controls on one
          // row for narrow partial building sheets, independently of style.
          bool narrowBuildingZoom()=>_citySheet!=null && buildingOffset()>0 &&
            (constraints.maxWidth<360 || constraints.maxWidth<420 &&
              MediaQuery.textScalerOf(context).scale(16)>19);
          Widget zoomControls(bool horizontal)=>_MapPane(child:Flex(
            direction:horizontal?Axis.horizontal:Axis.vertical,
            mainAxisSize:MainAxisSize.min,children:[
              IconButton(key:const ValueKey('map-zoom-in'),tooltip:'Приблизить карту',
                onPressed:()=>_zoomBy(1),icon:const Icon(CupertinoIcons.plus)),
              IconButton(key:const ValueKey('map-zoom-out'),tooltip:'Отдалить карту',
                onPressed:()=>_zoomBy(-1),icon:const Icon(CupertinoIcons.minus)),
            ]));
          final verticalZoom=zoomControls(false),horizontalZoom=zoomControls(true);

          return Stack(
          children: [
            Listener(
              key: _mapLayoutKey,
              behavior: HitTestBehavior.translucent,
              onPointerDown: _mapDown,
              onPointerUp: _mapUp,
              onPointerCancel: (event) {
                _mapPointers.remove(event.pointer);
                _mapTapEligible = false;
                _pointerOffset = null;
                _schedule();
              },
              onPointerSignal: (_) { _stopCamera(); _debounce?.cancel(); },
              // flutter_map's internal positioned tap recognizer exposes an
              // anonymous, full-screen semantic button with no real target.
              // Keep its coordinate canvas visual/physical only. All exact
              // loaded outlines AND point markers are available by name and
              // address via the separate accessible object-list control.
              child: ExcludeSemantics(
                key: const ValueKey('map-coordinate-canvas'),
                child: FlutterMap(
              mapController: _controller,
              options: MapOptions(
                initialCenter: initial.$1,
                initialZoom: initial.$2,
                // No grey flash before the first tiles of a style arrive.
                backgroundColor: mapSwatch(mapStyle, dark && (glassColors != null || mapStyle != SteriaMapStyle.osm)).land,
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
                onPositionChanged: (camera, _) {
                  if (!_cameraMoving) {
                    _invalidateMovingRead();
                    _cities.rememberMapPosition(city.id, camera.center.latitude, camera.center.longitude, camera.zoom);
                    _schedule();
                  }
                },
              ),
              children: [
                MapBasemap(
                  style: mapStyle, dark: dark, legacyDark: glassColors != null && dark,
                  onSnapshot: _onBasemapSnapshot,
                ),
                // One pointer-aware recognizer for the contour canvas.
                // Exclude the full-canvas semantic button: a semantic tap has
                // no trustworthy screen coordinate. Accessible named markers
                // and the loaded-object list remain the keyboard paths.
                GestureDetector(
                  key: const ValueKey('map-contour-tap'),
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.opaque,
                  onTapUp: _tapContour,
                  child: IgnorePointer(
                    child: MapContourLayer(
                      polygons: drawing.polygons,
                    ),
                  ),
                ),
                MarkerLayer(
                  markers: drawing.markers,
                ),
              ],
            ),)),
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
            AnimatedBuilder(animation: sheetExtent, builder: (context, _) => Positioned(
              right: right + 12,
              // Beside the attribution; on Samui above the row of districts.
              bottom: bottom + bottomOffset() + (compactWide || city.id != 'samui' ? 8.0
                  : math.max(130.0, creditClearance + (vectorReady ? 72 : 0))),
              child: compactWide || narrowBuildingZoom() ? horizontalZoom : verticalZoom)),
            if (city.metropolis)
              AnimatedBuilder(animation: sheetExtent, builder: (context, controls) => Positioned(
                left: left + 12,
                right: right + (narrowBuildingZoom()?112:68),
                bottom: bottom + bottomOffset() + math.max(city.id == 'nyc' ? 56.0 : 48.0, creditClearance),
                child: _whereRoom(bottom + bottomOffset() + math.max(city.id == 'nyc' ? 56.0 : 48.0, creditClearance), controls!),
              ), child: Align(
                  alignment: Alignment.centerLeft,
                  child: _MapPane(
                    child: TextButton(
                      key: const ValueKey('map-city-coverage'),
                      style: vectorReady ? TextButton.styleFrom(
                        minimumSize: const Size(44, 44),
                        visualDensity: VisualDensity.standard,
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ) : null,
                      onPressed: () => showSteriaSheet<void>(
                        context: context,
                        builder: (_) => SingleChildScrollView(
                          key: const ValueKey('map-city-coverage-scroll'),
                          child: CityAdditionalInformation(
                            cities: [city],
                            initiallyExpanded: true,
                          ),
                        ),
                      ),
                      child: const Text('Доп. информация'),
                    ),
                  ),
                ),
              ),
            if (city.id == 'samui')
              AnimatedBuilder(animation: sheetExtent, builder: (context, controls) => Positioned(
                bottom: bottom + bottomOffset() + math.max(58.0, creditClearance),
                left: left + 10,
                right: right + 10,
                child: _whereRoom(bottom + bottomOffset() + math.max(58.0, creditClearance), controls!),
              ), child: _MapPane(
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
                            onPressed: () => _animateCamera(area.$2, area.$3),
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
              child: Align(alignment: Alignment.topLeft, child: ConstrainedBox(
                key: const ValueKey('map-status-pane'),
                constraints: BoxConstraints(maxWidth: size.width >= 620 ? 520 : double.infinity),
                child: _MapPane(
                key: _statusPaneKey,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: ValueListenableBuilder<_MapLoadStatus>(
                    valueListenable: _status,
                    builder: (context, status, _) => Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if ((!compactControls && _selected == null) || status != _MapLoadStatus.ready || _page?.truncated == true || visibleFeatures.isEmpty)
                        Row(
                          children: [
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
                        if (mapFailed) const Padding(padding: EdgeInsets.only(bottom: 6), child: Text(mapStyleUnavailable)),
                        _MapInformationControls(
                          city: city.id,
                          selection: _filter,
                          onChanged: _changeFilter,
                          dark: dark,
                          style: effectiveMapStyle,
                          hasUnknown: hasUnknownInfo,compact:compactControls,
                          listAction: status == _MapLoadStatus.ready && visibleFeatures.isNotEmpty
                            ? SteriaPressable(
                              key: const ValueKey('map-loaded-objects'),
                              label: 'Объекты в этой области',
                              onTap: _openLoadedObjects,
                              scale: 1,
                              highlight: true,
                              child: ExcludeSemantics(child: compactControls
                                ? const Tooltip(
                                  message: 'Объекты в этой области',
                                  excludeFromSemantics: true,
                                  child: SizedBox(width: 48, height: 48,
                                    child: Icon(CupertinoIcons.list_bullet, size: 22)),
                                )
                                : Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                                    Icon(CupertinoIcons.list_bullet, size: 18,
                                      color: Theme.of(context).colorScheme.primary),
                                    const SizedBox(width: 8),
                                    Flexible(child: Text('Объекты в этой области',
                                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                        color: Theme.of(context).colorScheme.primary))),
                                  ]),
                                )),
                            ) : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ))),
            ),
            if(citySheet==null) Positioned.fill(child: Offstage(offstage: citySheet?.active == true, child: Align(alignment: Alignment.bottomCenter,
              child: SizedBox(width: _sheetWidth, height: _viewport.height,
                child: SteriaSheetHost(
                  key: const ValueKey('map-feature-preview'),
                  controller: _sheet,
                  contentIdentity: _selected?.id ?? _ambiguous.map((f) => f.id).join("|"),
                  maxHeight: _sheetHeight,
                  bottomInset: _sheetBottom,
                  onDismissed: _clearSelection,
                  builder: (context, scroll) => ListView(
                    key: ValueKey('map-preview-content-${_selected?.id ?? "choices"}'),
                    controller: scroll,
                    physics: const ClampingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 72),
                    children: [
                      if (_selected case final feature?) ...[
                        Semantics(header: true, child: Text(feature.displayTitle, style: Theme.of(context).textTheme.titleLarge)),
                        if (feature.address.trim().isEmpty) const Text('Адрес неизвестен')
                        else if (feature.address.trim() != feature.displayTitle) Text(feature.address),
                        const SizedBox(height: 8),
                        FilledButton(key: const ValueKey('map-preview-details'), onPressed: _opening ? null : _openSelected,
                          child: Text(_opening ? 'Открываю…' : 'Подробнее')),
                        if (_previewError case final error?) Text(error),
                        if (feature.source.isNotEmpty) Text('Источник: ${feature.source}'),
                        Text(_infoLabel(feature)),
                      ] else if (_ambiguous.isNotEmpty) ...[
                        Text('Несколько объектов в этой точке', style: Theme.of(context).textTheme.titleLarge),
                        for (final feature in _ambiguous)
                          ListTile(key: ValueKey('map-choose-${feature.id}'),
                            title: Text(feature.displayTitle),
                            subtitle: Text([if (feature.address.trim().isNotEmpty && feature.address.trim() != feature.displayTitle) feature.address, feature.id].join(' · ')),
                            onTap: () => _select(feature.id, snapshot: feature, snapshotCity: city.id)),
                      ],
                    ],
                  ),
                ),
              ),
            ))),
            AnimatedBuilder(
              animation: sheetExtent,
              builder: (context, credits) => Positioned(
                bottom: bottom + 8 + bottomOffset(),
                left: left + 12,
                child: ConstrainedBox(
                  // Room for the zoom beside it, standing or lying.
                  constraints: BoxConstraints(maxWidth: math.max(0.0, constraints.maxWidth - left - right -
                      (compactWide || narrowBuildingZoom() ? 128 : 80))),
                  child: credits!),
              ),
              child: _MapPane(
                  key: _creditsPaneKey,
                child: Wrap(
                  children: [
                    if (_allFeatures.any(
                      (feature) =>
                          feature.source.contains('how-old-is-this.house'),
                    ))
                      TextButton(
                        key: const ValueKey('map-credit-dataset'),
                        onPressed: () => launchUrl(
                          Uri.parse('https://how-old-is-this.house/'),
                        ),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(44,44),
                          visualDensity: vectorReady ? VisualDensity.standard : null,
                          tapTargetSize: vectorReady ? MaterialTapTargetSize.padded : null,
                        ),
                        child: const Text('© how-old-is-this.house · ODbL'),
                      ),
                    if (city.id == 'nyc')
                      TextButton(
                        key: const ValueKey('map-credit-nyc'),
                        onPressed: () => launchUrl(NycSources.footprints),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          visualDensity: vectorReady ? VisualDensity.standard : null,
                          tapTargetSize: vectorReady ? MaterialTapTargetSize.padded : null,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          textStyle: const TextStyle(fontSize: 11),
                        ),
                        child: const Text('NYC Open Data · OTI / LPC'),
                      ),
                    if (vectorReady) ...[
                      TextButton(
                        key: const ValueKey('map-credit-openfreemap'),
                        onPressed: () => launchUrl(Uri.parse('https://openfreemap.org/')),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          visualDensity: VisualDensity.standard,
                          tapTargetSize: MaterialTapTargetSize.padded,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          textStyle: const TextStyle(fontSize: 11),
                        ),
                        child: const Text('OpenFreeMap'),
                      ),
                      TextButton(
                        key: const ValueKey('map-credit-openmaptiles'),
                        onPressed: () => launchUrl(Uri.parse('https://www.openmaptiles.org/')),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          visualDensity: VisualDensity.standard,
                          tapTargetSize: MaterialTapTargetSize.padded,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          textStyle: const TextStyle(fontSize: 11),
                        ),
                        child: const Text('© OpenMapTiles'),
                      ),
                    ],
                    KeyedSubtree(
                      key: ValueKey('map-credit-osm-mode-${city.id == 'nyc' || vectorReady}'),
                      child: TextButton(
                      key: const ValueKey('map-credit-osm'),
                      onPressed: () => launchUrl(
                        Uri.parse('https://www.openstreetmap.org/copyright'),
                      ),
                      style: city.id == 'nyc' || vectorReady
                          ? TextButton.styleFrom(
                              minimumSize: const Size(44, 44),
                              visualDensity: vectorReady ? VisualDensity.standard : null,
                              tapTargetSize: vectorReady ? MaterialTapTargetSize.padded : null,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              textStyle: const TextStyle(fontSize: 11),
                            )
                          : TextButton.styleFrom(minimumSize: const Size(44,44)),
                      child: const Text('© OpenStreetMap'),
                    )),
                  ],
                ),
              ),
            ),
          ],
        ); }),
      ))),
    );
  }
}

class _MapInformationControls extends StatelessWidget {
  const _MapInformationControls({
    required this.city, required this.selection, required this.onChanged,
    required this.dark, required this.style, required this.hasUnknown, this.listAction,this.compact=false,
  });
  final String city;
  final _MapInfoFilter selection;
  final ValueChanged<_MapInfoFilter> onChanged;
  final bool dark, hasUnknown,compact;
  final SteriaMapStyle style;
  final Widget? listAction;

  @override
  Widget build(BuildContext context) {
    Widget symbol(bool? info, String label) {
      final style = mapCategoryStyle(this.style, info, dark);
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
          if(compact)Text(label,style:Theme.of(context).textTheme.labelSmall,softWrap:false)
          else Flexible(child: Text(label, style: Theme.of(context).textTheme.labelSmall)),
        ],
      );
    }
    final controls=<Widget>[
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
              if(compact)Text(selection.label(city),style:Theme.of(context).textTheme.labelLarge,softWrap:false)
              else Flexible(child: Text(selection.label(city),
                style: Theme.of(context).textTheme.labelLarge)),
              const Icon(Icons.arrow_drop_down),
            ]),
          ),
        ),
        if (listAction != null) listAction!,
    ];
    final legend=<Widget>[
      symbol(true,'Со сведениями'),symbol(false,'Без сведений'),
      if(hasUnknown)symbol(null,'Неизвестно'),
    ];
    Widget scrollRow(List<Widget> children,double spacing)=>SingleChildScrollView(
      scrollDirection:Axis.horizontal,child:Row(mainAxisSize:MainAxisSize.min,children:[
        for(final(i,child)in children.indexed)...[if(i>0)SizedBox(width:spacing),child],
      ]));
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      if(compact)scrollRow(controls,8)
      else Wrap(spacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:controls),
      if(compact)scrollRow(legend,12)
      else Wrap(spacing:12,runSpacing:4,children:legend),
    ]);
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
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .66,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 10, 4),
            child: Semantics(container: true, header: true, child: Text('Объекты в этой области',
              style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.w700))),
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
                final title = feature.displayTitle;
                final subtitle = [
                  if (feature.address.trim().isNotEmpty && feature.address.trim() != title)
                    feature.address,
                  _infoLabel(feature),
                ].join(' · ');
                void select() => Navigator.pop(context, feature.id);
                return SteriaPressable(
                  key: ValueKey('map-list-${feature.id}'),
                  label: '$title · $subtitle',
                  onTap: select,
                  scale: 1,
                  highlight: true,
                  child: ExcludeSemantics(child: ListTile(
                    title: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(CupertinoIcons.chevron_right, size: 18),
                  )),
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
  const _MapPane({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      Theme.of(context).extension<GlassColors>() != null
      ? GlassSurface(radius: 22, minTint: .9, blur: false, child: child)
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
      name: feature.displayTitle,
      address: feature.address,
      cityId: city.id,
      featureId: feature.id,
      districtId: feature.districtId,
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
              if (seed.address.trim().isNotEmpty && seed.address.trim() != seed.name) Text(seed.address),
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
    final title = mapBuildingTitle(name, address,
      fallback: unidentified ? 'Здание без названия' : 'Объект на карте');
    final coords = (detail?.json['lat'], detail?.json['lon']);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (address.trim().isNotEmpty && address.trim() != title) Text(address),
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
