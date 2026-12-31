import 'package:flutter/widgets.dart';

/// Resolve overlapping 44pt marker hit areas by actual nearest screen centre,
/// not paint order. Ties remain explicit choices, never guessed identities.
List<T> nearestMapTargets<T>(Offset tap, Iterable<T> candidates,
    Offset Function(T) center, {double side = 44, double tiePixels = 1}) {
  final hits = <(T, double)>[];
  for (final candidate in candidates) {
    final location = center(candidate);
    if (!Rect.fromCenter(center: location, width: side, height: side).contains(tap)) continue;
    hits.add((candidate, (location - tap).distance));
  }
  if (hits.isEmpty) return const [];
  hits.sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final hit in hits) if (hit.$2 <= hits.first.$2 + tiePixels) hit.$1];
}

/// Nearest usable point if a selected anchor would be covered by a bottom
/// sheet. A narrow map moves upward; a wide landscape map can use either side.
/// Return null when the already-visible target needs no camera movement.
Offset? mapPreviewVisibleTarget({required Size viewport, required Rect sheet,
    required Offset target, Rect? topControls, double clearance = 120}) {
  final safe = (Offset.zero & viewport).deflate(22);
  final covered = sheet.inflate(22);
  if (!covered.contains(target) || !(Offset.zero & viewport).contains(target)) return null;
  final candidates = <Offset>[
    Offset(target.dx, sheet.top - clearance),
    Offset(sheet.left - 30, target.dy),
    Offset(sheet.right + 30, target.dy),
  ].where((p) => safe.contains(p) && !covered.contains(p) &&
      !(topControls?.inflate(24).contains(p) ?? false)).toList();
  if (candidates.isEmpty) {
    final above = Offset(target.dx, sheet.top - 30);
    if (safe.contains(above) && !covered.contains(above) &&
        !(topControls?.inflate(24).contains(above) ?? false)) return above;
    return null;
  }
  candidates.sort((a,b) => (a-target).distance.compareTo((b-target).distance));
  return candidates.first;
}
