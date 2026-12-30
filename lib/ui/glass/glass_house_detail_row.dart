import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';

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
  });

  final IconData icon;
  final String title;
  final String value;

  /// Shown instead of [value] when it has parts to tap.
  final Widget? content;

  /// Tells what a tap on the row does.
  final IconData? trailing;
  final ResearchFact? provenance;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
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
                Text(
                  title,
                  style: TextStyle(color: colors.secondaryLabel, fontSize: 13),
                ),
                const SizedBox(height: 2),
                content ??
                    Text(
                      value,
                      style: TextStyle(color: colors.label, fontSize: 17),
                    ),
                if (provenance?.needsLabel == true)
                  ResearchProvenance(fact: provenance),
              ],
            ),
          ),
          if (trailing case final trailing?) ...[
            const SizedBox(width: 12),
            Icon(trailing, size: 18, color: colors.secondaryLabel),
          ],
        ],
      ),
    );
    // The names to tap stay separate for screen readers.
    return content == null && provenance?.needsLabel != true
        ? MergeSemantics(child: row)
        : row;
  }
}
