import 'package:flutter/material.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

enum PictureChoice { photo, classic, beta }

/// Chooses between the photo and the available drawing variants.
class HousePictureSwitch extends StatelessWidget {
  const HousePictureSwitch({
    super.key,
    required this.choices,
    required this.selected,
    required this.onChanged,
  });

  final List<PictureChoice> choices;
  final PictureChoice selected;
  final ValueChanged<PictureChoice> onChanged;

  String _title(PictureChoice value) => switch (value) {
    PictureChoice.photo => 'Фото',
    PictureChoice.classic => 'ИИ',
    PictureChoice.beta => 'ИИ Бета',
  };

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    if (colors != null) {
      return GlassSurface(
        radius: 25,
        minTint: .75,
        padding: const EdgeInsets.all(3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final value in choices)
              Semantics(
                selected: value == selected,
                child: Pressable(
                  key: ValueKey('picture-choice-${value.name}'),
                  onTap: () => onChanged(value),
                  child: AnimatedContainer(
                    duration: GlassMotion.of(context, 220),
                    curve: GlassMotion.curve,
                    constraints: const BoxConstraints(
                      minWidth: 52,
                      minHeight: 44,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: value == selected
                          ? colors.fill
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Text(
                      _title(value),
                      style: TextStyle(
                        color: value == selected ? colors.accent : colors.label,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return Material(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final value in choices)
              Semantics(
                button: true,
                selected: value == selected,
                child: InkWell(
                  key: ValueKey('picture-choice-${value.name}'),
                  onTap: () => onChanged(value),
                  borderRadius: BorderRadius.circular(19),
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    height: 38,
                    constraints: const BoxConstraints(minWidth: 52),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: value == selected
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0),
                      borderRadius: BorderRadius.circular(19),
                    ),
                    child: Text(
                      _title(value),
                      style: TextStyle(
                        color: value == selected ? Colors.black : Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
