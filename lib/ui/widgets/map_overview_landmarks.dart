import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:url_launcher/url_launcher.dart';

import 'map_home_art.dart';

/// A sourced place, not an inferred architectural record. Its ID must never
/// be passed to BuildingCardLoader or the building research endpoints.
@immutable
class MapOverviewLandmark {
  const MapOverviewLandmark({
    required this.id,
    required this.cityId,
    required this.title,
    required this.kind,
    required this.point,
    required this.art,
    required this.source,
    this.additionalSource,
  });

  final String id, cityId, title, kind, source;
  final String? additionalSource;
  final LatLng point;
  final MapHomeArt art;
}

/// OpenStreetMap site identities, deliberately separate from samui-osm-*
/// building IDs. Source versions/anchor derivation are documented in
/// docs/samui-overview-sources.md; no nearest-footprint matching is involved.
const samuiOverviewLandmarks = <MapOverviewLandmark>[
  MapOverviewLandmark(
    id: 'samui-place-osm-node-1367541218',
    cityId: 'samui',
    title: 'Ват Пхра Яй',
    kind: 'Храм',
    point: LatLng(9.5708299, 100.0598016),
    art: MapHomeArt.temple,
    source: 'https://www.openstreetmap.org/node/1367541218',
  ),
  MapOverviewLandmark(
    id: 'samui-place-osm-way-361509815',
    cityId: 'samui',
    title: 'Ват Плай Лаем',
    kind: 'Храмовый комплекс',
    point: LatLng(9.57152935, 100.06712305),
    art: MapHomeArt.temple,
    source: 'https://www.openstreetmap.org/way/361509815',
  ),
  MapOverviewLandmark(
    id: 'samui-place-osm-node-1367541220',
    cityId: 'samui',
    title: 'Ват Бо Пхут',
    kind: 'Храм',
    point: LatLng(9.5558581, 100.0323264),
    art: MapHomeArt.temple,
    source: 'https://www.openstreetmap.org/node/1367541220',
  ),
  MapOverviewLandmark(
    id: 'samui-place-osm-way-476938595',
    cityId: 'samui',
    title: 'Аэропорт Самуи',
    kind: 'Аэропорт',
    point: LatLng(9.5488888889, 100.0625),
    art: MapHomeArt.airport,
    source: 'https://www.openstreetmap.org/way/476938595',
    additionalSource: 'https://aip.caat.or.th/2026-10-01-AIRAC/html/eAIP/VT-AD-2.VTSM-en-GB.html',
  ),
  MapOverviewLandmark(
    id: 'samui-place-osm-node-4258801490',
    cityId: 'samui',
    title: 'Ват Кхао Хуа Чук',
    kind: 'Пагода',
    point: LatLng(9.5371439, 100.0588521),
    art: MapHomeArt.temple,
    source: 'https://www.openstreetmap.org/node/4258801490',
  ),
];

/// Named keyboard/screen-reader access outside the coordinate canvas. The
/// result is a place, never a fabricated building selection or network read.
Future<MapOverviewLandmark?> showOverviewLandmarkList(
  BuildContext context,
  List<MapOverviewLandmark> items,
) => showSteriaSheet<MapOverviewLandmark>(
  context: context,
  builder: (context) => Material(
    type: MaterialType.transparency,
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Semantics(
            header: true,
            child: Text(
              'Места на карте',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('В этой подборке пока нет мест.'),
          ),
        for (final item in items)
          ListTile(
            key: ValueKey('overview-place-list-${item.id}'),
            minTileHeight: 60,
            leading: SizedBox(
              width: 48,
              height: 44,
              child: FittedBox(child: MapHomeDrawing(item.art)),
            ),
            title: Text(item.title),
            subtitle: Text('${item.kind} · место на карте'),
            trailing: const Icon(Icons.chevron_right, size: 20),
            onTap: () => Navigator.pop(context, item),
          ),
      ],
    ),
  ),
);

/// Only a user tapping a source opens its website. Opening this sheet and
/// choosing the map action require no network or paid building admission.
Future<void> showOverviewLandmark(
  BuildContext context,
  MapOverviewLandmark item, {
  required VoidCallback onZoom,
}) async {
  final zoom = await showSteriaSheet<bool>(
    context: context,
    builder: (context) => Material(
      type: MaterialType.transparency,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        children: [
          Center(child: MapHomeDrawing(item.art)),
          const SizedBox(height: 12),
          Semantics(
            header: true,
            child: Text(
              item.title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 8),
          Text('Самуи · ${item.kind}', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          const Text(
            'Метка места. Чтобы посмотреть отдельное здание, приблизьте карту и выберите его контур.',
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('OpenStreetMap'),
            subtitle: const Text(
              'Название и расположение · © OpenStreetMap, ODbL',
            ),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => launchUrl(Uri.parse(item.source)),
          ),
          if (item.additionalSource case final source?)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Авиационные данные Таиланда'),
              subtitle: const Text('CAAT · координаты аэропорта VTSM'),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => launchUrl(Uri.parse(source)),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.zoom_in),
            label: const Text('Приблизить на карте'),
          ),
        ],
      ),
    ),
  );
  if (zoom == true && context.mounted) onZoom();
}
