import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/ui/glass/glass_house_detail_row.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_surroundings.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';
import 'package:steriaf/ui/widgets/classic_house_detail_row.dart';
import 'package:steriaf/ui/widgets/classic_nearby_list.dart';
import 'package:steriaf/ui/widgets/house_picture_switch.dart';

enum OnboardingExampleKind { building, architect, picture, nearby }

/// Real UI components, fed with the bundled Petersburg house data. The
/// callbacks deliberately only change local state: no API, picture generation,
/// external links, map tiles or page navigation in this practice area.
class OnboardingExample extends StatefulWidget {
  const OnboardingExample({super.key, required this.kind});
  final OnboardingExampleKind kind;

  @override
  State<OnboardingExample> createState() => _OnboardingExampleState();
}

class _OnboardingExampleState extends State<OnboardingExample> {
  static final _cathedral = featuredHouses.firstWhere(
    (house) => house.name == 'Исаакиевский собор',
  );
  static final _nearby =
      [
            for (final name in ['Гостиница «Астория»', 'Дом Зингера'])
              featuredHouses.firstWhere((house) => house.name == name),
          ]
          .map((house) {
            final distance = const Distance().as(
              LengthUnit.Meter,
              LatLng(_cathedral.lat!, _cathedral.lon!),
              LatLng(house.lat!, house.lon!),
            );
            // The fixture represents two real buildings, not a live ranking.
            return NearbyHouse(house: house, distance: distance.round());
          })
          .toList(growable: false);

  PictureChoice _picture = PictureChoice.photo;
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = theme.extension<GlassColors>();
    final secondary =
        glass?.secondaryLabel ?? theme.colorScheme.onSurfaceVariant;
    final classicInk = theme.brightness == Brightness.dark
        ? Colors.white
        : Colors.black;

    Widget frame(Widget child) {
      if (glass != null) {
        return GlassSurface(
          radius: 22,
          blur: false,
          minTint: 0.42,
          shadow: false,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
          child: child,
        );
      }
      return Material(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
          child: child,
        ),
      );
    }

    Widget row(
      IconData icon,
      String heading,
      String? value, {
      Widget? content,
    }) {
      return glass != null
          ? GlassHouseDetailRow(
              icon: icon,
              title: heading,
              value: value ?? '',
              content: content,
            )
          : ClassicHouseDetailRow(
              title: '$heading:',
              value: value,
              content: content,
            );
    }

    Widget note(String message) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        liveRegion: true,
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(color: secondary),
        ),
      ),
    );

    switch (widget.kind) {
      case OnboardingExampleKind.building:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            frame(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  row(
                    CupertinoIcons.calendar,
                    'Год постройки',
                    _cathedral.year,
                  ),
                  row(
                    CupertinoIcons.building_2_fill,
                    'Стиль',
                    _cathedral.style,
                  ),
                ],
              ),
            ),
            note('Исаакиевский собор · пример карточки'),
          ],
        );
      case OnboardingExampleKind.architect:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            frame(
              row(
                CupertinoIcons.person_2,
                'Архитекторы',
                _cathedral.architect,
                content: ArchitectNames(
                  architects: _cathedral.architect!,
                  style: TextStyle(
                    color: glass?.label ?? classicInk,
                    fontSize: glass != null ? 17 : 16,
                  ),
                  accent: glass?.accent ?? classicInk,
                  onOpen: (name) => setState(() => _selected = name),
                ),
              ),
            ),
            note(
              _selected == null
                  ? 'Попробуйте нажать на имя.'
                  : '$_selected · в карточке откроются биография и работы.',
            ),
          ],
        );
      case OnboardingExampleKind.picture:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.center,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: HousePictureSwitch(
                  choices: PictureChoice.values,
                  selected: _picture,
                  onChanged: (choice) => setState(() => _picture = choice),
                ),
              ),
            ),
            note(switch (_picture) {
              PictureChoice.photo => 'Фото · реальный снимок здания.',
              PictureChoice.classic => 'ИИ · основной вариант рисунка.',
              PictureChoice.beta => 'ИИ Бета · экспериментальный вариант.',
              PictureChoice.approximate => 'ИИ по описанию · примерный вид, не фото.',
            }),
            note('Попробуйте переключить. В примере рисунок не создаётся.'),
          ],
        );
      case OnboardingExampleKind.nearby:
        void open(HouseData house) => setState(() => _selected = house.name);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (glass != null)
              GlassNearbyList(nearby: _nearby, onOpen: open, topSpace: 0)
            else
              ClassicNearbyList(nearby: _nearby, onOpen: open, topSpace: 0),
            note(
              _selected == null
                  ? 'Попробуйте выбрать здание рядом.'
                  : '$_selected · в приложении откроется карточка здания.',
            ),
          ],
        );
    }
  }
}
