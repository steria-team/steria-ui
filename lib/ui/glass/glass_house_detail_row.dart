import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';

import 'glass_theme.dart';

class GlassHouseDetailRow extends StatelessWidget {
  const GlassHouseDetailRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    this.content,
    this.trailing,
    this.provenance,
    this.accuracy,
    this.showAccuracyBadge = true,
  });

  final IconData icon;
  final String title;
  final String value;

  /// Shown instead of [value] when it has parts to tap.
  final Widget? content;

  /// Tells what a tap on the row does.
  final IconData? trailing;
  final ResearchFact? provenance;
  final BuildingFact? accuracy;
  final bool showAccuracyBadge;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    // The cat alone stands at the end of the row and leaves the text as it is.
    final compact = showAccuracyBadge &&
        accuracy != null && FactAccuracyBadge.compact(accuracy!);
    final row = Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: colors.accent),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (accuracy case final evidence? when showAccuracyBadge && !compact)
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: colors.secondaryLabel,
                          fontSize: 13,
                        ),
                      ),
                      FactAccuracyBadge(field: title, fact: evidence),
                    ],
                  )
                else ...[
                  Text(
                    title,
                    style: TextStyle(
                      color: colors.secondaryLabel,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                content ??
                    Text(
                      value.isNotEmpty || accuracy == null
                          ? value
                          : 'Пока неизвестно',
                      style: TextStyle(color: colors.label, fontSize: 17),
                    ),
                if (!showAccuracyBadge && accuracy != null)
                  FactStatusText(fact: accuracy!),
                if (accuracy == null && provenance?.needsLabel == true)
                  ResearchProvenance(fact: provenance),
              ],
            ),
          ),
          if (compact) ...[
            const SizedBox(width: 4),
            FactAccuracyBadge(field: title, fact: accuracy!),
          ],
          if (trailing case final trailing?) ...[
            const SizedBox(width: 12),
            Icon(trailing, size: 18, color: colors.secondaryLabel),
          ],
        ],
      ),
    );
    // The names to tap stay separate for screen readers.
    return content == null && accuracy == null && provenance?.needsLabel != true
        ? MergeSemantics(child: row)
        : row;
  }
}
