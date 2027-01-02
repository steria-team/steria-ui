import 'package:steriaf/api/owner_http.dart' show OwnerAccessTransport, publicGuest, ownerActionsAllowed, accessEpoch, accessEpochIsCurrent;
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/bloc/birds/bird_explorer.dart';
import 'package:steriaf/bloc/birds/bird_location.dart';
import 'package:steriaf/bloc/birds/birds.dart';
import 'package:steriaf/bloc/map/geo_location.dart';
import 'bird_flow.dart';
import 'bird_markers.dart';
import 'bird_panels.dart';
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
import 'package:steriaf/bloc/map/map_tiles.dart';
import 'package:steriaf/bloc/map/map_filter_model.dart';

import 'map_basemap.dart';
import 'map_credits.dart';
import 'map_contour_layer.dart';
import 'map_style_visuals.dart';
import 'map_filter_controls.dart';
import 'map_home_marker_layer.dart';
import 'map_overview_landmarks.dart';
import 'map_geo_controller.dart';
import 'map_geo_panel.dart';
import 'map_home_search.dart';
import 'map_home_settings.dart';
import 'rounded_map_geometry.dart';
import 'map_hit_target.dart';
import 'steria_motion.dart';
import 'steria_sheet.dart';
import 'city_sheet_shell.dart';
import 'map_building_sheet.dart';
import 'map_building_read.dart';
import 'press_feedback.dart';
import 'selected_building_pin.dart';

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
    this.mapHome = false,
    this.geo,
    this.active = true,
  });
  final City city;
  final ValueChanged<HouseData> onOpen;
  final bool embedded;
  final bool mapHome;
  final MapGeoController? geo;
  /// A sliding preview paints the map but cannot start viewport/detail reads.
  /// The shell retires it once it has moved completely off screen.
  final bool active;

  @override
  State<CityMapPage> createState() => _CityMapPageState();
}

enum _MapLoadStatus { ready, loading, failed }

String _infoLabel(CityFeature feature) => switch (feature.hasMeaningfulInfo) {
  true => 'Есть сведения',
  false => 'Контур без сведений',
  null => 'Наличие сведений неизвестно',
};

class _CityMapPageState extends State<CityMapPage> with SingleTickerProviderStateMixin {
  MapController _controller = MapController();
  final _roundedGeometry = RoundedMapGeometry();
  BasemapSnapshot? _basemapSnapshot;
  int _basemapRetry = 0;
  bool _basemapRetrying = false;
  void _onBasemapSnapshot(BasemapSnapshot value) {
    if (!mounted) return;
    if (_basemapSnapshot != value || _basemapRetrying && (value.ready || value.failed || value.style == SteriaMapStyle.osm)) {
      setState(() {
        _basemapSnapshot = value;
        if (value.ready || value.failed || value.style == SteriaMapStyle.osm) _basemapRetrying = false;
      });
    }
  }

  void _retryBasemap() {
    if (_basemapRetrying) return;
    setState(() { _basemapRetrying = true; _basemapRetry++; });
  }

  Future<void> _openOverviewList(List<MapOverviewLandmark> places) async {
    if (!mounted || !widget.active || _showing || _citySheet?.active == true) return;
    _closeGeo();
    if (_citySheet != null) { _building.forceClose(); } else { _dismissSelection(); }
    final epoch = accessEpoch, city = widget.city.id;
    _showing = true;
    MapOverviewLandmark? place;
    try { place = await showOverviewLandmarkList(context, places); }
    finally { _showing = false; }
    if (place != null && mounted && accessEpochIsCurrent(epoch) && _cities.state.id == city) {
      await _openOverviewLandmark(place);
    }
  }

  Future<void> _openOverviewLandmark(MapOverviewLandmark item) async {
    if (!mounted || !widget.active || _showing || _cities.state.id != item.cityId || ModalRoute.of(context)?.isCurrent != true) return;
    if (_citySheet?.active == true) { _citySheet!.dismiss(); return; }
    if (widget.geo?.open == true && _geoTap(item.point)) return;
    // A site replaces the building preview; it never leaves a hidden building
    // step alive or admits a paid full-card entry beneath the source sheet.
    if (_citySheet != null) { _building.forceClose(); } else { _dismissSelection(); }
    final epoch = accessEpoch;
    _showing = true;
    try {
      await showOverviewLandmark(context, item, onZoom: () {
        if (mounted && widget.active && accessEpochIsCurrent(epoch) && _cities.state.id == item.cityId) {
          _animateCamera(item.point, 16.8);
        }
      });
    } finally { _showing = false; }
  }
  BirdApi? _birdApi;
  BirdFlow? _birds;
  bool _birdsAvailable = false;
  int _birdEpoch = 0;

  Future<void> _checkBirds() async {
    if (!widget.mapHome || !widget.active) return;
    final injected = context.read<BirdApi?>();
    final access = OwnerAccessTransport.active;
    if (access != null ? !access.isOpen : injected == null) return;
    final api = _birdApi = injected ?? BirdApi();
    final epoch = ++_birdEpoch;
    final session = accessEpoch;
    try {
      final settings = await api.settings();
      if (!mounted || epoch != _birdEpoch || !accessEpochIsCurrent(session)) return;
      setState(() => _birdsAvailable = settings.available && settings.enabled);
    } catch (_) {
      // Compatibility with older backends and offline map startup.
    }
  }

  void _birdPreferenceChanged() {
    if (_birdApi == null || !mounted || publicGuest) return;
    ++_birdEpoch;
    final enabled = BirdApi.enabledChanges.value == true;
    if (!enabled) _switchBirds(false);
    setState(() => _birdsAvailable = enabled);
  }

  void _dropBirds() {
    final old = _birds;
    _birds = null;
    old?.removeListener(_birdsChanged);
    old?.dispose();
  }

  void _birdsChanged() {
    if (mounted) setState(() {});
  }

  void _switchBirds(bool show) {
    if (show == (_birds != null) || show && !widget.active) return;
    final province = birdProvince(widget.city.id);
    if (show && (!_birdsAvailable || _birdApi == null || province == null || publicGuest || !_mapReady)) return;
    _stopCamera();
    _closeGeo();
    _building.forceClose();
    _clearSelection();
    _factDebounce?.cancel();
    _arrivals?.cancel();
    _debounce?.cancel();
    if (show) {
      _tiles.forget();
      final locate = context.read<Future<GeoFix> Function()?>() ?? locateBirdOnce;
      final city = widget.city;
      _birds = BirdFlow(BirdExplorer(_birdApi!, province!, cityName: city.name), () => _controller.camera,
        (center, zoom) => _animateCamera(center, zoom), () async {
          final fix = await locate();
          if (cityForFix(fix, [city]) == null) throw GeoFailure.unavailable;
          return fix;
        })..addListener(_birdsChanged);
    } else {
      _dropBirds();
      _schedule();
    }
    setState(() {});
  }

  final _repository = CityFeatureRepository();
  LatLng? _lastFix;

