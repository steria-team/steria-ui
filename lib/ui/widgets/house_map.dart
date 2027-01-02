import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/app_version.dart';
import 'package:steriaf/bloc/city/city_identity.dart';
import 'package:steriaf/bloc/house/house.dart';

import 'map_basemap.dart';
export 'osm_tiles.dart' show darkMapFilter;
import 'map_hit_target.dart';
import 'press_feedback.dart';
import 'steria_feedback.dart';
import 'selected_building_pin.dart';

/// A map with [house] in the middle and its numbered neighbours around it.
///
/// One finger scrolls the page the map is on, two fingers move and zoom the
/// map.
class HouseMap extends StatefulWidget {
  const HouseMap({
    super.key,
    required this.house,
    required this.nearby,
    required this.accent,
    required this.onOpen,
    this.sheet = false,
  });

  /// Inside the sheet of a building the pin is the one of the map behind it.
  final bool sheet;

  /// Must have coordinates.
  final HouseData house;
  final List<NearbyHouse> nearby;
  final Color accent;
  final ValueChanged<HouseData> onOpen;

  static const height = 260.0;

  @override
  State<HouseMap> createState() => _HouseMapState();
}

class _HouseMapState extends State<HouseMap> {
  static const _minZoom = 10.0;
  static const _maxZoom = 18.0;

  /// Room for the markers between the outermost neighbour and the edge.
  static const _margin = 44.0;

  final _map = MapController();
  BasemapSnapshot? _basemapSnapshot;
  int _basemapRetryGeneration = 0;
  bool _basemapRetrying = false;
  void _onBasemapSnapshot(BasemapSnapshot value) {
    if (!mounted) return;
    setState(() {
      if (value.ready || value.failed || value.style == SteriaMapStyle.osm ||
          _basemapSnapshot?.style != value.style || _basemapSnapshot?.dark != value.dark) {
        _basemapRetrying = false;
      }
      _basemapSnapshot = value;
    });
  }
  final _mapKey = GlobalKey();
  Offset? _markerTapOffset;
  int _pointerRevision = 0;
  double _zoomAtStart = 0;

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  static LatLng _point(HouseData house) => LatLng(house.lat!, house.lon!);

  /// The closest zoom at which every neighbour is in sight.
  double _zoomToFit(Size size) {
    const crs = Epsg3857();
    final center = crs.latLngToOffset(_point(widget.house), 0);
    var zoom = 17.45;
    for (final item in widget.nearby) {
      final away = crs.latLngToOffset(_point(item.house), 0) - center;
      for (final (distance, room) in [
        (away.dx.abs(), size.width / 2 - _margin),
        (away.dy.abs(), size.height / 2 - 52),
      ]) {
        if (distance > 0) {
          zoom = math.min(zoom, math.log(room / distance) / math.ln2);
        }
      }
    }
    // Just below the half the tiles are drawn at their largest, which keeps
    // the street names readable.
    return math.max(_minZoom, (zoom - 0.45).floorToDouble() + 0.45);
  }

  void _onScale(ScaleUpdateDetails details) {
    if (details.pointerCount < 2) return;
    final camera = _map.camera;
    final zoom = (_zoomAtStart + math.log(details.scale) / math.ln2).clamp(
      _minZoom,
      _maxZoom,
    );
    final center = camera.focusedZoomCenter(
      details.localFocalPoint - details.focalPointDelta,
      zoom,
    );
    _map.move(
      camera.unprojectAtZoom(
        camera.projectAtZoom(center, zoom) - details.focalPointDelta,
        zoom,
      ),
      zoom,
    );
  }

