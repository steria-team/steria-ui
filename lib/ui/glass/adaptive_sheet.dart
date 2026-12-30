import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'glass_surface.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';

/// Regular glass, not clear glass, for text-rich sheets. Keep an explicit
/// accessible dismiss control as well as the familiar drag gesture.
Future<T?> showSteriaSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final glass = Theme.of(context).extension<GlassColors>() != null;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: !glass,
    useSafeArea: true,
    backgroundColor: glass ? Colors.transparent : null,
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : AnimationStyle(
            duration: const Duration(milliseconds: 300),
            reverseDuration: const Duration(milliseconds: 220),
          ),
    builder: (context) {
      if (!glass) return builder(context);
      final colors = GlassColors.of(context);
      return SafeArea(
        minimum: const EdgeInsets.all(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: glassContentWidth),
          child: GlassSurface(
            radius: 32,
            minTint: .85,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 10, 4),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 36,
                        height: 5,
                        decoration: BoxDecoration(
                          color: colors.secondaryLabel.withValues(alpha: .5),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: GlassIconButton(
                          icon: CupertinoIcons.xmark,
                          label: 'Закрыть',
                          onTap: () => Navigator.of(context).pop(),
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(child: builder(context)),
              ],
            ),
          ),
        ),
      );
    },
  );
}
