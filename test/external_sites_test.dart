import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/card_completion.dart';
import 'package:steriaf/ui/widgets/external_sites.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

import 'city_photo_parity_test.dart' as fixture;

HouseData house(String city, String address) => HouseData.fromJson({
  ...fixture.house(city),
  'r_adress': address,
}, cityId: city);

void main() {
  test('every site gets a search of this very address', () {
    final sites = externalSites(house('msk', 'Пятницкая улица, 6/1 с1'));
    expect(sites.map((s) => s.title), ['MoscowMap', '2ГИС', 'Дзен']);
    expect(
      sites[0].url.queryParameters['text'],
      'Москва, Пятницкая улица, 6/1 с1 site:moscowmap.ru',
    );
    // The slash of the house number must not become a part of the route.
    expect(sites[1].url.pathSegments, [
      'moscow',
      'search',
      'Пятницкая улица, 6/1 с1',
    ]);
    expect(sites[2].url.host, 'yandex.ru');
  });

  test('only Russian cities and numbered addresses are offered', () {
    expect(externalSites(house('msk', 'Пятницкая улица')), isEmpty);
    expect(externalSites(house('bangkok', '23 Charoen Krung Road')), isEmpty);
  });

  for (final (width, theme) in [
    for (final width in [320.0, 390.0])
      for (final theme in [
        ThemeData(),
        glassThemeData(Brightness.light),
        glassThemeData(Brightness.dark),
      ])
        (width, theme),
  ]) {
    testWidgets(
      'the buttons fit $width px with large text, '
      '${theme.extension<GlassColors>() == null ? 'classic' : theme.brightness}',
      (tester) async {
        tester.view.physicalSize = Size(width, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          BlocProvider(
            create: (_) => AppearanceCubit(),
            child: MaterialApp(
              theme: theme,
              home: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
                child: Scaffold(
                  body: ExternalSitesPanel(
                    sites: externalSites(house('msk', 'Пятницкая улица, 5 с1')),
                  ),
                ),
              ),
            ),
          ),
        );
        final buttons = find.byType(CardAction);
        expect(buttons, findsNWidgets(3));
        for (final button in buttons.evaluate()) {
          final rect = tester.getRect(find.byWidget(button.widget));
          // As wide as its title, not a column of full-width buttons.
          expect(rect.width, lessThan(width - 20));
          expect(rect.right, lessThanOrEqualTo(width));
          expect(rect.height, greaterThanOrEqualTo(44));
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