  void _openMarker(NearbyHouse item) {
    final tap = _markerTapOffset;
    if (tap == null) { widget.onOpen(item.house); return; }
    final camera = _map.camera;
    final nearest = nearestMapTargets(tap, widget.nearby,
        (other) => camera.latLngToScreenOffset(_point(other.house)));
    if (nearest.length > 1) {
      showSteriaNotice(context, 'Несколько зданий в этой точке. Выберите точное здание в списке соседних.');
      return;
    }
    widget.onOpen(nearest.isEmpty ? item.house : nearest.single.house);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final style = context.watch<AppearanceCubit?>()?.state.mapStyle ?? SteriaMapStyle.osm;
    final vectorReady = basemapReady(_basemapSnapshot, style, dark);
    final mapFailed = basemapFailed(_basemapSnapshot, style, dark);
    return RepaintBoundary(
      child: SizedBox(
        height: HouseMap.height,
        child: RawGestureDetector(
          gestures: {
            _TwoFingerRecognizer:
                GestureRecognizerFactoryWithHandlers<_TwoFingerRecognizer>(
                  _TwoFingerRecognizer.new,
                  (recognizer) => recognizer
                    ..onStart = ((_) => _zoomAtStart = _map.camera.zoom)
                    ..onUpdate = _onScale,
                ),
          },
          child: LayoutBuilder(
            builder: (context, constraints) => Listener(
              key: _mapKey,
              onPointerDown: (event) { _pointerRevision++; _markerTapOffset = event.localPosition; },
              onPointerUp: (event) {
                _markerTapOffset = event.localPosition;
                final revision = _pointerRevision;
                Future.microtask(() { if (_pointerRevision == revision) _markerTapOffset = null; });
              },
              onPointerCancel: (_) => _markerTapOffset = null,
              child: FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: _point(widget.house),
                initialZoom: _zoomToFit(constraints.biggest),
                backgroundColor: dark
                    ? const Color(0xFF22252B)
                    : const Color(0xFFE6E4DF),
                backgroundGridOptions: null,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.none,
                ),
              ),
              children: [
                MapBasemap(style: style, dark: dark, legacyDark: dark,
                  retinaMode: MediaQuery.devicePixelRatioOf(context) > 1,
                  retryGeneration: _basemapRetryGeneration,
                  onSnapshot: _onBasemapSnapshot,
                ),
                MarkerLayer(
                  markers: [
                    // The nearest one is on top of the others.
                    for (final (i, item)
                        in widget.nearby.indexed.toList().reversed)
                      Marker(
                        point: _point(item.house),
                        width: 44,
                        height: 44,
                        child: SteriaPressable(
                          key: ValueKey('nearby-map-marker-$i'),
                          label: item.house.name,
                          onTap: () => _openMarker(item),
                          scale: 1, highlight: true,
                          child: Center(child: ExcludeSemantics(
                            child: HouseNumber(i + 1, color: widget.accent),
                          )),
                        ),
                      ),
                    Marker(
                      point: _point(widget.house),
                      width: widget.sheet ? SelectedBuildingPin.size.width : 46,
                      height: widget.sheet ? SelectedBuildingPin.size.height : 46,
                      // The tip of the pin points at the building.
                      alignment: Alignment.topCenter,
                      child: widget.sheet ? const SelectedBuildingPin() : IgnorePointer(
                        child: Icon(
                          Icons.location_on,
                          size: 46,
                          color: const Color(0xFFE5372B),
                          shadows: const [
                            Shadow(color: Colors.white, blurRadius: 3),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (mapFailed || _basemapRetrying) Align(alignment: Alignment.topCenter,
                  child: Material(child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_basemapRetrying ? 'Восстанавливаем стиль карты…' : mapStyleUnavailable,
                          textAlign: TextAlign.center),
                      TextButton(
                        key: const ValueKey('nearby-map-style-retry'),
                        onPressed: _basemapRetrying ? null : () => setState(() {
                          _basemapRetrying = true;
                          _basemapRetryGeneration++;
                        }),
                        child: const Text('Повторить загрузку карты'),
                      ),
                    ]),
                  ))),
                Align(
                  alignment: Alignment.bottomRight,
                  child: _MapCredit(nyc: widget.house.cityId == 'nyc', vector: vectorReady),
                ),
              ],
            )),
          ),
        ),
      ),
    );
  }
}


/// Links a neighbour on the map with its line in the list.
class HouseNumber extends StatelessWidget {
  const HouseNumber(this.number, {super.key, required this.color});

  final int number;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Text(
        '$number',
        textScaler: TextScaler.noScaling,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          height: 1,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// The licence of the map requires this on the map itself.
class _MapCredit extends StatelessWidget {
  const _MapCredit({this.nyc = false, this.vector = false});
  final bool nyc, vector;

  @override
  Widget build(BuildContext context) {
    Widget credit(String label, Uri url) => SteriaPressable(
      link: true, scale: 1, highlight: true,
      onTap: () => launchUrl(url),
      child: Container(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        color: const Color(0xCCFFFFFF),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Center(widthFactor: 1, heightFactor: 1, child: Text(
          label,
          style: const TextStyle(color: Color(0xFF1A4F9C), fontSize: 11),
        )),
      ),
    );
    return nyc || vector
        ? Wrap(
            alignment: WrapAlignment.end,
            children: [
              if (nyc) credit(NycSources.credit, NycSources.footprints),
              if (vector) credit('OpenFreeMap', Uri.parse('https://openfreemap.org/')),
              if (vector) credit('© OpenMapTiles', Uri.parse('https://www.openmaptiles.org/')),
              credit(mapCredit, mapCreditPage),
            ],
          )
        : credit(mapCredit, mapCreditPage);
  }
}

/// Takes over from the scrolling page as soon as a second finger lands.
class _TwoFingerRecognizer extends ScaleGestureRecognizer {
  int _fingers = 0;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    if (++_fingers == 2) resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    // One finger never wins: it belongs to the page.
    if (_fingers >= 2 || event is! PointerMoveEvent) super.handleEvent(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _fingers = 0;
    super.didStopTrackingLastPointer(pointer);
  }
}
