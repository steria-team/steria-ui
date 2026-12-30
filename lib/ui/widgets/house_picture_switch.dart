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
    this.disabledChoices = const {},
  });

  final List<PictureChoice> choices;
  final PictureChoice selected;
  final ValueChanged<PictureChoice> onChanged;
  final Set<PictureChoice> disabledChoices;

  String _title(PictureChoice value) => switch (value) {
    PictureChoice.photo => 'Фото',
    PictureChoice.classic => 'ИИ',
    PictureChoice.beta => 'ИИ Бета',
  };

  Widget _segment(
    BuildContext context,
    PictureChoice value,
    GlassColors? colors,
  ) {
    final disabled = disabledChoices.contains(value);
    final active = value == selected;
    final glass = colors != null;
    final key = ValueKey('picture-choice-${value.name}');
    final content = AnimatedContainer(
      duration: glass
          ? GlassMotion.of(context, 220)
          : MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: glass ? GlassMotion.curve : Curves.linear,
      constraints: BoxConstraints(minWidth: 52, minHeight: glass ? 44 : 38),
      padding: EdgeInsets.symmetric(horizontal: glass ? 12 : 14),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: active ? colors?.fill ?? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(glass ? 22 : 19),
      ),
      child: Text(
        _title(value),
        style: TextStyle(
          color: active
              ? colors?.accent ?? Colors.black
              : colors?.label ?? Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    return Semantics(
      selected: active,
      button: true,
      enabled: !disabled,
      child: disabled
          ? AbsorbPointer(
              key: key,
              child: Opacity(opacity: .45, child: content),
            )
          : glass
          ? Pressable(key: key, onTap: () => onChanged(value), child: content)
          : InkWell(
              key: key,
              onTap: () => onChanged(value),
              borderRadius: BorderRadius.circular(19),
              child: content,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [for (final value in choices) _segment(context, value, colors)],
    );
    if (colors != null)
      return GlassSurface(
        radius: 25,
        minTint: .75,
        padding: const EdgeInsets.all(3),
        child: row,
      );
    return Material(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: const EdgeInsets.all(3), child: row),
    );
  }
}
