import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/ui/widgets/feature_house_loader.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';

import 'auto_photo_test.dart' as auto;
import 'building_facts_test.dart' as facts;
import 'launch.dart';
import 'metropolises_test.dart' as fixture;

void main() {
  const city = 'samui';
  const label = 'Загружаю сведения…';
  for (final design in ['classic', 'glass']) {
    for (final fails in [false, true]) {
      testWidgets(
        '$design first feature GET stays visible at 320×640, error=$fails',
        (tester) async {
          final catalog = auto.catalog();
          final house = facts.raw(city);
          SharedPreferences.setMockInitialValues({
            'appearance.design': design,
            'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
            'appearance.animations': false,
            'location.city': city,
            'location.cities': jsonEncode(catalog),
          });
          final response = Completer<http.Response>();
          final reads = <Uri>[];
          final writes = <String>[];
          final client = MockClient((request) async {
            if (request.method != 'GET') writes.add(request.url.path);
            final path = request.url.path;
            if (path == '/v1/cities') return fixture.jsonResponse(catalog);
            if (path == '/v1/city/houses') {
              return fixture.jsonResponse({
                'houses': [house],
                'total': 1,
              });
            }
            if (path == '/v1/feature/${fixture.id(city)}') {
              reads.add(request.url);
              return response.future;
            }
            return http.Response('', 404);
          });
          await http.runWithClient(() async {
            await launch(tester, width: 320, loadCities: true);
            tester.view.physicalSize = const Size(320, 640);
            await tester.pumpAndSettle();
            final tile = find.text('Каноническое здание $city').first;
            await Scrollable.ensureVisible(tester.element(tile), alignment: .3);
            await tester.pumpAndSettle();
            await tester.tap(tile.hitTestable());
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 500));
            await tester.pump();

            final status = find.text(label);
            expect(status.hitTestable(), findsOneWidget);
            final semantics = tester.getSemantics(status).getSemanticsData();
            expect(semantics.flagsCollection.isLiveRegion, isTrue);
            expect(semantics.label, contains(label));
            final scroll = Scrollable.of(tester.element(status)).position;
            expect(scroll.pixels, scroll.minScrollExtent);
            expect(
              find.descendant(
                of: find.byType(FeatureHouseLoader),
                matching: find.byType(LinearProgressIndicator),
              ),
              findsNothing,
            );
            expect(find.byType(ResearchDesk), findsNothing);
            await tester.pump(const Duration(seconds: 4));
            expect(status.hitTestable(), findsOneWidget);
            response.complete(
              fails
                  ? http.Response('', 503)
                  : fixture.jsonResponse({
                      ...fixture.detail(city),
                      'house': house,
                    }),
            );
            await tester.pumpAndSettle();
            expect(status, findsNothing);
            expect(find.bySemanticsLabel(label), findsNothing);
            expect(scroll.pixels, scroll.minScrollExtent);
            expect(reads.single.queryParameters, {'city': city});
            expect(writes, isEmpty);
          }, () => client);
        },
      );
    }
  }
}
