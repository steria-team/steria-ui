import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:steriaf/bloc/city/city_identity.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:url_launcher/url_launcher.dart';

import 'press_feedback.dart';

/// Everything the licences of the map and the outlines ask to credit.
List<({String id, String title, String about, Uri page})> mapCredits({
  required String city, required bool vector, required bool dataset,
}) => [
  (id: 'osm', title: '© OpenStreetMap', about: 'Данные карты, ODbL',
    page: Uri.parse('https://www.openstreetmap.org/copyright')),
  if (vector) ...[
    (id: 'openmaptiles', title: '© OpenMapTiles', about: 'Схема карты',
      page: Uri.parse('https://www.openmaptiles.org/')),
    (id: 'openfreemap', title: 'OpenFreeMap', about: 'Хостинг карты',
      page: Uri.parse('https://openfreemap.org/')),
  ],
  if (dataset) (id: 'dataset', title: '© how-old-is-this.house', about: 'Данные о зданиях, ODbL',
    page: Uri.parse('https://how-old-is-this.house/')),
  if (city == 'nyc') (id: 'nyc', title: 'NYC Open Data · OTI / LPC', about: 'Контуры и сведения о зданиях',
    page: NycSources.footprints),
];

/// One short line over the map instead of a panel with every source. The
/// sign at its end tells that a tap opens the whole list.
class MapCredits extends StatelessWidget {
  const MapCredits({super.key, required this.city, required this.vector, required this.dataset, this.wrapText = false});
  final String city;
  final bool vector, dataset, wrapText;

  /// The pill is small, its target is not.
  static const height = 44.0;

  Future<void> _open(BuildContext context) => showSteriaSheet<void>(
    context: context,
    builder: (context) => Material(type: MaterialType.transparency, child: ListView(
      shrinkWrap: true, padding: const EdgeInsets.fromLTRB(4, 0, 4, 16), children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 6), child: Semantics(header: true,
          child: Text('Источники карты', style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w700)))),
        for (final credit in mapCredits(city: city, vector: vector, dataset: dataset)) ListTile(
          key: ValueKey('map-credit-${credit.id}'), minTileHeight: 52,
          title: Text(credit.title), subtitle: Text(credit.about),
          trailing: const Icon(CupertinoIcons.arrow_up_right, size: 16),
          onTap: () => launchUrl(credit.page)),
      ])),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<GlassColors>();
    final text = Padding(padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: Text('© OpenStreetMap', maxLines: wrapText ? null : 1, overflow: wrapText ? TextOverflow.visible : TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11, height: 1.3, color: colors?.label ?? theme.colorScheme.onSurface))),
        const SizedBox(width: 5),
        Icon(CupertinoIcons.info_circle, size: 13,
          color: colors?.secondaryLabel ?? theme.colorScheme.onSurfaceVariant),
      ]));
    // Its own node: otherwise a screen reader takes the whole map for this
    // button, and a tap on a building opens the list of sources.
    final pill = colors != null
        ? GlassSurface(radius: 14, minTint: .9, blur: false, child: text)
        : Material(color: theme.colorScheme.surface.withValues(alpha: .94),
            borderRadius: BorderRadius.circular(14), child: text);
    return Semantics(container: true, child: SteriaPressable(
      key: const ValueKey('map-credits'), label: '© OpenStreetMap. Все источники карты',
      onTap: () => _open(context),
      child: ExcludeSemantics(child: wrapText
          ? ConstrainedBox(constraints: const BoxConstraints(minHeight: height),
              child: Align(widthFactor: 1, heightFactor: 1, child: pill))
          : SizedBox(height: height, child: Align(widthFactor: 1, child: pill))),
    ));
  }
}