  void _geoChanged() {
    final geo = widget.geo!;
    if (!mounted || _cities.state.id != widget.city.id) return;
    if (geo.panel == GeoPanel.locating) _lastFix = null;
    setState(() {});
    if (_mapReady && geo.panel != GeoPanel.locating) _focusLocation(geo);
  }

  void _focusLocation(MapGeoController geo) {
    final fix = geo.fix;
    if (fix == null || identical(_lastFix, fix.point)) return;
    _lastFix = fix.point;
    final zoom = fix.accuracy > 100 ? 14.0 : 16.8;
    final camera = _controller.camera.withPosition(center: fix.point, zoom: zoom);
    final offset = geo.open ? _viewport.height * .23 : 36.0;
    final center = camera.screenOffsetToLatLng(_viewport.center(Offset.zero) + Offset(0, offset));
    _animateCamera(center, zoom);
  }

  void _closeGeo() {
    if (widget.geo?.open == true) widget.geo!.close();
  }

  void _dismissMapPanels() {
    _birds?.reset();
    _closeGeo();
    _dismissSelection();
  }
  late final CityCubit _cities;
  Timer? _debounce;
  Timer? _factDebounce;
  StreamSubscription<({String city, String id, String revision})>? _factChanges;
  StreamSubscription<AccountState>? _accountChanges;
  String? _readSession;
  bool _mapReady = false;
  /// Squares of the city, loaded ahead of the screen and kept.
  late MapTileStore _tiles = _newTiles();
  Timer? _arrivals;
  /// The settled viewport: what the counters, the list and the notes are about.
  String? _wanted;
  MapArea? _view;
  FeaturePage? _page;
  /// Everything loaded around the screen: what is drawn and can be tapped.
  FeaturePage? _drawn;
  /// Loaded beyond every edge of the screen, in points.
  static const _ahead = 200.0;
  final _status = ValueNotifier(_MapLoadStatus.ready);
  bool _showing = false;
  final _legacySheet = SteriaSheetController();
  late final MapBuildingReadCache _sharedReadCache;
  late final MapBuildingSheetSession _building=MapBuildingSheetSession(
    read:_repository.detail,cache:_sharedReadCache,onClose:_clearSelection,onChoose:_chooseBuildingInside,onRestore:_restoreBuildingHighlight,
    onPartialSettled:(){
      if (_pendingSearch != null) {
        _focusSearchResult();
      } else if (mounted && _selected != null) {
        _revealSelection(_selected!, _selectionAnchor);
      }
    });
  MapBuildingSheetEntry? _pendingSearch;
  SteriaSheetController get _sheet=>_citySheet==null?_legacySheet:_building.sheet;
  LatLng? _selectionAnchor;
  final _selectionFeatures=<String,CityFeature>{};

  CitySheetCoordinator? _citySheet;
  final _mapLayoutKey = GlobalKey();
  final _statusPaneKey = GlobalKey();
  final _statusBottom = ValueNotifier<double>(0);
  bool _statusMeasurementQueued = false;

