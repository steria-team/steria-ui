import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';

import 'press_feedback.dart';

/// One preference shared by the old settings screens and the map's sheet.
class MapHomeSwitch extends StatelessWidget {
  const MapHomeSwitch({super.key, this.onDisabled});

  final VoidCallback? onDisabled;
  static const title = 'Новый главный экран';
  static const subtitle = 'Карта при входе, поиск внизу';

  @override
  Widget build(BuildContext context) {
    final enabled = context.select((AppearanceCubit c) => c.state.mapHome);
    final palette = Theme.of(context).colorScheme;
    void change(bool value) {
      context.read<AppearanceCubit>().setMapHome(value);
      if (!value) onDisabled?.call();
    }

    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 10),
        child: Row(
          children: [
            const Icon(CupertinoIcons.device_phone_portrait, size: 20),
            const SizedBox(width: 13),
            Expanded(
              child: GestureDetector(
                onTap: () => change(!enabled),
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(fontSize: 17, color: palette.onSurface),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 13,
                        color: palette.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            SteriaSwitchFeedback(
              child: CupertinoSwitch(
                key: const ValueKey('map-home-switch'),
                value: enabled,
                onChanged: change,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
