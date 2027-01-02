import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/birds/bird_explorer.dart';
import 'package:steriaf/bloc/birds/birds.dart';

import 'bird_art.dart';
import 'press_feedback.dart';
import 'selected_building_pin.dart';

const birdGreen = Color(0xff007365);

/// Neutral silhouette when the species has no verified artwork.
class BirdGlyph extends StatelessWidget {
  const BirdGlyph({
    super.key,
    this.size = 32,
    this.color = const Color(0xff8795a6),
  });
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _BirdPen(color));
}

class _BirdPen extends CustomPainter {
  const _BirdPen(this.color);
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 48);
    final path = Path()
      ..moveTo(2, 39)
      ..quadraticBezierTo(11, 30, 18, 17)
      ..cubicTo(22, 9, 23, 6, 30, 6)
      ..quadraticBezierTo(36, 6, 39, 12)
      ..lineTo(47, 15)
      ..lineTo(38, 17)
      ..quadraticBezierTo(33, 36, 14, 35)
      ..lineTo(2, 40)
      ..close()
      ..addOval(Rect.fromCircle(center: const Offset(32, 12), radius: 1.9))
      ..moveTo(11, 32)
      ..quadraticBezierTo(20, 31, 29, 20)
      ..quadraticBezierTo(26, 29, 11, 32)
      ..fillType = PathFillType.evenOdd;
    c.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BirdPen old) => color != old.color;
}

class BirdThumbnail extends StatelessWidget {
  const BirdThumbnail(
    this.bird, {
    super.key,
    this.photo = false,
    this.size = 42,
  });
  final BirdSpecies? bird;
  final bool photo;
  final double size;
  @override
  Widget build(BuildContext context) {
    final item = bird;
    final media = photo ? item?.photos.firstOrNull : null;
    final url = media?.preview ?? item?.iconUrl ?? '';
    final art = BirdArt.forSpecies(item?.scientific ?? '', item?.code);
    final stub = art == null
        ? BirdGlyph(size: size)
        : CustomPaint(size: Size.square(size), painter: BirdArtPainter(art));
    if (url.isEmpty) return stub;
    return Image.network(
      url,
      width: size,
      height: size,
      cacheWidth: (size * 3).ceil(),
      fit: BoxFit.contain,
      semanticLabel: media == null
          ? item?.name
          : '${item?.name}, ${media.author}, ${media.license}, ${media.source}',
      errorBuilder: (_, _, _) => stub,
    );
  }
}