  // The pane is independently rebuilt by the status notifier. Measure after
  // layout so text scale, actual fonts, headers and changing status all count.
  // Only the marker layout reads this value: the controller and camera stay.
  void _measureStatusPane() {
    if (_statusMeasurementQueued) return;
    _statusMeasurementQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _statusMeasurementQueued = false;
      if (!mounted) return;
      final pane = _statusPaneKey.currentContext?.findRenderObject();
      final map = _mapLayoutKey.currentContext?.findRenderObject();
      if (pane is RenderBox && pane.hasSize && map is RenderBox && map.hasSize) {
        _statusBottom.value = map.globalToLocal(
          pane.localToGlobal(Offset(0, pane.size.height)),
        ).dy;
      }
    });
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
  /// The card of a building leaves only the map and its credit above it: the
  /// zoom buttons go away as it rises from the short position, secondary
  /// controls are hidden as long as any building is open.
  Widget _quietOverCard(Widget child, {bool short = false}) {
    final layout = _citySheet == null || !_building.active ? null : _building.layout;
    final shown = layout == null ? 1.0
        : short ? (_building.sheet.heightFraction > 0 ? 0.0 : 1.0)
        : (layout.tabVisibility(_building.sheet.heightFraction) * 2 - 1).clamp(0.0, 1.0);
    return IgnorePointer(ignoring: shown < 1, child: ExcludeFocus(excluding: shown < 1,
      child: ExcludeSemantics(excluding: shown < 1, child: Opacity(opacity: shown, child: child))));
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
  MapFilterSelection _filter = const MapFilterSelection.empty();
  MapFilterSheetSession? _filterSession;
  List<CityFeature> get _allFeatures => _page?.features ?? const [];
  FeaturePage? _countedPage;
  MapFilterCounts _cachedCounts=const MapFilterCounts(withInfo:0,outlines:0,unknown:0);
  MapFilterCounts get _counts {
    if(!identical(_countedPage,_page)){_countedPage=_page;_cachedCounts=MapFilterCounts.of(_allFeatures);}
    return _cachedCounts;
  }
  List<CityFeature> get _features => _filtered(_page);
  List<CityFeature> get _drawnFeatures => _filtered(_drawn);
  List<CityFeature> _filtered(FeaturePage? page) => _filter.isEmpty
      ? page?.features ?? const []
      : [...?page?.features.where(_filter.includes)];

  void _changeFilter(MapFilterSelection value) {
    if (_filter == value) return;
    _cities.rememberMapFilter(widget.city.id, value.storage);
    setState(() {
      _filter = value;
      _loadedListScroll = null;
    });
    if (_selected case final selected? when !value.includes(selected)) _dismissSelection();
    if (_ambiguous.isNotEmpty) _dismissSelection();
  }

  void _toggleFilter(MapInfoCategory category)=>_changeFilter(_filter.toggle(category));
  void _resetFilters()=>_changeFilter(const MapFilterSelection.empty());

  void _syncFilterSheet(MapFilterSnapshot snapshot) {
    final session=_filterSession;
    if(session==null||session.value==snapshot)return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if(mounted&&identical(_filterSession,session))session.value=snapshot;
    });
  }

  Future<void> _openFilters(MapFilterSnapshot snapshot) async {
    _closeGeo();
    if(_filterSession!=null||_showing||_citySheet?.active==true||!mounted)return;
    final city=widget.city.id;
    BuildContext? modalContext;
    VoidCallback? afterClose;
    late final MapFilterSheetSession session;
    void close({VoidCallback? then}) {
      if(!mounted||!identical(_filterSession,session))return;
      final shell=_citySheet;
      if(shell!=null){
        shell.dismissFilterThen(session,then);
      }else if(modalContext?.mounted==true){
        afterClose=then;Navigator.of(modalContext!).pop();
      }
    }
    void listBuildings() {
      final page=_page, items=List<CityFeature>.of(_features), viewport=_wanted;
      close(then:(){
        if(page!=null&&mounted&&widget.city.id==city){
          unawaited(_openLoadedObjects(page:page,items:items,snapshotViewport:viewport));
        }
      });
    }
    void listPlaces() {
      final epoch=accessEpoch;
      close(then:(){
        if(mounted&&widget.mapHome&&widget.city.id==city&&_cities.state.id==city&&
            _birds==null&&accessEpochIsCurrent(epoch)){
          unawaited(_openOverviewList(samuiOverviewLandmarks));
        }
      });
    }
    session=MapFilterSheetSession(snapshot,cityId:city,onToggle:_toggleFilter,onReset:_resetFilters,
      onPlaces:widget.mapHome&&city=='samui'&&_birds==null&&samuiOverviewLandmarks.isNotEmpty?listPlaces:null,
      onList:listBuildings,onShow:()=>close(),onClosed:(){
        if(identical(_filterSession,session))_filterSession=null;
      });
    _filterSession=session;
    final shell=_citySheet;
    if(shell!=null){
      final pane=_statusPaneKey.currentContext?.findRenderObject();
      final opener=pane is RenderBox&&pane.hasSize?pane.localToGlobal(Offset.zero)&pane.size:null;
      if(!shell.openFilter(session,openerBounds:opener)){session.onClosed();session.dispose();}
      return;
    }
    _dismissSelection();
    try {
      await showSteriaSheet<void>(context:context,builder:(context){
        modalContext=context;
        return Column(mainAxisSize:MainAxisSize.min,children:[
          Flexible(child:MapFilterSheetBody(session:session,scroll:null)),
          MapFilterSheetFooter(session:session),
        ]);
      });
    } finally {session.onClosed();session.dispose();}
    afterClose?.call();
  }

  @override
  void initState() {
    super.initState();
    _cities = context.read<CityCubit>();
    if (widget.mapHome) {
      BirdApi.enabledChanges.addListener(_birdPreferenceChanged);
      _checkBirds();
    }
    widget.geo?.addListener(_geoChanged);
    _filter = MapFilterSelection.fromStorage(_cities.mapFilter(widget.city.id));
    _factChanges = _cities.committedBuildingFacts.listen(_onCommittedFacts);
    final account=context.read<AccountCubit?>();_readSession=account?.state.session;
    _sharedReadCache=_sessionCache(_cities,account);
    if (widget.mapHome) _building.read.addListener(_focusSearchResult);
    _accountChanges=account?.stream.listen((next){
      if(!mounted||next.session==_readSession)return;
      _readSession=next.session;
      ++_birdEpoch;
      _dropBirds();
      _birdApi = null;
      _birdsAvailable = false;
      _checkBirds();
      widget.geo?.close(forget: true);
      if(_citySheet!=null)_building.forceClose();else _dismissSelection();
      _building.read.resetScope();
    });
  }

  // Only a real committed revision on an exact building invalidates a cached
  // viewport that included it. Ordinary navigation and filter changes do not.
  void _onCommittedFacts(({String city, String id, String revision}) event) {
    if (!mounted || event.city != widget.city.id) return;
    _building.read.invalidate(event.city,event.id,event.revision);
    if (_tiles.invalidate(event.id)) _scheduleFactRefresh();
  }

  void _scheduleFactRefresh() {
    _factDebounce?.cancel();
    if (_birds != null || !widget.active || !_mapReady || !_tiles.hasStale || _cameraMoving || _mapPointers.isNotEmpty) return;
    _factDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || !widget.active || _tiles.running || _debounce?.isActive == true || _cameraMoving || _mapPointers.isNotEmpty) return;
      _tiles.refresh();
      _showTiles();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = CitySheetScope.maybeOf(context);
    if (_citySheet != scope?.coordinator) {
      _citySheet?.unregisterMapPreview(_dismissMapPanels);
      _citySheet?.unregisterBuilding(_building);
      _citySheet = scope?.coordinator;
      _citySheet?.registerMapPreview(_dismissMapPanels);
      _citySheet?.registerBuilding(_building);
    }
  }

  @override
  void didUpdateWidget(covariant CityMapPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      if (widget.active) {
        if (_birdApi == null) _checkBirds();
        _schedule();
        _scheduleFactRefresh();
      } else {
        _debounce?.cancel();
        _factDebounce?.cancel();
        _stopCamera();
        _arrivals?.cancel();
        // Keep the painted snapshot while sliding out, but retire queued tile
        // reads and late replies. A quick return gets a fresh read scope.
        _tiles.dispose();
        _tiles = _newTiles();
        _mapPointers.clear();
        _mapTapEligible = false;
        _pointerOffset = null;
      }
    }
    if (oldWidget.city.id != widget.city.id) {
      _dropBirds();
      _filter = const MapFilterSelection.empty();

      if(_citySheet!=null)_building.forceClose();else _dismissSelection();
      _building.read.resetScope();
      _stopCamera();
      // A new city's constraint cannot be applied to the old city's camera.
      // Keep style/filter updates on the same controller, but replace it for
      // an actual city change in a retained standalone map route.
      final retired=_controller;
      _controller=MapController();_mapReady=false;
      WidgetsBinding.instance.addPostFrameCallback((_)=>retired.dispose());
      _debounce?.cancel();
      _loadedListScroll = null;
      _factDebounce?.cancel();
      _arrivals?.cancel();
      _tiles.dispose();
      _tiles = _newTiles();
      _wanted = null;
      _view = null;
      _page = _drawn = null;
    }
  }

  @override
  void dispose() {
    // The root shell owns filter disposal and closes it on tab/city change.
    // Do not notify its controller while the widget tree is deactivated.
    BirdApi.enabledChanges.removeListener(_birdPreferenceChanged);
    _dropBirds();
    widget.geo?.removeListener(_geoChanged);
    _citySheet?.unregisterMapPreview(_dismissMapPanels);
    _citySheet?.unregisterBuilding(_building);
    _debounce?.cancel();
    _factDebounce?.cancel();
    _arrivals?.cancel();
    _tiles.dispose();
    _factChanges?.cancel();_accountChanges?.cancel();
    _cameraMotion.dispose();
    _legacySheet.dispose();
    if (widget.mapHome) _building.read.removeListener(_focusSearchResult);
    _building.dispose();
    _status.dispose();
    _statusBottom.dispose();
    _controller.dispose();
    super.dispose();
  }

  MapTileStore _newTiles() {
    final city = widget.city.id;
    return MapTileStore(
      load: (tile) {
        final area = tile.area;
        return _repository.features(
          city, [area.west, area.south, area.east, area.north], tile.z);
      },
      onChanged: _onTiles,
    );
  }

  /// While the map moves, several arrivals are shown together: every new list
  /// of outlines is drawn anew.
  void _onTiles() {
    if (_birds != null || !mounted || !widget.active) return;
    if (!_cameraMoving && _mapPointers.isEmpty && _debounce?.isActive != true) {
      _arrivals?.cancel();
      _arrivals = null;
      _showTiles();
      _scheduleFactRefresh();
    } else if (_arrivals?.isActive != true) {
      _arrivals = Timer(const Duration(milliseconds: 150), () {
        if (mounted) _showDrawn();
      });
    }
  }

  void _showDrawn() {
    final drawn = _tiles.page;
    // Until the first answer about another place the old outlines stay.
    if (drawn == null || identical(drawn, _drawn)) return;
    setState(() {
      _drawn = drawn;
      final selected = _selected;
      if (widget.mapHome && selected != null && selected.rings.isEmpty) {
        final match = drawn.features.where((item) => item.id == selected.id).firstOrNull;
        if (match != null) _selected = _selectionFeatures[match.id] = match;
      }
    });
  }

  /// Brings the outlines, the list and the notes in step with the squares.
  void _showTiles() {
    final view = _view;
    if (view == null) return;
    _showDrawn();
    final loading = _tiles.visibleLoading;
    final drawn = _tiles.page;
    // The list is about one settled screen: it changes when all of it is here.
    if (!loading && !_tiles.visibleFailed && drawn != null) {
      final features = [for (final feature in drawn.features) if (feature.touches(view)) feature];
      final truncated = _tiles.visibleTruncated;
      final old = _page;
      if (old == null || old.truncated != truncated || !listEquals(old.features, features)) {
        _showPage(FeaturePage(features, truncated), _MapLoadStatus.ready);
        return;
      }
    }
    _showPage(_page, loading ? _MapLoadStatus.loading
        : _tiles.visibleFailed ? _MapLoadStatus.failed : _MapLoadStatus.ready);
  }

  void _showPage(FeaturePage? page, _MapLoadStatus status) {
    // An accepted replacement or a different viewport is a different list,
    // even if a cached page happens to contain the same buildings.
    if (!identical(_page, page) || _loadedListScroll?.viewport != _wanted) {
      _loadedListScroll = null;
    }
    if (!identical(_page, page)) setState(() => _page = page);
    _status.value = status;
    if(status==_MapLoadStatus.ready&&page!=null&&!page.features.any((feature)=>feature.hasMeaningfulInfo==null)){
      _changeFilter(_filter.withoutUnknown());
    }
  }

  MapArea? _inCity(LatLngBounds bounds) {
    final city = widget.city.bounds;
    final area = (
      west: math.max(bounds.west, city[0]),
      south: math.max(bounds.south, city[1]),
      east: math.min(bounds.east, city[2]),
      north: math.min(bounds.north, city[3]),
    );
    return area.west < area.east && area.south < area.north ? area : null;
  }

  /// Asks for the squares around the screen, also in the middle of a movement.
  /// Cheap while the same squares are wanted.
  MapArea? _wantTiles() {
    if (!widget.active || _birds != null) return null;
    final camera = _controller.camera;
    if (camera.zoom.floor() < 15) return null;
    final visible = _inCity(camera.visibleBounds);
    if (visible == null) return null;
    final size = camera.size;
    final around = _inCity(LatLngBounds(
      camera.screenOffsetToLatLng(const Offset(-_ahead, -_ahead)),
      camera.screenOffsetToLatLng(Offset(size.width + _ahead, size.height + _ahead)),
    ));
    if (_tiles.want(visible, around ?? visible)) _onTiles();
    return visible;
  }

  void _schedule() {
    _debounce?.cancel();
    if (!widget.active || !_mapReady || _cameraMoving || _mapPointers.isNotEmpty) return;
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
  void _animateCamera(LatLng center, double zoom, {bool zoomStep = false, bool selectionPan = false}) {
    if (!_mapReady || !mounted) return;
    final camera = _controller.camera;
    final targetZoom = zoom.clamp(10.0, 19.0).toDouble();
    if (camera.center == center && camera.zoom == targetZoom && !_cameraMoving) return;
    _stopCamera();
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
    _pendingSearch = null;
    if (!_mapReady) return;
    final camera = _controller.camera;
    _animateCamera(camera.center, (_zoomTarget ?? camera.zoom) + delta, zoomStep: true);
  }
  void _mapDown(PointerDownEvent event) {
    _pendingSearch = null;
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
    if (widget.geo?.open == true && _geoTap(_anchor(marker))) return;
    if (_citySheet?.active == true) { _citySheet!.dismiss(); return; }
    final tap = _pointerOffset;
    if (tap == null) { _select(marker.id); return; } // keyboard/accessibility
    if (!_mapTapEligible || _mapPointers.length > 1) return;
    _mapTapEligible = false;
    final camera = _controller.camera;
    final nearest = nearestMapTargets(tap, _drawnFeatures.where((feature) => feature.point != null),
        (feature) => camera.latLngToScreenOffset(feature.point!));
    if (nearest.length > 1) { _chooseAmbiguous(nearest); return; }
    _select(nearest.isEmpty ? marker.id : nearest.single.id);
  }

  /// The map has settled: what it shows now belongs to this viewport.
  void _load({bool retry = false}) {
    if (!mounted || !widget.active || !_mapReady || _cameraMoving || _mapPointers.isNotEmpty) return;
    final camera = _controller.camera;
    final city = widget.city;
    _cities.rememberMapPosition(city.id, camera.center.latitude, camera.center.longitude, camera.zoom);
    _arrivals?.cancel();
    if (_birds != null) {
      // Camera ticks update marker projection in the map layer. Only a list
      // scoped to the visible bounds depends on the new viewport.
      if (_birds!.panel == BirdPanel.search ||
          _birds!.panel == BirdPanel.catalogue && _birds!.data.region == null) {
        setState(() {});
      }
      return;
    }
    if (retry) _tiles.retry();
    final view = _view = _wantTiles();
    if (view == null) {
      _factDebounce?.cancel();
      _tiles.forget();
      if (_wanted == null && _drawn == null) return;
      _wanted = null;
      if (_drawn != null) setState(() => _drawn = null);
      _showPage(null, _MapLoadStatus.ready);
      return;
    }
    _wanted = '${city.id}|${camera.zoom.floor()}|${[view.west, view.south, view.east, view.north]
        .map((it) => it.toStringAsFixed(4)).join(',')}';
    _showTiles();
    _scheduleFactRefresh();
  }

  bool _validSelection(CityFeature feature) => mounted && widget.active && _cities.enabled &&
      _cities.state.id == widget.city.id && CityIdentity.acceptsFeature(widget.city.id, feature.id);

  void _select(String id, {CityFeature? snapshot, String? snapshotCity, LatLng? anchor,bool internal=false}) {
    if (_showing || !mounted || !widget.active || ModalRoute.of(context)?.isCurrent == false) return;
    if (snapshot != null && (snapshotCity != widget.city.id || snapshot.id != id)) return;
    final feature = snapshot ?? _drawnFeatures.where((it) => it.id == id).firstOrNull;
    if (feature == null || !_validSelection(feature)) return;
    _pendingSearch = null;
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
    _pendingSearch = null;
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
    final known=_selectionFeatures[key]??_drawn?.features.where((item)=>item.id==exact).firstOrNull??
      _ambiguous.where((item)=>item.id==exact).firstOrNull;
    if(known!=null)return known;
    // For a legacy architectural list record with no contour ID, keep an
    // explicitly exact point only if supplied; never infer another OSM ID.
    final point = widget.mapHome ? _cityPoint(house) :
        house.lat!=null&&house.lon!=null?LatLng(house.lat!,house.lon!):null;
    return CityFeature(id:key,name:house.name,address:house.fullAddress,districtId:house.districtId,
      source:'',hasInfo:false,rings:const [],point:point);
  }
  void _chooseBuildingInside(HouseData house,{required bool internal}){
    if(!mounted)return;
    final target=_featureForHouse(house);
    if(target==null)return;
    _pendingSearch = null;
    if(house.featureId==null){
      _selectionFeatures[target.id]=target;
      setState((){_selected=target;_ambiguous=const [];});
      _building.select(house,internal:internal);return;
    }
    _select(target.id,snapshot:target,snapshotCity:widget.city.id,internal:internal);
  }
  void _openSearchSelection(HouseData house) {
    _closeGeo();
    if (!mounted || !widget.active || !_cities.showControls ||
        _cities.state.id != widget.city.id || house.cityId != widget.city.id ||
        _citySheet?.active == true || ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    // Older Petersburg results can have just an address. Preserve the exact
    // catalogue route instead of assigning a synthetic map identity.
    if (_featureForHouse(house) == null) {
      if (house.cityId == 'spb' && house.featureId == null) widget.onOpen(house);
      return;
    }
    _chooseBuildingInside(house, internal: false);
    _pendingSearch = _building.current;
    _focusSearchResult();
  }

  void _openNearby(CityFeature feature) {
    final geo = widget.geo;
    if (geo?.panel != GeoPanel.results || _building.active ||
        _citySheet?.active == true || !_validSelection(feature) ||
        geo!.result?.entries.any((row) => identical(row.feature, feature)) != true) return;
    _select(feature.id, snapshot: feature, snapshotCity: widget.city.id);
    _pendingSearch = _building.current;
    _focusSearchResult();
  }

  LatLng? _cityPoint(HouseData house) {
    final lat = house.lat, lon = house.lon;
    final bounds = widget.city.bounds;
    if (lat == null || lon == null || !lat.isFinite || !lon.isFinite ||
        lon < bounds[0] || lon > bounds[2] || lat < bounds[1] || lat > bounds[3]) return null;
    return LatLng(lat, lon);
  }

  // An address suggestion can be outside all loaded tiles. Use only the
  // selected sheet's validated read. It may arrive before or after settling.
  void _focusSearchResult() {
    final entry = _pendingSearch;
    if (entry == null || !mounted || !widget.active || !_mapReady) return;
    if (entry != _building.current || !_building.active ||
        entry.seed.cityId != _cities.state.id) {
      _pendingSearch = null;
      return;
    }
    final selected = _selected;
    final layout = _building.layout;
    if (selected == null || layout == null || !entry.mediaSettled ||
        _sheet.detent == SteriaSheetDetent.closed || _mapPointers.isNotEmpty) return;
    var point = _anchor(selected);
    if (point == null) {
      final detail = _building.snapshot.detail;
      if (detail == null) return;
      final house = detail.displayHouse(entry.seed);
      point = _cityPoint(house);
      if (point == null) return;
      final marker = CityFeature(id: selected.id, name: house.name, address: house.fullAddress,
        districtId: house.districtId, source: '', hasInfo: selected.hasInfo,
        rings: const [], point: point);
      setState(() => _selected = _selectionFeatures[marker.id] = marker);
    }
    _pendingSearch = null;
    final zoom = math.max(16.0, _controller.camera.zoom);
    final camera = _controller.camera.withPosition(center: point, zoom: zoom);
    final occupied = layout.available * layout.fraction(_sheet.detent);
    final center = camera.screenOffsetToLatLng(
      _viewport.center(Offset.zero) + Offset(0, math.min(occupied / 2, _viewport.height * .32)),
    );
    _animateCamera(center, zoom, selectionPan: true);
  }
  void _restoreBuildingHighlight(HouseData house){
    if(!mounted)return;
    final target=_featureForHouse(house);
    if(target!=null)setState((){_selected=target;_ambiguous=const [];});
  }

  LatLng? _anchor(CityFeature feature) {
    if (widget.mapHome) return mapHomeAnchor(feature);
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
    final reserved=widget.embedded&&!widget.mapHome&&Theme.of(context).extension<GlassColors>()==null?100.0:0.0;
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
      target: screen, topControls: topControls, clearance: 120);
    if (visible == null) return;
    final center = camera.screenOffsetToLatLng(_viewport.center(Offset.zero) + screen - visible);
    _animateCamera(center, camera.zoom, selectionPan: true);
  }

  void _clearSelection() {
    _pendingSearch = null;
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

  Future<void> _openLoadedObjects({required FeaturePage page,required List<CityFeature> items,required String? snapshotViewport}) async {
    if (_citySheet?.active == true) { _citySheet!.dismiss(); return; }
    if (_showing || !mounted || items.isEmpty) return;
    final snapshotCity = widget.city.id;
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
    // The caller froze the exact filtered list before the filter sheet closed.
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

  bool _geoTap(LatLng? point) {
    final geo = widget.geo;
    if (geo == null || !geo.open || _building.active || _citySheet?.active == true) return false;
    if (geo.picking && point != null) {
      geo.usePoint(point);
    } else {
      geo.close();
    }
    return true;
  }

  /// Prefer the smallest containing outline, excluding holes.
  void _tapMap(LatLng point) {
    if (_citySheet?.active == true) { _citySheet!.dismiss(); return; }
    if (_geoTap(point)) return;
    if (_birds != null) {
      if (_birds!.open) _birds!.close();
      return;
    }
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

    for (final feature in _drawnFeatures) {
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

  Object? _drawingKey, _outlinesLook;
  var _outlines = Expando<List<Polygon<String>>>();
  ({List<Polygon<String>> polygons, List<Marker> markers}) _drawing = (polygons: const [], markers: const []);

  /// Outlines and markers, rebuilt only when what they show has changed. The
  /// page itself is built anew also for a sheet, a credit line or a status.
  ({List<Polygon<String>> polygons, List<Marker> markers}) _drawingFor(
    CityFeature? selected, SteriaMapStyle style, bool dark, bool rounded, bool showPoints,
  ) {
    final key = (_drawn, _filter, selected, style, dark, rounded, showPoints);
    if (key == _drawingKey) return _drawing;
    _drawingKey = key;
    MapCategoryPaint look(CityFeature feature) =>
        mapCategoryStyle(style, feature.hasMeaningfulInfo, dark);
    // The selected exact object draws last, over its neighbours.
    final features = [
      for (final feature in _drawnFeatures) if (feature.id != selected?.id) feature,
      if (selected != null && _filter.includes(selected)) selected,
    ];
    final appearance = (style, dark, rounded);
    if (_outlinesLook != appearance) {
      _outlinesLook = appearance;
      _outlines = Expando();
    }
    List<Polygon<String>> outlines(CityFeature feature) => [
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
    ];
    return _drawing = (
      polygons: [
      for (final feature in features)
        // An unchanged building keeps its outline object: the layer then
        // knows what it has already drawn.
        ...feature.id == selected?.id ? outlines(feature)
            : _outlines[feature] ??= outlines(feature),
    ],
      markers: [
      if (showPoints) for (final feature in features)
        if (feature.point case final point? when !widget.mapHome || feature.id != selected?.id)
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
              ),
              icon: Icon(
                look(feature).icon,
                // The blue pin stands here instead.
                color: feature.id == selected?.id ? Colors.transparent : look(feature).color,
              ),
              onPressed: () => _markerTap(feature),
            ),
          ),
      // One clear mark for the building of the open card, over the others.
      if (selected != null && (widget.mapHome || _filter.includes(selected)))
        if (_anchor(selected) case final point?)
          Marker(point: point, width: SelectedBuildingPin.size.width, height: SelectedBuildingPin.size.height,
            alignment: Alignment.topCenter,
            child: const SelectedBuildingPin(key: ValueKey('map-selected-pin'))),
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
    final appearance = context.watch<AppearanceCubit?>()?.state;
    final mapStyle = appearance?.mapStyle ?? SteriaMapStyle.osm;
    final vectorReady = basemapReady(_basemapSnapshot, mapStyle, dark);
    final mapFailed = basemapFailed(_basemapSnapshot, mapStyle, dark);
    final effectiveMapStyle = vectorReady ? mapStyle : SteriaMapStyle.osm;
    final visibleFeatures = _features;
    final selected = _selected;
    final showPoints = !widget.mapHome || (appearance?.homeMarkers != MapHomeMarkers.none &&
        appearance?.homePhotosOnly != true);
    final drawing = _drawingFor(selected, effectiveMapStyle, dark, vectorReady, showPoints);
    final filterSnapshot=MapFilterSnapshot(mapHome:widget.mapHome,selection:_filter,counts:_counts,
      style:effectiveMapStyle,dark:dark,truncated:_page?.truncated==true,
      canList:visibleFeatures.isNotEmpty);
    _syncFilterSheet(filterSnapshot);
    final birds = _birds;
    final showSearch = birds == null && widget.mapHome && citySheet?.active != true && !_building.active;
    final geo = widget.geo;
    final showGeo = showSearch && geo != null;
    final panelOpen = showGeo && geo.open;
    final geoBottom = MapHomeSearch.barHeight(context) + math.max(32.0, insets.bottom) + 8;
    final bottom = birds != null ? (birds.open ? 0.0 : geoBottom - 2) : widget.mapHome
        ? (showSearch ? geoBottom + (showGeo ? 52 : 0) : insets.bottom)
        : widget.embedded && glassColors != null
        ? math.max(
                MediaQuery.paddingOf(context).bottom,
                GlassTabBar.margin.bottom,
              ) +
              GlassTabBar.height +
              8
        : MediaQuery.paddingOf(context).bottom;
    final overview = widget.mapHome && city.id == 'samui'
        ? samuiOverviewLandmarks : const <MapOverviewLandmark>[];
    // Fit geographic anchors inside the usable map, allowing space for labels
    // and the existing search and location controls. Never replace a saved
    // camera or a later explicit search/geolocation destination.
    final overviewPadding = EdgeInsets.fromLTRB(
      70 + left, 170 + top, 70 + right, math.min(size.height * .45, bottom + 78),
    );
    CameraFit overviewFit() => CameraFit.coordinates(
      coordinates: overview.map((item) => item.point).toList(),
      padding: overviewPadding, maxZoom: 14.4, minZoom: 10,
    );
    final sheetExtent = Listenable.merge([
      _sheet.height,
      if (birds != null) birds.occupied,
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
      final reserved = widget.embedded && !widget.mapHome && glassColors == null ? 100.0 : bottom;
      return math.max(0.0, occupied - reserved);
    }
    double buildingOffset(){
      final buildingLayout=_citySheet==null?null:_building.layout;
      if(buildingLayout==null)return _sheetHeight*math.min(.5,_sheet.heightFraction);
      final limited=math.min(_sheet.heightFraction,buildingLayout.fraction(SteriaSheetDetent.medium));
      final reserved=widget.embedded&&!widget.mapHome&&glassColors==null?100.0:bottom;
      return math.max(0.0,limited*buildingLayout.available-reserved);
    }
    double bottomOffset()=>math.max(math.max(buildingOffset(),cityOffset()),birds?.occupied.value??0.0);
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
        canPop: birds?.open != true && !panelOpen && (_citySheet!=null||(_selected == null && _ambiguous.isEmpty)),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && birds?.open == true && !birds!.detail) birds.back();
          if (!didPop && panelOpen) _closeGeo();
          if (!didPop && _citySheet==null) _dismissSelection();
        },
        // Escape closes the preview wherever the focus is on this page.
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: (_, event) {
            if (birds?.open == true && !birds!.detail && event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.escape) {
              birds.back();
              return KeyEventResult.handled;
            }
            if (panelOpen && event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
              _closeGeo();
              return KeyEventResult.handled;
            }
            if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.escape ||
                (_selected == null && _ambiguous.isEmpty)) return KeyEventResult.ignored;
            if(_citySheet!=null)return KeyEventResult.ignored;
            _dismissSelection();
            return KeyEventResult.handled;
          },
          child: Scaffold(
        resizeToAvoidBottomInset: !widget.mapHome,
        appBar: glassColors == null && !widget.embedded
            ? AppBar(title: Text(city.name))
            : null,
        body: LayoutBuilder(builder: (context, constraints) {
          final nextViewport = constraints.biggest;
          if (widget.mapHome) _measureStatusPane();
          if (_citySheet==null && _viewport != nextViewport && _selected != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) { if (_selected case final current?) _revealSelection(current, null); }
            });
          }
          _viewport = nextViewport;
          _sheetBottom = bottom;
          const creditClearance = MapCredits.height + 6;
          // A tall full-width status panel at 320pt/large text can cover
          // the upper raised vertical zoom target. Keep the controls on one
          // row for narrow partial building sheets, independently of style.
          bool narrowBuildingZoom()=>_citySheet!=null && buildingOffset()>0 &&
            (constraints.maxWidth<360 || constraints.maxWidth<420 &&
              MediaQuery.textScalerOf(context).scale(16)>19);
          final creditWidth = math.max(0.0, constraints.maxWidth - left - right -
              (compactWide || narrowBuildingZoom() ? 128 : 80));
          final birdCreditExtra = birds == null ? 0.0 : BirdMapCredits.layoutFor(context, creditWidth).extra;
          Widget zoomControls(bool horizontal)=>_MapPane(child:Flex(
            direction:horizontal?Axis.horizontal:Axis.vertical,
            mainAxisSize:MainAxisSize.min,children:[
              IconButton(key:const ValueKey('map-zoom-in'),tooltip:'Приблизить карту',
                onPressed:()=>_zoomBy(1),icon:const Icon(CupertinoIcons.plus)),
              IconButton(key:const ValueKey('map-zoom-out'),tooltip:'Отдалить карту',
                onPressed:()=>_zoomBy(-1),icon:const Icon(CupertinoIcons.minus)),
            ]));
          final verticalZoom=zoomControls(false),horizontalZoom=zoomControls(true);

          final map = Stack(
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
              onPointerSignal: (_) { _pendingSearch = null; _stopCamera(); _debounce?.cancel(); },
              // flutter_map's internal positioned tap recognizer exposes an
              // anonymous, full-screen semantic button with no real target.
              // Keep its coordinate canvas visual/physical only. All exact
              // loaded outlines AND point markers are available by name and
              // address via the separate accessible object-list control.
              child: ExcludeSemantics(
                key: const ValueKey('map-coordinate-canvas'),
                child: FlutterMap(
              key:ValueKey('map-city-${city.id}'),
              mapController: _controller,
              options: MapOptions(
                initialCenter: initial.$1,
                initialZoom: initial.$2,
                initialCameraFit: overview.isNotEmpty && saved == null ? overviewFit() : null,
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
                  if (geo != null) _focusLocation(geo);
                  _schedule();
                },
                onPositionChanged: (camera, _) {
                  if (_mapReady) _wantTiles();
                  if (!_cameraMoving) {
                    _cities.rememberMapPosition(city.id, camera.center.latitude, camera.center.longitude, camera.zoom);
                    _schedule();
                  }
                },
              ),
              children: [
                MapBasemap(
                  style: mapStyle, dark: dark, legacyDark: glassColors != null && dark,
                  onSnapshot: _onBasemapSnapshot,
                  retryGeneration: _basemapRetry,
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
                  child: birds != null ? const SizedBox.expand() : IgnorePointer(
                    child: MapContourLayer(
                      polygons: drawing.polygons,
                    ),
                  ),
                ),
                if (birds != null)
                  BirdMarkers(state:birds.data,nearby:birds.near, selected:birds.place?.id??birds.bird?.code,
                    selectedPoint:birds.selectedPoint,selectedPlace:birds.place!=null,
                    onPick:(pins) {
                      if (_citySheet?.active == true) { _citySheet!.dismiss(); return; }
                      if (identical(_birds, birds)) birds.pick(pins);
                    })
                else if (widget.mapHome)
                  ValueListenableBuilder<double>(
                    valueListenable: _statusBottom,
                    builder: (context, statusBottom, _) => MapHomeMarkerLayer(
                    cityId: city.id,
                    features: _drawn?.features ?? const [],
                    overviewLandmarks: overview,
                    onOverviewSelected: _openOverviewLandmark,
                    markerPadding: EdgeInsets.fromLTRB(left + 8, math.max(top, statusBottom) + 8, right + 8, bottom + 78),
                    selection: _filter,
                    selectedId: selected?.id,
                    selectedPoint: selected == null ? null : _anchor(selected),
                    cache: _sharedReadCache,
                    onSelected: (feature) {
                      if (widget.geo?.open == true && _geoTap(_anchor(feature))) return;
                      if (_citySheet?.active == true) {
                        _citySheet!.dismiss();
                      } else {
                        _select(feature.id);
                      }
                    },
                  )),
                if (birds == null) MarkerLayer(
                  markers: drawing.markers,
                ),
                if (birds?.fix case final birdFix?)
                  MapPositionLayer(birdFix, manual:false)
                else if (geo?.fix case final fix?)
                  MapPositionLayer(fix, manual: geo!.manual),
              ],
            ),)),
            if (birds != null && birds.bird != null)
              AnimatedBuilder(animation: sheetExtent, builder: (context, _) {
                final room = constraints.maxHeight - top - bottomOffset() - 76;
                final horizontal = room < 170 || compactWide;
                return Positioned(
                  right: right + 16, bottom: bottomOffset() + 10,
                  child: room < 60 ? const SizedBox.shrink() : Flex(
                    direction: horizontal ? Axis.horizontal : Axis.vertical,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!horizontal || constraints.maxWidth >= 410) ...[
                        horizontal ? horizontalZoom : verticalZoom,
                        const SizedBox.square(dimension: 10),
                      ],
                      BirdLocateButton(flow: birds),
                    ],
                  ),
                );
              })
            else if (!panelOpen && birds?.open != true) AnimatedBuilder(animation: sheetExtent, builder: (context, _) => Positioned(
              right: right + (birds == null ? 12 : 16),
              bottom: bottom + bottomOffset() + (birds != null ? 68.0 + birdCreditExtra : 8.0),
              child: _quietOverCard(compactWide || narrowBuildingZoom() ? horizontalZoom : verticalZoom))),
            if (city.metropolis && !widget.mapHome)
              AnimatedBuilder(animation: sheetExtent, builder: (context, controls) => Positioned(
                left: left + 12,
                right: right + (narrowBuildingZoom()?112:68),
                bottom: bottom + bottomOffset() + creditClearance,
                child: _quietOverCard(_whereRoom(bottom + bottomOffset() + creditClearance, controls!), short: true),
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
            Positioned(
              key: const ValueKey('map-status-position'),
              top: widget.mapHome ? top + (_birdsAvailable && top >= 40 ? 8 : 12) : glassColors == null && !widget.embedded ? 12 :
                (widget.embedded&&size.width>=360&&size.width<620&&size.height>=680&&MediaQuery.textScalerOf(context).scale(16)<=20?math.max(top,52.0):top)+6,
              left: left + 12,right:right,
              child: Align(alignment:Alignment.topLeft,child:ConstrainedBox(
                key:const ValueKey('map-status-pane'),
                constraints:BoxConstraints(maxWidth:widget.mapHome ? double.infinity : 640),
                child: NotificationListener<SizeChangedLayoutNotification>(
                onNotification: (_) { if (widget.mapHome) _measureStatusPane(); return false; },
                child: SizeChangedLayoutNotifier(child: Column(key:_statusPaneKey,mainAxisSize:MainAxisSize.min,
                  crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                    if (widget.mapHome)
                      Padding(
                        padding: const EdgeInsets.only(left: 4, right: 16, bottom: 8),
                        child: Row(children: [
                          Flexible(child: CityControls(mapHome: true,withMode:_birdsAvailable)),
                          if (_birdsAvailable) ...[
                            const SizedBox(width: 8),
                            BirdModeSwitch(active:birds!=null,supported:birdProvince(city.id)!=null,onChange:_switchBirds),
                          ],
                          SizedBox(width: _birdsAvailable ? 8 : 12),
                          MapHomeAccountButton(onOpening: () { _closeGeo(); _birds?.reset(); }),
                        ], mainAxisAlignment: MainAxisAlignment.spaceBetween),
                      )
                    else if(widget.embedded) const Padding(padding:EdgeInsets.only(right:12,bottom:8),
                      child:CityControls(mapLayout:true))
                    else if(glassColors!=null) Padding(padding:const EdgeInsets.only(right:12,bottom:4),
                      child:Row(children:[
                        GlassIconButton(icon:CupertinoIcons.chevron_back,label:'Назад',onTap:()=>Navigator.of(context).pop()),
                        const SizedBox(width:8),Expanded(child:GlassSurface(radius:24,minTint:.75,blur:false,
                          padding:const EdgeInsets.symmetric(vertical:12,horizontal:16),
                          child:Text(city.name,style:TextStyle(color:glassColors.label,fontSize:17,fontWeight:FontWeight.w600)))),
                      ])),
                    if (!widget.mapHome)
                      MapFilterBar(snapshot:filterSnapshot,onOpen:()=>_openFilters(filterSnapshot),onToggle:_toggleFilter),
                    if (birds != null && !birds.open)
                      BirdMapStatus(birds.data),
                    ValueListenableBuilder<_MapLoadStatus>(valueListenable:_status,builder:(context,status,_) {
                      final current=MapFilterSnapshot(mapHome:widget.mapHome,selection:_filter,counts:filterSnapshot.counts,
                        style:effectiveMapStyle,dark:dark,truncated:_page?.truncated==true,
                        canList:visibleFeatures.isNotEmpty);
                      _syncFilterSheet(current);
                      final message=birds!=null?null:status==_MapLoadStatus.failed?
                        (_page==null?'Не удалось загрузить объекты.':'Не удалось загрузить объекты. Последние данные сохранены.'):
                        status==_MapLoadStatus.loading?'Загружаем объекты…':
                        _page?.truncated==true&&_allFeatures.isEmpty?'Увеличьте масштаб, чтобы появились контуры.':
                        _page==null?(overview.isNotEmpty?null:'Приблизьте карту, чтобы увидеть объекты.'):
                        visibleFeatures.isEmpty&&!_filter.isEmpty?
                          (_page?.truncated==true?'В загруженной части нет совпадений. Приблизьте карту.':'Нет совпадений в загруженной области. Смените фильтры или район.'):
                        _page?.truncated==true?'Загружены не все здания, приблизьте карту':
                        _allFeatures.isEmpty?'Здесь нет контуров в базе. Попробуйте соседний район.':null;
                      if(message==null&&!mapFailed&&!_basemapRetrying)return const SizedBox.shrink();
                      return Padding(padding:const EdgeInsets.only(top:4,right:12),
                        child:Align(alignment:Alignment.centerLeft,child:_MapPane(
                          child:Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:7),
                            child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
                              if(mapFailed||_basemapRetrying)
                                _MapStatusAction(
                                  message: _basemapRetrying?'Восстанавливаем стиль карты…':mapStyleUnavailable,
                                  action: TextButton(key:const ValueKey('map-basemap-retry'),
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(44, 44),
                                      visualDensity: VisualDensity.standard,
                                      tapTargetSize: MaterialTapTargetSize.padded,
                                    ),
                                    onPressed:_basemapRetrying?null:_retryBasemap,child:const Text('Повторить')),
                                ),
                              if(message!=null)
                                _MapStatusAction(
                                  message: message,
                                  action: status==_MapLoadStatus.failed
                                      ? TextButton(onPressed:()=>_load(retry:true),child:const Text('Повторить'))
                                      : null,
                                ),
                            ])))));
                    }),
                  ]))),
              )),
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
            if (!panelOpen) AnimatedBuilder(
              animation: sheetExtent,
              builder: (context, credits) => Positioned(
                bottom: bottom + 2 + bottomOffset(),
                left: left + (birds == null ? 12 : 16),
                child: ConstrainedBox(
                  // Room for the zoom beside it, standing or lying.
                  constraints: BoxConstraints(maxWidth: creditWidth),
                  child: credits!),
              ),
              child: birds == null
                ? MapCredits(city: city.id, vector: vectorReady,
                    dataset: _allFeatures.any((feature) => feature.source.contains('how-old-is-this.house')))
                : BirdMapCredits(city:city.id,vector:vectorReady),
            ),
            if (showGeo) Positioned(
              bottom: geoBottom, left: left + 16, right: right + 16,
              child: Align(alignment: Alignment.bottomCenter, child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 560, maxHeight: math.max(0,
                  math.min(constraints.maxHeight * .52, constraints.maxHeight - top - geoBottom - 60))),
                child: !panelOpen ? MapGeoActions(geo) : Column(
                  mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MapCredits(city: city.id, vector: vectorReady,
                      dataset: _allFeatures.any((feature) => feature.source.contains('how-old-is-this.house'))),
                    Flexible(child: MapGeoPanel(geo,
                      select: _openNearby,
                      useCenter: () { if (_mapReady) geo.usePoint(_controller.camera.center); },
                      chooseCity: () { geo.close(); _citySheet?.open(); },
                    )),
                  ],
                ),
              )),
            ),
          ],
        );
          if (!widget.mapHome) return map;
          final mapWithBirds = Stack(fit: StackFit.expand, children: [
            AnimatedBuilder(
              animation: sheetExtent,
              child: map,
              builder: (context, canvas) {
                final blocked = birds != null && birds.open &&
                    birds.occupied.value >= constraints.maxHeight - top - 62;
                return ExcludeFocus(excluding: blocked, child: ExcludeSemantics(
                  excluding: blocked, child: IgnorePointer(ignoring: blocked, child: canvas)));
              },
            ),
            if (birds != null && citySheet?.active != true)
              Positioned.fill(child:BirdPanels(flow:birds,fix:birds.fix?.point??geo?.fix?.point,manual:birds.fix==null && geo?.manual==true,
                creditExtra:birdCreditExtra)),
          ]);
          return MapHomeSearch(
            onSearchFocus: _closeGeo,
            visible: showSearch,
            onSelected: _openSearchSelection,
            onFilters: () => _openFilters(filterSnapshot),
            child: mapWithBirds,
          );
        }),
      ))),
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
    final maxHeight = MediaQuery.sizeOf(context).height * .66;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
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
            // Every SteriaPressable is at least one touch target tall. When
            // the rows already fill the sheet, keep scroll layout in the list.
            fit: features.length * SteriaMotion.minimumTarget >= maxHeight
                ? FlexFit.tight
                : FlexFit.loose,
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

