import 'package:flutter/material.dart';

import 'package:steriaf/data/releases.dart';
import 'package:steriaf/ui/version/release_history_artwork.dart';
import 'package:steriaf/ui/version/release_history_notes.dart';

/// The history of the app by version.
class ReleasesPage extends StatelessWidget {
  const ReleasesPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const ReleasesPage()));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    appBar: AppBar(title: const Text('Что нового')),
    body: ListView.separated(
      padding: const EdgeInsets.all(20),
      itemCount: releases.length,
      separatorBuilder: (context, _) => Divider(
        color: Theme.of(context).colorScheme.outline,
        thickness: 2,
        height: 34,
      ),
      itemBuilder: (context, i) {
        final release = releases[i];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(release.title, style: const TextStyle(fontSize: 25)),
            Text(
              release.subtitle,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 14,
              ),
            ),
            if (release.artwork != null && release.app != null)
              ReleaseHistoryArtwork(release: release),
            ReleaseHistoryNotes(
              release: release,
              style: const TextStyle(fontSize: 16),
              // Use readable foreground on both Classic palettes.
              accent: Theme.of(context).colorScheme.onSurface,
            ),
          ],
        );
      },
    ),
  );
}