class BirdModeSwitch extends StatelessWidget {
  const BirdModeSwitch({
    super.key,
    required this.active,
    required this.supported,
    required this.onChange,
  });
  final bool active, supported;
  final ValueChanged<bool> onChange;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final compact =
        MediaQuery.sizeOf(context).width < 370 ||
        MediaQuery.textScalerOf(context).scale(14) > 16;
    Widget segment(bool bird) {
      final label = bird ? 'Птицы' : 'Здания';
      final selected = active == bird;
      final blocked = bird && !supported;
      final ink = !selected
          ? scheme.onSurfaceVariant
          : !bird
          ? scheme.primary
          : Theme.of(context).brightness == Brightness.dark
          ? const Color(0xff67e1c7)
          : birdGreen;
      final content = SteriaPressable(
        key: ValueKey(bird ? 'bird-mode' : 'building-mode'),
        label: blocked ? 'Птицы. Пока только Таиланд' : label,
        semanticSelected: selected,
        onTap: blocked
            ? null
            : () {
                if (!selected) onChange(bird);
              },
        child: ExcludeSemantics(
          child: Container(
            alignment: Alignment.center,
            height: 38,
            width: compact
                ? 47
                : bird
                ? 87
                : 95,
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              color: selected ? scheme.surface : null,
              borderRadius: BorderRadius.circular(26),
              boxShadow: selected
                  ? const [BoxShadow(color: Colors.black12, blurRadius: 4)]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (bird)
                  BirdGlyph(color: ink, size: compact ? 22 : 18)
                else
                  Icon(
                    CupertinoIcons.building_2_fill,
                    size: compact ? 21 : 16,
                    color: ink,
                  ),
                if (!compact) ...[
                  const SizedBox(width: 4),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 14,
                          letterSpacing: -.25,
                          color: ink,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
      if (!compact && !blocked) return content;
      return Tooltip(
        excludeFromSemantics: true,
        message: blocked ? 'Пока только Таиланд' : label,
        triggerMode: blocked
            ? TooltipTriggerMode.tap
            : TooltipTriggerMode.longPress,
        child: content,
      );
    }

    return Material(
      shape: const StadiumBorder(),
      color: scheme.surfaceContainerHigh.withValues(alpha: .97),
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [segment(false), const SizedBox(width: 1), segment(true)],
        ),
      ),
    );
  }
}

typedef BirdPin = ({LatLng point, BirdSpecies? bird, BirdPlace? place});
typedef BirdCluster = ({Offset offset, List<BirdPin> pins});

/// Fixed pixel cells, then a proximity check against the eight neighbours.
/// Clusters keep the actual first point so a tap never selects a guessed site.
List<BirdCluster> clusterBirds(
  Iterable<BirdPin> pins,
  Offset Function(LatLng) project,
) {
  const d = 53.0;
  final cells = <(int, int), List<BirdCluster>>{};
  final groups = <BirdCluster>[];
  for (final pin in pins) {
    final pos = project(pin.point);
    final x = (pos.dx / d).floor(), y = (pos.dy / d).floor();
    BirdCluster? hit;
    for (var i = x - 1; i <= x + 1 && hit == null; i++) {
      for (var j = y - 1; j <= y + 1 && hit == null; j++) {
        for (final group in cells[(i, j)] ?? const <BirdCluster>[]) {
          if ((group.offset - pos).distanceSquared < d * d) {
            hit = group;
            break;
          }
        }
      }
    }
    if (hit != null) {
      hit.pins.add(pin);
      continue;
    }
    final group = (offset: pos, pins: [pin]);
    (cells[(x, y)] ??= []).add(group);
    groups.add(group);
  }
  return groups;
}

class BirdMarkers extends StatefulWidget {
  const BirdMarkers({
    super.key,
    required this.state,
    required this.nearby,
    required this.onPick,
    this.selected,
    this.selectedPoint,
    this.selectedPlace = false,
  });
  final BirdExplorer state;
  final bool nearby;
  final ValueChanged<List<BirdPin>> onPick;
  final String? selected;
  final LatLng? selectedPoint;
  final bool selectedPlace;
  static List<BirdPin> points(
    BirdExplorer state,
    bool near,
    DateTime now,
    double zoom, {
    bool preferSightings = false,
  }) {
    if (near)
      return [
        for (final p in state.nearby)
          (point: LatLng(p.lat, p.lng), bird: null, place: p),
      ];
    if (state.markers == MapHomeMarkers.none) return [];
    final allowed = {for (final s in state.matching(state.province)) s.code: s};
    final pins = <BirdPin>[];
    final seen = <(String, double, double)>{};
    if (preferSightings ||
        zoom >= 14 ||
        state.notable ||
        state.query.trim().isNotEmpty ||
        state.places.isEmpty) {
      for (final obs in state.recent(now)) {
        final bird = allowed[obs.code];
        if (bird == null || !seen.add((obs.code, obs.lat, obs.lng))) continue;
        pins.add((point: LatLng(obs.lat, obs.lng), bird: bird, place: null));
      }
    } else {
      for (final p in state.places) {
        final bird = allowed[p.topSpecies];
        if (bird == null && state.audioOnly) continue;
        pins.add((point: LatLng(p.lat, p.lng), bird: bird, place: p));
      }
    }
    return pins;
  }