/// Keep the message readable before allocating room for a wide retry target.
class _MapStatusAction extends StatelessWidget {
  const _MapStatusAction({required this.message, this.action});
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final label = Text(message, style: Theme.of(context).textTheme.bodySmall);
    if (action == null) return label;
    return LayoutBuilder(builder: (context, constraints) {
      final stacked = constraints.maxWidth < 300 ||
          MediaQuery.textScalerOf(context).scale(16) > 20;
      return stacked
          ? Column(mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [label, action!])
          : Row(mainAxisSize: MainAxisSize.min,
              children: [Flexible(child: label), action!]);
    });
  }
}

class _MapPane extends StatelessWidget {
  const _MapPane({required this.child});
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
    if (session != null && !ownerActionsAllowed || !mounted ||
        !context.read<CityCubit>().enabled ||
        context.read<CityCubit>().state.id != widget.city.id)
      return;
    if (session != null)
      setState(() {
        _busy = true;
        _failed = false;
      });
    final epoch=accessEpoch;
    try {
      final detail = await _repository.detail(
        widget.city.id,
        widget.feature.id,
        session: session,
      );
      if (!mounted || !accessEpochIsCurrent(epoch)) return;
      setState(() {
        _detail = publicGuest ? detail.asPublicRead() : detail;
        _busy = false;
        _failed = false;
      });
      if (ownerActionsAllowed && detail.status == 'researching') {
        if (++_polls <= 40) {
          _timer = Timer(const Duration(seconds: 3), _load);
        } else {
          setState(() => _failed = true);
        }
      }
    } catch (_) {
      if (!mounted || !accessEpochIsCurrent(epoch)) return;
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
        if (!publicGuest && !_busy &&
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
