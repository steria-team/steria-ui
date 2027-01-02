import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';

import 'package:steriaf/bloc/birds/bird_explorer.dart';

import 'bird_markers.dart';
import 'map_home_art.dart';
import 'map_style_settings.dart';
import 'press_feedback.dart';

class MapHomeFilterHeader extends StatelessWidget {
  const MapHomeFilterHeader({super.key, required this.onClose});
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const SizedBox(width: 44),
      Expanded(
        child: Semantics(
          header: true,
          child: const Text(
            'Фильтры',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 17,
              height: 22 / 17,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      SteriaPressable(
        key: const ValueKey('map-home-filter-close'),
        label: 'Закрыть фильтры',
        onTap: onClose,
        child: Center(
          child: CircleAvatar(
            radius: 17,
            backgroundColor: Theme.of(context)
                .colorScheme
                .surfaceContainerHighest,
            child: Icon(
              CupertinoIcons.xmark,
              size: 16,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    ],
  );
}

/// Only the map-first sheet exposes these presentation choices. They never
/// change which buildings are loaded or which contours are selectable.
class MapHomeFilters extends StatelessWidget {
  const MapHomeFilters({super.key, this.birds});
  final BirdExplorer? birds;

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<AppearanceCubit?>();
    if (cubit == null) return const SizedBox.shrink();
    final prefs = cubit.state;
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    Widget heading(String title) => Padding(
      padding: birds == null
          ? const EdgeInsets.only(top: 14, bottom: 8)
          : const EdgeInsets.only(top: 9, bottom: 6),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 15,
            height: 20 / 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
    Widget options({
      required List<Widget> children,
      required int columns,
      required double minWidth,
    }) => LayoutBuilder(
      builder: (context, bounds) {
        const gap = 8.0;
        final count =
            bounds.maxWidth >= columns * minWidth * scale + (columns - 1) * gap
            ? columns
            : 1;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children)
              SizedBox(
                width: (bounds.maxWidth - (count - 1) * gap) / count,
                child: child,
              ),
          ],
        );
      },
    );
    Widget choice(
      String id,
      String title,
      Widget icon,
      bool selected,
      VoidCallback onTap, {
      bool vertical = false,
    }) {
      final label = Text(
        title,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 14,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? scheme.primary : scheme.onSurface,
        ),
      );
      return SteriaPressable(
        key: ValueKey('map-home-$id'),
        label: title,
        semanticSelected: selected,
        onTap: onTap,
        child: ExcludeSemantics(
          child: Container(
            alignment: Alignment.center,
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: selected
                  ? scheme.primary.withValues(alpha: .09)
                  : scheme.surfaceContainer,
              border: Border.all(
                width: 1.5,
                color: selected ? scheme.primary : Colors.transparent,
              ),
            ),
            child: vertical
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: birds == null ? 44 : 34,
                        child: Center(child: icon),
                      ),
                      const SizedBox(height: 3),
                      label,
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      icon,
                      const SizedBox(width: 6),
                      Flexible(child: label),
                    ],
                  ),
          ),
        ),
      );
    }

    const styles = {
      SteriaMapStyle.calm: 'Светлая',
      SteriaMapStyle.osm: 'Классическая',
      SteriaMapStyle.paper: 'Бумага',
      SteriaMapStyle.plan: 'План',
    };
    final bird = birds;
    final markers = bird?.markers ?? prefs.homeMarkers;
    final enabled = markers != MapHomeMarkers.none;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('Тема карты'),
        options(
          columns: 2,
          minWidth: 146,
          children: [
            for (final style in styles.keys)
              if (bird == null ||
                  style == SteriaMapStyle.calm ||
                  style == SteriaMapStyle.osm ||
                  prefs.mapStyle == style)
                choice(
                  'style-${style.name}',
                  styles[style]!,
                  SizedBox.square(
                    dimension: 35,
                    child: FittedBox(
                      child: MapStyleSwatch(style: style, dark: dark),
                    ),
                  ),
                  prefs.mapStyle == style,
                  () => cubit.setMapStyle(style),
                ),
          ],
        ),
        heading(bird == null ? 'Метки на карте' : 'Метки птиц'),
        options(
          columns: 3,
          minWidth: 84,
          children: [
            for (final mode in MapHomeMarkers.values)
              choice(
                'markers-${mode.name}',
                switch (mode) {
                  MapHomeMarkers.illustrations => 'Иконки',
                  MapHomeMarkers.photos => 'Фото',
                  MapHomeMarkers.none => 'Скрыть',
                },
                switch (mode) {
                  MapHomeMarkers.illustrations when bird != null =>
                    BirdThumbnail(bird.local.firstOrNull, size: 34),
                  MapHomeMarkers.photos
                      when bird != null &&
                          bird.local.any((s) => s.photos.isNotEmpty) =>
                    BirdThumbnail(
                      bird.local.firstWhere((s) => s.photos.isNotEmpty),
                      photo: true,
                      size: 34,
                    ),
                  MapHomeMarkers.illustrations => const MapHomeDrawing(
                    MapHomeArt.palace,
                  ),
                  MapHomeMarkers.photos => const Icon(
                    CupertinoIcons.photo,
                    size: 32,
                  ),
                  MapHomeMarkers.none when bird != null => Icon(
                    Icons.location_off_outlined,
                    size: 24,
                    color: markers == mode
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                  MapHomeMarkers.none => const Icon(
                    CupertinoIcons.eye_slash,
                    size: 30,
                  ),
                },
                markers == mode,
                bird == null
                    ? () => cubit.setHomeMarkers(mode)
                    : () => bird.change(() => bird.markers = mode),
                vertical: true,
              ),
          ],
        ),
        if (bird == null) const SizedBox(height: 8),
        SwitchListTile.adaptive(
          key: const ValueKey('map-home-labels'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Названия на карте'),
          value: bird?.labels ?? prefs.homeLabels,
          onChanged: !enabled
              ? null
              : bird == null
              ? cubit.setHomeLabels
              : (v) => bird.change(() => bird.labels = v),
        ),
        const Divider(height: 1),
        if (bird != null) ...[
          SwitchListTile.adaptive(
            key: const ValueKey('bird-audio-only'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Только с голосом'),
            value: bird.audioOnly,
            onChanged: (v) => bird.change(() => bird.audioOnly = v),
          ),
          const Divider(height: 1),
          SwitchListTile.adaptive(
            key: const ValueKey('bird-notable'),
            contentPadding: EdgeInsets.zero,
            title: const Tooltip(
              message: 'Необычные для места или сезона по данным eBird',
              child: Text('Примечательные встречи'),
            ),

            value: bird.notable,
            onChanged: bird.setNotable,
          ),
        ] else ...[
          SwitchListTile.adaptive(
            key: const ValueKey('map-home-photos-only'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Только метки с фото'),
            value: prefs.homePhotosOnly,
            onChanged: enabled ? cubit.setHomePhotosOnly : null,
          ),
          const Divider(height: 1),
          heading('Сведения о зданиях'),
          if (context.watch<CityCubit?>()?.state.id == 'samui')
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Фильтры сведений относятся к зданиям. Достопримечательности показаны отдельно.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ],
    );
  }
}
