import 'package:flutter/cupertino.dart' show CupertinoButton, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/release/release_cubit.dart';
import 'package:steriaf/data/releases.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

/// Inside the navigator area so the global update banner remains reachable.
class ReleaseGate extends StatelessWidget {
  const ReleaseGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final release = context.watch<ReleaseCubit>().state;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: release != null,
          child: ExcludeSemantics(
            excluding: release != null,
            child: IgnorePointer(ignoring: release != null, child: child),
          ),
        ),
        if (release != null)
          _ReleaseSheet(key: const ValueKey('release-sheet'), release: release),
      ],
    );
  }
}

class _ReleaseSheet extends StatelessWidget {
  const _ReleaseSheet({super.key, required this.release});
  final Release release;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final artwork = release.artwork;
    final glass = theme.extension<GlassColors>();
    final dark = theme.brightness == Brightness.dark;
    final content = SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              height: 4,
              width: 36,
              decoration: BoxDecoration(
                color: glass?.secondaryLabel ?? colors.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (artwork != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: AspectRatio(
                aspectRatio: 1.6,
                child: Image.asset(
                  artwork,
                  key: const ValueKey('release-artwork'),
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => _ArtworkFallback(colors),
                ),
              ),
            )
          else
            SizedBox(height: 100, child: _ArtworkFallback(colors)),
          const SizedBox(height: 18),
          Text(
            'Что нового • ${release.app}',
            style: theme.textTheme.labelLarge?.copyWith(
              color: glass?.secondaryLabel ?? colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Semantics(
            header: true,
            child: Text(
              release.headline ?? 'Приложение обновилось',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (final note in release.notes)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Icon(
                      glass == null
                          ? Icons.check_circle_outline_rounded
                          : CupertinoIcons.check_mark_circled,
                      size: 20,
                      color: glass?.accent ?? colors.primary,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(child: Text(note, style: theme.textTheme.bodyLarge)),
                ],
              ),
            ),
          const SizedBox(height: 12),

          if (glass == null)
            FilledButton(
              onPressed: () => context.read<ReleaseCubit>().dismiss(),
              child: const Text('Отлично'),
            )
          else
            CupertinoButton(
              key: const ValueKey('release-glass-action'),
              color: glass.accent,
              borderRadius: BorderRadius.circular(26),
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
              onPressed: () => context.read<ReleaseCubit>().dismiss(),
              child: Text(
                'Отлично',
                style: TextStyle(
                  color: dark ? Colors.black : Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
    return Material(
      // Keep some of the page colour behind the glass, unlike a solid
      // Material dialog. The clipping and true backdrop filter are supplied
      // by the same GlassSurface as the rest of the app.
      color: colors.scrim.withValues(
        alpha: glass == null ? 0.55 : (dark ? 0.32 : 0.17),
      ),
      child: SafeArea(
        minimum: const EdgeInsets.all(12),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: glass == null
                ? Material(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(28),
                    clipBehavior: Clip.antiAlias,
                    child: content,
                  )
                : GlassSurface(
                    key: const ValueKey('release-glass-surface'),
                    radius: 32,
                    minTint: dark ? 0.82 : 0.72,
                    blur: true,
                    child: content,
                  ),
          ),
        ),
      ),
    );
  }
}

class _ArtworkFallback extends StatelessWidget {
  const _ArtworkFallback(this.colors);
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: colors.primaryContainer,
    child: Center(
      child: Icon(
        Icons.auto_awesome_outlined,
        size: 44,
        color: colors.onPrimaryContainer,
      ),
    ),
  );
}
