import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:steriaf/data/releases.dart';
import 'package:steriaf/ui/version/release_history_artwork.dart';

import 'glass_surface.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';
import 'glass_route.dart';

/// The history of the app by version.
class GlassReleasesPage extends StatelessWidget {
  const GlassReleasesPage({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    GlassRoute(
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      builder: (_) => const GlassReleasesPage(),
    ),
  );

  @override
  Widget build(BuildContext context) => GlassBackground(
    child: Scaffold(
      backgroundColor: Colors.transparent,
      body: GlassPage(
        title: 'Что нового',
        onBack: () => Navigator.maybePop(context),
        children: [for (final release in releases) _ReleaseCard(release)],
      ),
    ),
  );
}

class _ReleaseCard extends StatelessWidget {
  const _ReleaseCard(this.release);

  final Release release;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassSurface(
        radius: 26,
        blur: false,
        shadow: false,
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              release.title,
              style: TextStyle(
                color: colors.label,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              release.subtitle,
              style: TextStyle(color: colors.secondaryLabel, fontSize: 13),
            ),
            if (release.artwork != null && release.app != null)
              ReleaseHistoryArtwork(release: release),
            for (final note in release.notes)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  note,
                  style: TextStyle(color: colors.label, fontSize: 16),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
