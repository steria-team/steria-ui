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
