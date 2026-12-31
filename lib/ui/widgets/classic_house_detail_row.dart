import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';

/// A real row of the classic building details, reusable with local data.
class ClassicHouseDetailRow extends StatelessWidget {
  const ClassicHouseDetailRow({
    super.key,
    required this.title,
    this.value,
    this.content,
    this.provenance,
    this.accuracy,
    this.stacked = false,
    this.showAccuracyBadge = true,
  });

  final String title;
  final String? value;
  final Widget? content;
  final ResearchFact? provenance;
  final BuildingFact? accuracy;
  final bool stacked;
  final bool showAccuracyBadge;

  @override
  Widget build(BuildContext context) {
    final text = value?.isNotEmpty == true ? value! : 'Пока неизвестно';
    if (accuracy == null && value?.isNotEmpty != true)
      return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = dark ? Colors.white70 : Colors.black54;
    final foreground = dark ? Colors.white : Colors.black;
    if (accuracy != null || stacked) {
      final compact = showAccuracyBadge &&
          accuracy != null && FactAccuracyBadge.compact(accuracy!);
      final body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            children: [
              Text(title, style: TextStyle(color: label, fontSize: 14)),
              if (accuracy case final evidence? when showAccuracyBadge && !compact)
                FactAccuracyBadge(
                  field: title.replaceFirst(RegExp(r':$'), ''),
                  fact: evidence,
                ),
            ],
          ),
          if (accuracy == null)
            ResearchProvenance.wrap(
              provenance,
              content ??
                  Text(text, style: TextStyle(color: foreground, fontSize: 16)),
            )
          else
            content ??
                Text(text, style: TextStyle(color: foreground, fontSize: 16)),
          if (!showAccuracyBadge && accuracy != null)
            FactStatusText(fact: accuracy!),
        ],
      );
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: compact
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: body),
                  const SizedBox(width: 4),
                  FactAccuracyBadge(
                    field: title.replaceFirst(RegExp(r':$'), ''),
                    fact: accuracy!,
                  ),
                ],
              )
            : body,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(title, style: TextStyle(color: label, fontSize: 14)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ResearchProvenance.wrap(
              provenance,
              content ??
                  Text(text, style: TextStyle(color: foreground, fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }
}
