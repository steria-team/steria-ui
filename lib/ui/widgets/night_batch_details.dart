import 'package:flutter/material.dart';
import 'package:steriaf/bloc/map/night_pilot.dart';

/// Compact, safe status of each exact server-owned item; no raw error bodies,
/// no automatically generated or reconstructed result.
class NightBatchDetails extends StatelessWidget {
  const NightBatchDetails({
    super.key,
    required this.batch,
    this.showReason = true,
  });
  final NightPilotBatch batch;
  final bool showReason;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(batch.title, style: const TextStyle(fontWeight: FontWeight.w600)),
        if (showReason && batch.terminal && batch.reason != null)
          Text(nightStopMessage(batch.reason)),
        for (final (index, item) in batch.items.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${index + 1}. ${item.label}',
                  style: theme.textTheme.bodySmall,
                ),
                Text(item.statusLabel(terminal: batch.terminal)),
                if (nightItemReason(item.reason) case final String reason)
                  Text(reason, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
      ],
    );
  }
}
