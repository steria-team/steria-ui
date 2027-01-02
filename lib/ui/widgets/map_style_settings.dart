import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'map_style_visuals.dart';

/// The same offline radio group in Glass and Classic; no tile dependency.
class MapStyleSettings extends StatelessWidget {
  const MapStyleSettings({super.key});
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<AppearanceCubit>();
    final selected = context.select((AppearanceCubit c) => c.state.mapStyle);
    final dark = Theme.of(context).brightness == Brightness.dark;
    const labels = {
      SteriaMapStyle.paper: ('Бумага', 'Кремовая, под акварельные рисунки'),
      SteriaMapStyle.calm: ('Спокойная', 'Светло-серая, здания зелёные'),
      SteriaMapStyle.plan: ('План', 'Чертёж, здания красные, ночью жёлтые'),
      SteriaMapStyle.osm: ('Прежняя', 'Карта OpenStreetMap'),
    };
    Widget item(SteriaMapStyle style, {required bool details}) {
      final (title, caption) = labels[style]!;
      return Row(
        children: [
          ExcludeSemantics(child: MapStyleSwatch(style: style, dark: dark)),
          const SizedBox(width: 8),
          Expanded(child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title),
              if (details) Text(caption, style: Theme.of(context).textTheme.bodySmall),
            ],
          )),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Semantics(
        label: 'Стиль карты',
        value: labels[selected]!.$1,
        child: DropdownButtonHideUnderline(
          child: DropdownButton<SteriaMapStyle>(
            key: const ValueKey('map-style-picker'),
            value: selected,
            isExpanded: true,
            itemHeight: null,
            selectedItemBuilder: (_) => [
              for (final style in labels.keys) item(style, details: false),
            ],
            items: [
              for (final style in labels.keys)
                DropdownMenuItem<SteriaMapStyle>(
                  key: ValueKey('map-style-${style.name}'),
                  value: style,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: item(style, details: true),
                  ),
                ),
            ],
            onChanged: (style) { if (style != null) cubit.setMapStyle(style); },
          ),
        ),
      ),
    );
  }
}

class MapStyleSwatch extends StatelessWidget {
  const MapStyleSwatch({super.key, required this.style, required this.dark});
  final SteriaMapStyle style;
  final bool dark;
  @override
  Widget build(BuildContext context) {
    final c = mapSwatch(style, dark);
    final building = mapCategoryStyle(style, true, dark);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(width: 56, height: 42, child: Stack(children: [
        Positioned.fill(child: ColoredBox(color: c.land)),
        Positioned(left: 0, top: 0, bottom: 0, width: 15, child: ColoredBox(color: c.water)),
        Positioned(left: 0, right: 0, top: 19, height: 6, child: ColoredBox(color: c.road)),
        Positioned(left: 24, right: 6, top: 4, height: 12, child: DecoratedBox(decoration: BoxDecoration(color: building.color.withValues(alpha: building.fill), border: Border.all(color: building.color), borderRadius: BorderRadius.circular(style == SteriaMapStyle.osm ? 0 : 3)))),
        Positioned(left: 33, right: 5, bottom: 3, height: 10, child: ColoredBox(color: c.building)),
      ])),
    );
  }
}
