import 'package:flutter/material.dart';

/// Only used after owner auth, while no valid cached catalogue can identify
/// the current city. Navigation/settings are available; no guessed feed,
/// map, search or building route is mounted under this neutral screen.
class InitialCityCatalogueLoading extends StatelessWidget {
  const InitialCityCatalogueLoading({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Semantics(
      liveRegion: true,
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Загружаю список городов…'),
        ],
      ),
    ),
  );
}
