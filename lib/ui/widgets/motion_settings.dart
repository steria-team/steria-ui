import 'press_feedback.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

/// Apply the same motion policy to regular pages, routes and shared widgets.
/// Essential loading indicators and manual gestures are not disabled.
class MotionScope extends StatelessWidget {
  const MotionScope({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final enabled = context.select((AppearanceCubit c) => c.state.animations);
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        disableAnimations: media.disableAnimations || !enabled,
      ),
      child: child,
    );
  }
}

class MotionSettings extends StatelessWidget {
  const MotionSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<AppearanceCubit>();
    final colors = Theme.of(context).extension<GlassColors>();
    const title = 'Анимации интерфейса';
    const subtitle =
        'Настройки уменьшения движения устройства имеют приоритет.';
    if (colors == null) {
      return SwitchListTile(
        key: const ValueKey('motion-switch'),
        title: const Text(title),
        subtitle: const Text(subtitle),
        value: appearance.state.animations,
        onChanged: appearance.setAnimations,
      );
    }
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: colors.label,
                      fontSize: 17,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: colors.secondaryLabel,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SteriaSwitchFeedback(child: CupertinoSwitch(
              key: const ValueKey('motion-switch'),
              value: appearance.state.animations,
              activeTrackColor: colors.accent,
              onChanged: appearance.setAnimations,
            )),
          ],
        ),
      ),
    );
  }
}
