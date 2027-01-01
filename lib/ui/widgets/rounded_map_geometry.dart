import 'dart:math' as math;
import 'package:latlong2/latlong.dart';

/// Render-only quadratic corner rounding; the original rings remain unchanged.
/// Closed input stays closed, the ring orientation and tiny sides are preserved.
List<LatLng> roundedMapRing(List<LatLng> ring) {
  if (ring.length < 4) return ring;
  final closed = ring.first == ring.last;
  final count = closed ? ring.length - 1 : ring.length;
  if (count < 3) return ring;
  final output = <LatLng>[];
  const meters = 111320.0;
  for (var i = 0; i < count; i++) {
    final a = ring[(i + count - 1) % count];
    final b = ring[i];
    final c = ring[(i + 1) % count];
    final scale = meters * math.cos(b.latitude * math.pi / 180);
    if (scale.abs() < 1e-6) { output.add(b); continue; }
    final ax = (a.longitude - b.longitude) * scale;
    final ay = (a.latitude - b.latitude) * meters;
    final cx = (c.longitude - b.longitude) * scale;
    final cy = (c.latitude - b.latitude) * meters;
    final al = math.sqrt(ax * ax + ay * ay);
    final cl = math.sqrt(cx * cx + cy * cy);
    if (al < 1e-6 || cl < 1e-6 || (ax * cx + ay * cy) / (al * cl) < -.94) {
      output.add(b);
      continue;
    }
    final d = math.min(3.5, math.min(.3 * al, .3 * cl));
    // At t ∈ [0,1], the quadratic curve has control point b.
    for (var k = 0; k <= 4; k++) {
      final t = k / 4.0;
      final p = (1 - t) * (1 - t) * d / al;
      final q = t * t * d / cl;
      output.add(LatLng(b.latitude + (p * ay + q * cy) / meters,
          b.longitude + (p * ax + q * cx) / scale));
    }
  }
  if (output.length < 3) return ring;
  if (closed) output.add(output.first);
  return List.unmodifiable(output);
}

/// Cache by the immutable input ring list identity, not by feature id; a new
/// viewport snapshot with amended geometry recomputes its own display rings.
class RoundedMapGeometry {
  final _cache = Expando<List<List<List<LatLng>>>>();
  List<List<List<LatLng>>> forDisplay(List<List<List<LatLng>>> rings) =>
      _cache[rings] ??= List.unmodifiable([
        for (final part in rings) List<List<LatLng>>.unmodifiable([
          for (final ring in part) roundedMapRing(ring),
        ]),
      ]);
}
