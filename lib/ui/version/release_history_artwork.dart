import 'package:flutter/material.dart';
import 'package:steriaf/data/releases.dart';

/// A release's original illustration. The history never substitutes a
/// different release's art, and a missing optional asset leaves the notes
/// usable. Keep the decode size bounded for long release histories.
class ReleaseHistoryArtwork extends StatelessWidget {
  const ReleaseHistoryArtwork({super.key, required this.release});

  final Release release;

  @override
  Widget build(BuildContext context) {
    final art = release.artwork;
    if (release.app == null || art == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final physicalWidth =
                  (width * MediaQuery.devicePixelRatioOf(context))
                      .round()
                      .clamp(1, 1080);
              return ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: AspectRatio(
                  aspectRatio: 1.6,
                  child: Image.asset(
                    art,
                    key: ValueKey('release-history-artwork-${release.app}'),
                    fit: BoxFit.cover,
                    cacheWidth: physicalWidth,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => ColoredBox(
                      color: Theme.of(context).colorScheme.surfaceContainer,
                      child: Center(
                        child: Icon(
                          Icons.image_not_supported_outlined,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