  @override
  State<BirdMarkers> createState() => _BirdMarkersState();
}

class _BirdMarkersState extends State<BirdMarkers> {
  Object? _signature;
  List<BirdPin> _points = const [];
  List<BirdPin> _sightings = const [];
  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final bounds = camera.visibleBounds;
    final state = widget.state;
    final nearby = widget.nearby;
    final selected = widget.selected;
    final selectedPoint = widget.selectedPoint;
    final selectedPlace = widget.selectedPlace;
    final onPick = widget.onPick;
    final today = birdToday;
    // A species selection can come from search at overview zoom. Keep the
    // surrounding sightings available as the card moves between detents.
    final showContext =
        selected != null &&
        !selectedPlace &&
        !nearby &&
        camera.zoom < 14 &&
        state.places.isNotEmpty &&
        !state.notable &&
        state.query.trim().isEmpty;
    // Projection changes on each camera tick. Build the geographical index
    // only when the cached lists, date, zoom band or filters have changed.
    final signature = (
      state.local,
      state.observations,
      state.places,
      state.nearby,
      nearby,
      state.markers,
      state.audioOnly,
      state.notable,
      state.query,
      camera.zoom >= 14,
      showContext,
      today.year,
      today.month,
      today.day,
    );
    if (_signature != signature) {
      _points = BirdMarkers.points(state, nearby, today, camera.zoom);
      _sightings = showContext
          ? BirdMarkers.points(
              state,
              false,
              today,
              camera.zoom,
              preferSightings: true,
            )
          : const [];
      _signature = signature;
    }
    bool visible(BirdPin p) =>
        bounds.contains(p.point) &&
        !(p.point == selectedPoint &&
            (p.place?.id ?? p.bird?.code) == selected);
    final sightings = _sightings.where(visible);
    final pointsInView = sightings.isNotEmpty
        ? sightings
        : _points.where(visible);
    final groups = clusterBirds(pointsInView, camera.latLngToScreenOffset);
    final occupied = <Rect>[];
    final markers = <Marker>[];
    final labelHeight = MediaQuery.textScalerOf(context).scale(12) * 1.35;
    final safe = MediaQuery.paddingOf(context);
    for (final group in groups) {
      final pins = group.pins;
      final pin = pins.first;
      final cluster = pins.length > 1;
      final bird = pin.bird;
      final place = pin.place;
      final label = cluster
          ? '${pins.length} меток'
          : place?.name ?? bird!.name;
      final art = BirdArt.forSpecies(bird?.scientific ?? '', bird?.code);
      final caption = place == null && bird?.translated == true
          ? art?.shortName ?? label
          : label;
      final photo =
          !nearby && !cluster && state.markers == MapHomeMarkers.photos
          ? bird?.photos.firstOrNull
          : null;
      final width = math.min(158.0, camera.size.width * .42);
      final minX = safe.left + width / 2 + 3;
      final maxX = camera.size.width - safe.right - width / 2 - 3;
      final labelShift = maxX < minX
          ? 0.0
          : group.offset.dx.clamp(minX, maxX) - group.offset.dx;
      final rect = Rect.fromCenter(
        center: group.offset + Offset(labelShift, 21 + labelHeight / 2),
        width: width,
        height: labelHeight,
      );
      final showLabel =
          !cluster &&
          (nearby || state.labels) &&
          !occupied.any((r) => r.overlaps(rect));
      if (showLabel) occupied.add(rect);
      final glyph = cluster || nearby
          ? Container(
              width: 39,
              height: 39,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: birdGreen,
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 6),
                ],
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: cluster
                  ? Padding(
                      padding: const EdgeInsets.all(4),
                      child: FittedBox(
                        child: Text(
                          '${pins.length}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    )
                  : const BirdBinoculars(),
            )
          : DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color:
                    art == null && bird?.iconUrl.isEmpty != false ||
                        photo != null
                    ? Colors.white.withValues(alpha: .9)
                    : null,
              ),
              child: BirdThumbnail(bird, photo: photo != null, size: 46),
            );
      markers.add(
        Marker(
          point: pin.point,
          width: width,
          height: 48 + labelHeight * 2,
          rotate: true,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Center(
                child: SteriaPressable(
                  key: ValueKey(
                    'bird-marker-${place?.id ?? bird?.code}-${pin.point}',
                  ),
                  label: label,
                  onTap: () => onPick(pins),
                  child: SizedBox.square(
                    dimension: 46,
                    child: Center(child: glyph),
                  ),
                ),
              ),
              if (showLabel)
                Positioned(
                  top: 45 + labelHeight,
                  left: 2 + labelShift,
                  right: 2 - labelShift,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      // The pin's accessible name is the full species or site.
                      child: Center(child: _BirdCaption(caption)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    if (selectedPoint case final point?) {
      markers.add(
        Marker(
          point: point,
          width: selectedPlace ? 46 : SelectedBuildingPin.size.width,
          height: selectedPlace ? 46 : SelectedBuildingPin.size.height,
          alignment: selectedPlace ? Alignment.center : Alignment.topCenter,
          child: selectedPlace
              ? IgnorePointer(
                  child: Container(
                    key: const ValueKey('bird-selected-place'),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xff0068d9),
                      border: Border.all(width: 2.5, color: Colors.white),
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 7),
                      ],
                    ),
                    child: const BirdBinoculars(),
                  ),
                )
              : const SelectedBuildingPin(key: ValueKey('map-selected-pin')),
        ),
      );
    }
    return MarkerLayer(markers: markers);
  }
}

/// Paint the white outline behind the glyphs, keeping the map visible
/// between words. Both passes use the same type metrics and truncation.
class _BirdCaption extends StatelessWidget {
  const _BirdCaption(this.caption);
  final String caption;

  static const _style = TextStyle(
    fontSize: 12,
    height: 1.25,
    letterSpacing: -.08,
    fontWeight: FontWeight.w600,
  );
  static final _outline = _style.copyWith(
    foreground: Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 3.8,
  );
  static final _ink = _style.copyWith(color: const Color(0xff00544d));

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    alignment: Alignment.center,
    children: [
      for (final style in [_outline, _ink])
        Text(
          caption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
    ],
  );
}

class BirdBinoculars extends StatelessWidget {
  const BirdBinoculars({super.key, this.color = Colors.white});
  final Color color;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size.square(23), painter: _BinoPen(color));
}

class _BinoPen extends CustomPainter {
  const _BinoPen(this.color);
  final Color color;
  @override
  void paint(Canvas c, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.75
      ..color = color;
    for (final mirror in [false, true]) {
      c.save();
      if (mirror) {
        c.translate(23, 0);
        c.scale(-1, 1);
      }
      c.drawCircle(const Offset(6, 15.5), 4.3, pen);
      c.drawPath(
        Path()
          ..moveTo(2, 14)
          ..lineTo(5.4, 5)
          ..quadraticBezierTo(6, 3.5, 8.1, 3.5)
          ..quadraticBezierTo(10.3, 3.5, 10.3, 5.5)
          ..lineTo(10.3, 15.5),
        pen,
      );
      c.restore();
    }
    for (final y in [8.0, 12.0])
      c.drawLine(Offset(10.3, y), Offset(12.7, y), pen);
  }

  @override
  bool shouldRepaint(_BinoPen old) => old.color != color;
}
