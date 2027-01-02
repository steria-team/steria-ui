import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:steriaf/bloc/birds/bird_explorer.dart';
import 'package:steriaf/bloc/birds/birds.dart';
import 'package:steriaf/bloc/map/geo_location.dart';

import 'bird_markers.dart';
import 'selected_building_pin.dart';
import 'steria_sheet.dart';

enum BirdPanel { none, search, filters, nearby, catalogue, regions, cluster }

/// Only one of the map's panels can own input at once. Reuse the host and
/// controller across changes to keep the real drag and spring interaction.
class BirdFlow extends ChangeNotifier with WidgetsBindingObserver {
  BirdFlow(this.data, this.camera, this.move, this.locate) {
    WidgetsBinding.instance.addObserver(this);
    data.addListener(notifyListeners);
    sheet.addListener(_detent);
    sheet.height.addListener(_height);
    data.loadMap();
  }
  final BirdExplorer data;
  final MapCamera Function() camera;
  final void Function(LatLng, double) move;
  final Future<GeoFix> Function() locate;
  final sheet = SteriaSheetController();
  final occupied = ValueNotifier(0.0);
  final input = TextEditingController();
  final focus = FocusNode();
  BirdPanel panel = BirdPanel.none;
  BirdSpecies? bird;
  BirdPlace? place;
  String? selectionRegion;
  LatLng? selectedPoint, selectionOrigin;
  List<BirdPin> choices = const [];
  String searchRegion = '';
  BirdPanel _catalogueOrigin = BirdPanel.none;
  bool _regionsFromSearch = false;
  double available = 0, bottom = 0, safeTop = 0;
  // Leave space for the toolbar, map controls, credits and nearby pins
  // even when a short portrait viewport cannot fit the whole list.
  static double nearbyHeight(double available) =>
      (available - 240).clamp(240.0, 442.0);
  bool expanded = false;
  bool _disposed = false;
  bool get detail => bird != null || place != null;
  bool get open => detail || panel != BirdPanel.none;
  bool get near =>
      panel == BirdPanel.nearby ||
      place != null && data.nearby.any((p) => p.id == place!.id);
  bool get showBar =>
      !detail &&
      (panel == BirdPanel.none ||
          panel == BirdPanel.filters ||
          panel == BirdPanel.search && !expanded);
  bool get national =>
      panel == BirdPanel.search && expanded && data.query.trim().isNotEmpty;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _disposed) return;
    // No timer while the PWA is hidden. Each source checks its own age.
    data.loadMap();
    if (national) data.loadCatalogue('TH');
    if (panel == BirdPanel.catalogue && data.region != null)
      data.loadCatalogue(data.region!);
    if (panel == BirdPanel.regions) data.loadRegions();
    if (panel == BirdPanel.nearby && data.refreshNearby()) _location++;
  }

  void _height() {
    if (!_disposed && !detail)
      occupied.value = available * sheet.heightFraction + bottom;
  }

  void detailHeight(double value) {
    if (!_disposed && detail) occupied.value = value;
  }

  void _detent() {
    if (_disposed || sheet.detent == SteriaSheetDetent.closed) return;
    expanded = sheet.detent == SteriaSheetDetent.full;
    if (panel == BirdPanel.search && expanded) {
      if (national) data.loadCatalogue('TH');
      if (!national) data.loadRegions();
    }
    notifyListeners();
  }

  /// A semantic button can temporarily move the web editor's native focus.
  /// Reopen the actual EditableText connection, not just its FocusNode, when
  /// the user explicitly opens or clears search.
  void requestSearchKeyboard() {
    if (_disposed ||
        (panel != BirdPanel.search && panel != BirdPanel.catalogue))
      return;
    final editor = focus.context?.findAncestorStateOfType<EditableTextState>();
    if (editor != null && editor.mounted) {
      editor.requestKeyboard();
    } else {
      focus.requestFocus();
    }
  }

  void clearSearch() {
    if (_disposed ||
        (panel != BirdPanel.search && panel != BirdPanel.catalogue))
      return;
    // A native DOM input can retain browser focus while the underlying Web
    // editing strategy loses the old connection after its clear action. Close
    // and reopen that connection in the same explicit user gesture instead
    // of merely refocusing a detached proxy. Native apps retain their IME.
    if (kIsWeb) {
      focus.unfocus();
      FocusManager.instance.applyFocusChangesIfNeeded();
    }
    input.clear();
    setQuery('');
    requestSearchKeyboard();
    if (kIsWeb) FocusManager.instance.applyFocusChangesIfNeeded();
  }

  void setQuery(String value) {
    if (panel == BirdPanel.none) show(BirdPanel.search);
    data.change(() => data.query = value);
    if (national) data.loadCatalogue('TH');
  }

  void show(BirdPanel next) {
    if (_disposed) return;
    if (next != BirdPanel.nearby) _location++;
    if (next != BirdPanel.search) focus.unfocus();
    if (panel == BirdPanel.nearby && next != panel) data.cancelNearby();
    if (next == BirdPanel.regions) {
      _regionsFromSearch = panel == BirdPanel.search;
      searchRegion = '';
      data.loadRegions();
    }
    if (next == BirdPanel.catalogue &&
        panel != BirdPanel.regions &&
        panel != BirdPanel.catalogue) {
      _catalogueOrigin = panel;
      data.region = null;
      input.clear();
      data.query = '';
    }
    if (next == BirdPanel.search && panel != next) data.region = null;
    // Returning from the region picker can reveal an old, previously
    // hidden catalogue. Revalidate on entry even without another resume.
    if (next == BirdPanel.catalogue && data.region != null) {
      data.loadCatalogue(data.region!);
    } else if (next == BirdPanel.catalogue || next == BirdPanel.search) {
      data.loadMap();
    }
    panel = next;
    bird = null;
    place = null;
    selectedPoint = null;
    if (next == BirdPanel.search ||
        next == BirdPanel.nearby ||
        next == BirdPanel.cluster) {
      sheet.showMedium();
    } else {
      sheet.showFull();
    }
  }

  void close() {
    focus.unfocus();
    data.cancelNearby();
    if (panel != BirdPanel.none && sheet.isOpen) {
      sheet.dismiss();
    } else {
      reset();
    }
  }

  void reset() {
    if (_disposed) return;
    _location++;
    data.cancelNearby();
    focus.unfocus();
    input.clear();
    data.query = '';
    data.region = null;
    _catalogueOrigin = BirdPanel.none;
    _regionsFromSearch = false;
    choices = const [];
    bird = null;
    place = null;
    selectedPoint = null;
    panel = BirdPanel.none;
    expanded = false;
    occupied.value = 0;
    notifyListeners();
  }

  bool back() {
    if (panel == BirdPanel.regions) {
      if (_regionsFromSearch) {
        show(BirdPanel.search);
        sheet.showFull();
      } else {
        show(BirdPanel.catalogue);
      }
    } else if (panel == BirdPanel.catalogue &&
        data.region != null &&
        _catalogueOrigin != BirdPanel.search) {
      chooseRegion(null);
    } else if (panel == BirdPanel.catalogue &&
        _catalogueOrigin != BirdPanel.none) {
      input.clear();
      data.query = '';
      data.region = null;
      show(_catalogueOrigin);
      if (_catalogueOrigin == BirdPanel.search) sheet.showFull();
      if (_catalogueOrigin == BirdPanel.nearby) data.refreshNearby();
    } else if (panel == BirdPanel.search && expanded) {
      sheet.showMedium();
    } else {
      close();
    }
    return true;
  }

  void chooseRegion(String? code) {
    if (_regionsFromSearch) _catalogueOrigin = BirdPanel.search;
    data.selectRegion(code);
    input.clear();
    data.query = '';
    show(BirdPanel.catalogue);
  }

  Future<void> aroundMe() async {
    final token = ++_location;
    try {
      final fix = await locate();
      if (_disposed || token != _location) return;
      if (!fix.isValid) throw GeoFailure.unavailable;
      changeFix(fix);
      move(fix.point, fix.accuracy > 100 ? 14 : 16);
    } catch (_) {
      if (!_disposed && token == _location) {
        show(BirdPanel.nearby);
        data.locationError();
      }
    }
  }

  int _location = 0;
  GeoFix? fix;

  void changeFix(GeoFix value) {
    fix = value;
    notifyListeners();
  }

  Future<void> findPlaces({LatLng? point, bool manual = false}) async {
    final token = ++_location;
    show(BirdPanel.nearby);
    if (point != null) {
      await data.around(point, data.radius, fromMap: manual);
    } else {
      await data.locate(() async {
        final fix = await locate();
        if (!fix.isValid) throw GeoFailure.unavailable;
        if (!_disposed && token == _location && panel == BirdPanel.nearby)
          changeFix(fix);
        return fix.point;
      });
    }
    if (_disposed ||
        token != _location ||
        panel != BirdPanel.nearby ||
        data.origin == null)
      return;
    _revealPlaces();
  }

  Future<void> radius(int km) async {
    final point = data.origin;
    if (point == null) {
      data.change(() => data.radius = km);
      return;
    }
    final token = ++_location;
    await data.around(point, km, fromMap: data.manual);
    if (!_disposed && token == _location && panel == BirdPanel.nearby)
      _revealPlaces();
  }

  // Use the visible portion between the map toolbar and the *settled* medium
  // sheet even if a cached answer arrives before its first animation frame.
  void _revealPlaces() {
    final pos = camera();
    final origin = data.origin;
    if (origin == null || pos.size.height < 480 || data.nearbyFailed) return;
    final covered = nearbyHeight(pos.size.height - safeTop - 8)
        .clamp(0.0, (pos.size.height - safeTop - 8) * .66);
    final top = safeTop + 98;
    final bottom = covered + 86;
    if (pos.size.height - top - bottom < 36 || pos.size.width < 140) return;
    final points = [
      origin,
      for (final p in data.nearby.take(3)) LatLng(p.lat, p.lng),
    ];
    final usable = Rect.fromLTRB(
      44,
      top,
      pos.size.width - 44,
      pos.size.height - bottom,
    );
    if (points.every((p) => usable.contains(pos.latLngToScreenOffset(p))))
      return;
    final fit = CameraFit.coordinates(
      coordinates: points,
      padding: EdgeInsets.fromLTRB(46, top, 46, bottom),
      maxZoom: 16.5,
      minZoom: 10,
    ).fit(pos);
    move(fit.center, fit.zoom);
  }

  void pick(List<BirdPin> pins) {
    if (pins.length == 1) {
      final pin = pins.first;
      if (pin.place != null)
        openPlace(pin.place!);
      else if (pin.bird != null)
        _select(pin.bird!, null, data.province, pin.point);
      return;
    }
    final pos = camera();
    if (pos.zoom < 18.99 && pins.any((p) => p.point != pins.first.point)) {
      move(pins.first.point, pos.zoom + 2);
    } else {
      choices = pins;
      show(BirdPanel.cluster);
    }
  }

  void _select(
    BirdSpecies? species,
    BirdPlace? hotspot,
    String region,
    LatLng? target,
  ) {
    focus.unfocus();
    data.cancelNearby();
    _location++;
    selectionRegion = region;
    selectedPoint = target;
    selectionOrigin = camera().center;
    bird = species;
    place = hotspot;
    panel = BirdPanel.none;
    if (sheet.isOpen) sheet.dismiss();
    input.clear();
    data.query = '';
    occupied.value = 0;
    if (target != null) {
      final pos = camera();
      final point = pos.latLngToScreenOffset(target);
      final size = pos.size;
      // A bird pin is anchored at its tip. Keep its top below the city
      // switch when selecting a result, without reframing on collapse.
      final minY = species == null
          ? 95.0
          : safeTop +
                (safeTop >= 40 ? 8 : 12) +
                46 +
                SelectedBuildingPin.size.height +
                8;
      if (point.dy > size.height * .39 ||
          point.dy < minY ||
          point.dx < 34 ||
          point.dx > size.width - 34) {
        final center = pos.screenOffsetToLatLng(
          point +
              Offset(
                0,
                math.min(size.height * .45, math.max(size.height * .24, minY)),
              ),
        );
        move(center, pos.zoom);
      }
    }
    notifyListeners();
  }

  void openSpecies(BirdSpecies species, {String? region}) {
    final source = region ?? (detail ? selectionRegion : null) ?? data.province;
    final bounds = camera().visibleBounds;
    final observations = data
        .recent(birdToday)
        .where((o) => o.code == species.code);
    final visible = observations
        .where((o) => bounds.contains(LatLng(o.lat, o.lng)))
        .firstOrNull;
    final location = data.places
        .where(
          (p) =>
              p.topSpecies == species.code &&
              bounds.contains(LatLng(p.lat, p.lng)),
        )
        .firstOrNull;
    final any = observations.firstOrNull;
    final target = visible != null
        ? LatLng(visible.lat, visible.lng)
        : location != null
        ? LatLng(location.lat, location.lng)
        : any != null
        ? LatLng(any.lat, any.lng)
        : null;
    // A catalogue entry from another province must not select a local sighting.
    _select(
      species,
      null,
      source,
      source == data.province || source == 'TH' ? target : null,
    );
  }

  void openPlace(BirdPlace p) => _select(
    null,
    p,
    p.region.isEmpty ? data.province : p.region,
    LatLng(p.lat, p.lng),
  );

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    occupied.dispose();
    sheet.dispose();
    input.dispose();
    focus.dispose();
    data.removeListener(notifyListeners);
    data.dispose();
    super.dispose();
  }
}
