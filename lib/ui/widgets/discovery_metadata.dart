import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';

/// Phones get a 4:3 real-photo area. Wider cards keep a bounded image height.
double discoveryPhotoHeight(double width) => math.min(320, width * .75);

/// Canonical facts are authoritative. Preserve the existing stored year on
/// legacy dataset rows, but never invent a year from a map label.
String discoveryYear(HouseData house) {
  if (!house.hasCanonicalFacts) return house.year?.trim() ?? '';
  final fact = house.accuracy('years')!;
  return fact.value?.trim().isNotEmpty == true &&
          const {
            BuildingFactConfidence.verified,
            BuildingFactConfidence.sourceReported,
            BuildingFactConfidence.aiFound,
          }.contains(fact.confidence)
      ? fact.value!.trim()
      : '';
}

/// A compact, honest summary for both designs. The detailed per-field
/// sources remain in the real building card, not inferred across fields.
Widget? discoveryEvidence(BuildContext context, HouseData house) {
  Widget label(String text) => Text(
    text,
    style: TextStyle(
      color:
          Theme.of(context).extension<GlassColors>()?.secondaryLabel ??
          Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: 12,
      fontWeight: FontWeight.w600,
    ),
  );
  if (house.hasCanonicalFacts &&
      house.buildingFacts.values.any((fact) => fact.conflict)) {
    return label('Есть разночтения в сведениях');
  }
  final hasSnippet = house.hasCanonicalFacts
      ? house.buildingFacts.values.any((fact) => fact.searchSnippet)
      : house.researchFacts.values.any(
          (fact) => fact.aiFound && fact.searchSnippet,
        );
  if (hasSnippet) return label('В выдаче Яндекса · не проверено');
  if (house.hasAiFound) return const AiFoundBadge();
  if (house.hasSourceReported) return const SourceReportedBadge();
  if (house.hasCanonicalFacts) {
    if (house.buildingFacts.values.any(
      (fact) =>
          fact.value != null &&
          fact.confidence == BuildingFactConfidence.verified,
    )) {
      return label('Есть проверенные сведения');
    }
    if (house.buildingFacts.values.any(
      (fact) =>
          fact.value != null &&
          fact.confidence == BuildingFactConfidence.mapDerived,
    )) {
      return label('Данные карты · не проверено');
    }
  }
  return null;
}
