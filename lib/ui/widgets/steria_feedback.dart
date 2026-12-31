import 'package:flutter/material.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

/// An important read failure remains at its source. The same explicit retry
/// is available in either design; there is no timer or automatic request.
class SteriaInlineNotice extends StatelessWidget {
  const SteriaInlineNotice({
    super.key,
    required this.message,
    this.retry,
  });

  final String message;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(liveRegion: true, child: Text(message)),
        if (retry != null)
          if (colors == null)
            TextButton(
              onPressed: retry,
              style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
              child: const Text('Повторить'),
            )
          else
            Align(
              alignment: Alignment.center,
              child: Pressable(
                onTap: retry!,
                label: 'Повторить',
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Text('Повторить', style: TextStyle(color: colors.accent)),
                  ),
                ),
              ),
            ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.all(8),
      child: colors == null
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(padding: const EdgeInsets.all(12), child: content),
            )
          : GlassSurface(
              blur: false,
              shadow: false,
              minTint: .8,
              radius: 20,
              padding: const EdgeInsets.all(12),
              child: content,
            ),
    );
  }
}

/// Brief completion/explicit-action feedback. The glass floating bar is kept
/// above the custom tab bar; it is not a modal and never hides navigation.
/// Important catalogue errors use SteriaInlineNotice instead.
void showSteriaNotice(
  BuildContext context,
  String message, {
  SnackBarAction? action,
}) {
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final colors = Theme.of(context).extension<GlassColors>();
  final media = MediaQuery.of(context);
  final room = media.size.height - media.viewInsets.bottom;
  final bottom = room < 350 || media.viewInsets.bottom > 0 ? 16.0 : 112.0;
  final snack = SnackBar(
    content: Text(message, style: colors == null ? null : TextStyle(color: colors.label)),
    action: colors != null && action != null
        ? SnackBarAction(
            label: action.label,
            onPressed: action.onPressed,
            textColor: colors.accent,
            disabledTextColor: colors.secondaryLabel,
          )
        : action,
    behavior: SnackBarBehavior.floating,
    duration: Duration(seconds: action == null ? 2 : 4),
    backgroundColor: colors?.glass,
    elevation: colors == null ? null : 0,
    shape: colors == null ? null : RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: colors.edge),
    ),
    margin: colors == null ? null : EdgeInsets.fromLTRB(16, 0, 16, bottom),
  );
  messenger
    ..removeCurrentSnackBar()
    ..showSnackBar(
      snack,
      snackBarAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
    );
}
