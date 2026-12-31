import 'dart:math' as math;

import 'package:steriaf/bloc/house/house.dart';

/// Phones get a 4:3 real-photo area. Wider cards keep a bounded image height.
double discoveryPhotoHeight(double width) => math.min(320, width * .75);

/// Canonical facts are authoritative. Preserve the existing stored year on
/// legacy dataset rows, but never invent a year from a map label.
String discoveryYear(HouseData house) {
  if (!house.hasCanonicalFacts) return house.year?.trim() ?? '';
  final fact = house.accuracy('years')!;
  return !fact.conflict &&
          fact.value?.trim().isNotEmpty == true &&
          const {
            BuildingFactConfidence.verified,
            BuildingFactConfidence.sourceReported,
            BuildingFactConfidence.aiFound,
          }.contains(fact.confidence)
      ? fact.value!.trim()
      : '';
}
