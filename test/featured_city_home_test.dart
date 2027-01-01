import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/ui/widgets/building_reliability.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/api/owner_http.dart' show OwnerAccessTransport;
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/main.dart' show SteriaApp;
import 'package:steriaf/ui/widgets/research_provenance.dart';

import 'city_photo_parity_test.dart' as photo;
import 'launch.dart';
import 'metropolises_test.dart' as metro;
import 'nyc_manhattan_test.dart' as nyc;
import 'owner_access_gate_test.dart' as auth;

String id(String city, int number) =>
    city == 'nyc' ? 'nyc-oti-$number' : '$city-osm-way-$number';

String name(String city, int number) => 'Landmark $city $number';

Map<String, dynamic> row(String city, int number, {bool hasPhoto = true}) {
  final feature = id(city, number);
  final point = (nyc.catalog()['cities'] as List)
      .cast<Map<String, dynamic>>()
      .singleWhere((it) => it['id'] == city);
  final title = name(city, number);
  return {
    'city_id': city,
    'feature_id': feature,
    'r_name': title,
    'r_adress': 'Fixture address $number',
    'r_years_string': '1900',
    'lat': point['lat'],
    'lon': point['lon'],
    'building_facts': {
      'name': metro.fact(title),
      'address': metro.fact('Fixture address $number'),
      'years': metro.fact('1900'),
    },
    if (hasPhoto)
      'photo': {
        'url': '/v1/photo/${photo.imageId(city, feature)}',
        'page': 'https://commons.wikimedia.org/wiki/File:Fixture.jpg',
        'author': 'Fixture author',
        'license': 'CC BY-SA 4.0',
        'usage': 'display_only',
        'generation_eligible': false,
      }
    else
      'photo_reference': {
        'source_page': 'https://commons.wikimedia.org/wiki/File:Candidate.jpg',
        'source_title': 'Candidate source only',
        'subject_status': 'metadata_exact_unverified_visual',
        'license_status': 'unverified',
        'discovery_only': true,
      },
  };
}

Map<String, dynamic> firstPage(String city, {int count = 6}) => {
  'featured_houses': [
    for (var i = 1; i <= count; i++) row(city, i),
    row(city, 1),
    {
      ...row(city, 51, hasPhoto: false),
      'photo_reference': {
        'source_page': 'https://commons.wikimedia.org/wiki/File:Candidate.jpg',
        'subject_status': 'metadata_exact_unverified_visual',
        'license_status': 'unverified',
        'discovery_only': true,
      },
    },
    row(city == 'nyc' ? 'msk' : 'nyc', 52),
    {
      ...row(city, 54),
      'photo': {
        ...row(city, 54)['photo'] as Map<String, dynamic>,
        'license': 'Non-free',
      },
    },
    {
      ...row(city, 55),
      'photo': {
        ...row(city, 55)['photo'] as Map<String, dynamic>,
        'page': 'https://commons.wikimedia.org/wiki/Category:Fixture',
      },
    },
    {
      ...row(city, 53),
      'photo': {
        'url': 'https://example.org/not-published.jpg',
        'page': 'https://commons.wikimedia.org/wiki/File:Fixture.jpg',
        'author': 'Wrong image',
        'license': 'CC BY-SA 4.0',
      },
    },
  ],
  'houses': [
    row(city, 1, hasPhoto: false), // duplicate must not replace the photo
    row(city, 99, hasPhoto: false),
  ],
  'next_offset': 2,
  'total': 4,
};

void main() {
  for (final city in ['samui', 'msk', 'bangkok', 'nyc']) {
    test('$city featured rows are exact published photos and first-page only', () async {
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        final repo = CityFeatureRepository();
        final first = await repo.houses(city);
        expect(first.featured.map((it) => it.featureId),
            [for (var i = 1; i <= 6; i++) id(city, i)]);
        expect(first.featured.every((it) => it.photo != null), isTrue);
        final candidateRow = (firstPage(city)['featured_houses'] as List)
            .cast<Map<String, dynamic>>().singleWhere(
              (it) => it['feature_id'] == id(city, 51),
            );
        final candidate = HouseData.fromJson(candidateRow, cityId: city);
        expect(candidate.photoReference, isNotNull);
        expect(candidate.photo, isNull);
        expect(first.featured.any((it) => it.featureId == id(city, 51)), isFalse);
        expect(first.featured.first.photo!.credit, 'Fixture author, CC BY-SA 4.0, Викисклад');
        expect(first.houses.length, 2);
        expect(first.nextOffset, 2);
        expect((await repo.houses(city, offset: 2)).featured, isEmpty);
        expect(requests.map((r) => r.method), ['GET', 'GET']);
        expect(requests.every((r) => r.url.queryParameters['city'] == city), isTrue);
        final target = BuildingShareTarget.forHouse(first.featured.first)!;
        expect(target.city, city);
        expect(target.id, id(city, 1));
      }, () => MockClient((r) async {
        requests.add(r);
        return metro.jsonResponse(firstPage(city));
      }));
    });

    for (final design in ['glass', 'classic']) {
      testWidgets('$city $design: the catalogue survives leaving and coming back',
        (tester) async {
          // The page offset (a double) and the fold state of «Дополнительная
          // информация» (a bool) once shared one PageStorage slot. After a
          // scroll, coming back to the city threw and a grey box hid every
          // building.
          SharedPreferences.setMockInitialValues({
            'appearance.design': design,
            'appearance.animations': false,
            'location.city': city,
            'location.cities': json.encode(nyc.catalog()),
          });
          await http.runWithClient(() async {
            await launch(tester, loadCities: true);
            final page = find.byType(Scrollable).first;
            final card = find.byKey(ValueKey('feed-house-$city-${id(city, 1)}'));
            final cities = tester.element(page).read<CityCubit>();
            final navigator = tester.element(page).read<NavigatorBloc>();
            final here = cities.state;
            double offset() => tester.state<ScrollableState>(page).position.pixels;

            Future<void> leaveAndReturn({bool unfolded = false}) async {
              final before = offset();
              await cities.choose(cities.cities.firstWhere((it) => it.id == 'spb'));
              await tester.pumpAndSettle();
              await cities.choose(here);
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
              expect(find.byType(ErrorWidget), findsNothing);
              if (!unfolded) expect(card, findsOneWidget);
              expect(offset(), before);

              navigator.add(const NavigatorChangePageByIndex(SteriaDestination.settings));
              await tester.pumpAndSettle();
              navigator.add(const NavigatorChangePageByIndex(SteriaDestination.search));
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
              expect(find.byType(ErrorWidget), findsNothing);
              if (!unfolded) expect(card, findsOneWidget);
            }

            expect(card, findsOneWidget);
            await tester.drag(page, const Offset(0, -120));
            await tester.pumpAndSettle();
            expect(offset(), greaterThan(0));
            await leaveAndReturn();
            if (city == 'samui') return;

            // The other way round: unfolding must not break the saved offset.
            await tester.drag(page, const Offset(0, 400));
            await tester.pumpAndSettle();
            await tester.tap(find.text('Дополнительная информация'));
            await tester.pumpAndSettle();
            await leaveAndReturn(unfolded: true);
            expect(find.byKey(ValueKey('city-coverage-$city')), findsOneWidget,
                reason: 'The fold state is remembered too.');
            // The long New York credits push the first card out of the viewport.
            await tester.scrollUntilVisible(card, 200, scrollable: page);
            expect(card, findsOneWidget);
          }, () => MockClient((r) async => switch (r.url.path) {
            '/v1/cities' => metro.jsonResponse(nyc.catalog()),
            '/v1/city/houses' => metro.jsonResponse(firstPage(city)),
            _ => http.Response('', 404),
          }));
        });
    }

    for (final design in ['glass', 'classic']) {
      testWidgets('$city $design: curated home, exact click, ordinary search, no paid calls',
        (tester) async {
          SharedPreferences.setMockInitialValues({
            'appearance.design': design,
            'appearance.animations': false,
            'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
            'location.city': city,
            'location.cities': json.encode(nyc.catalog()),
          });
          final requests = <http.Request>[];
          final first = id(city, 1);
          final other = id(city, 99);
          final count = city == 'msk' || city == 'nyc' ? 7 : 6;
          Finder card(int number) =>
              find.byKey(ValueKey('feed-house-$city-${id(city, number)}'));
          Finder searchPhoto(Finder parent) => find.descendant(
            of: parent,
            matching: find.byKey(ValueKey(design == 'glass'
                ? 'discover-card-photo' : 'classic-discovery-photo')),
          );
          void noReliability() {
            expect(find.byType(BuildingReliabilitySummary), findsNothing);
            expect(find.byType(AiFoundBadge), findsNothing);
            expect(find.byType(SourceReportedBadge), findsNothing);
            expect(find.textContaining('не проверено'), findsNothing);
            expect(find.textContaining('Есть разночтения'), findsNothing);
          }
          await http.runWithClient(() async {
            await launch(tester, width: design == 'glass' ? 320 : 390, loadCities: true);
            expect(card(1), findsOneWidget);
            expect(card(count), findsNothing,
                reason: 'Offscreen curated rows must not mount initially.');
            expect(card(99), findsNothing);
            expect(card(51), findsNothing);
            expect(find.byType(GlassHousePage), findsNothing);
            expect(find.byType(HousePage), findsNothing);
            expect(searchPhoto(card(1)), findsOneWidget);
            expect(find.byKey(const ValueKey('feed-filter-count')), findsNothing);
            noReliability();
            // Flutter tests cannot resolve this fake network image; its failure
            // retains the real title and exact card rather than inventing art.
            expect(find.text('Фото не загрузилось'), findsWidgets);
            final before = requests.where((r) => r.url.path == '/v1/city/houses').length;
            final more = find.byKey(ValueKey('$city-more'));
            await tester.scrollUntilVisible(card(count), 300,
                scrollable: find.byType(Scrollable).first);
            expect(card(count), findsOneWidget);
            expect(searchPhoto(card(count)), findsOneWidget);
            await tester.scrollUntilVisible(more, 300,
                scrollable: find.byType(Scrollable).first);
            await tester.pumpAndSettle();
            await tester.tap(more);
            await tester.pumpAndSettle();
            await tester.scrollUntilVisible(card(99), 200,
                scrollable: find.byType(Scrollable).first);
            expect(card(99), findsOneWidget);
            expect(searchPhoto(card(99)), findsNothing);
            expect(find.text('Candidate source only'), findsNothing);
            expect(find.text('Открыть оригинал'), findsNothing);
            expect(requests.where((r) => r.url.path == '/v1/city/houses').length, before);
            await tester.scrollUntilVisible(card(1), -300,
                scrollable: find.byType(Scrollable).first);
            expect(searchPhoto(card(1)), findsOneWidget);
            await tester.pumpAndSettle();
            await tester.tap(card(1).hitTestable());
            await tester.pumpAndSettle();
            expect(find.byType(BuildingReliabilitySummary), findsOneWidget);
            expect(
              design == 'glass'
                  ? tester.widget<GlassHousePage>(find.byType(GlassHousePage)).allowEntry
                  : tester.widget<HousePage>(find.byType(HousePage)).allowEntry,
              isTrue,
              reason: 'A deliberate visible result tap keeps the core entry marker.',
            );
            expect(requests.any((r) => r.url.path == '/v1/feature/$first' &&
                r.url.queryParameters['city'] == city), isTrue);
            Navigator.of(tester.element(find.byType(BuildingReliabilitySummary))).pop();
            await tester.pumpAndSettle();
            expect(requests.where((r) => r.url.path == '/v1/city/houses').length,
                before, reason: 'A read-only card return is not a catalogue commit.');
            final field = find.byType(EditableText);
            await tester.tap(field);
            await tester.enterText(field, 'Landmark $city 99');
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
            final suggestion = find.byKey(ValueKey('suggestion-$other'));
            expect(suggestion, findsOneWidget);
            noReliability();
            await tester.tap(suggestion);
            await tester.pumpAndSettle();
            expect(find.byType(BuildingReliabilitySummary), findsOneWidget);
            expect(
              design == 'glass'
                  ? tester.widget<GlassHousePage>(find.byType(GlassHousePage)).allowEntry
                  : tester.widget<HousePage>(find.byType(HousePage)).allowEntry,
              isTrue,
              reason: 'A deliberate visible result tap keeps the core entry marker.',
            );
            expect(requests.any((r) => r.url.path == '/v1/feature/$other' &&
                r.url.queryParameters['city'] == city), isTrue);
            expect(requests.every((r) => r.method == 'GET' &&
                !r.url.queryParameters.containsKey('auto_photo')), isTrue);
            expect(tester.takeException(), isNull);
          }, () => MockClient((r) async {
            requests.add(r);
            final p = r.url.path;
            if (p == '/v1/cities') return metro.jsonResponse(nyc.catalog());
            if (p == '/v1/city/houses') return metro.jsonResponse(firstPage(city, count: count));
            if (p == '/v1/suggest') return metro.jsonResponse({
              'suggestions': [{
                'type': 'house', 'title': name(city, 99),
                'subtitle': 'Fixture address 99', 'query': name(city, 99),
                'city_id': city, 'feature_id': other,
              }],
            });
            if (p == '/v1/house') return metro.jsonResponse(row(city, 99, hasPhoto: false));
            if (p == '/v1/feature/$first' || p == '/v1/feature/$other') {
              final number = p.endsWith(first) ? 1 : 99;
              final house = row(city, number, hasPhoto: number == 1);
              return metro.jsonResponse({
                'city': city, 'id': id(city, number),
                'name': name(city, number), 'address': house['r_adress'],
                'status': 'partial', 'house': house,
                'building_facts': house['building_facts'],
                'lat': house['lat'], 'lon': house['lon'],
                'photo_status': number == 1 ? 'ready' : 'not_tried',
              });
            }
            return http.Response('', 404);
          }));
        },
      );
    }
  }

  for (final (city, count) in [('samui', 0), ('msk', 2)]) {
    testWidgets('$city partial or old manifest never invents card/photo', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'glass',
        'appearance.animations': false,
        'location.city': city,
        'location.cities': json.encode(nyc.catalog()),
      });
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        await launch(tester, width: 390, loadCities: true);
        Finder card(int number) => find.byKey(
          ValueKey('feed-house-$city-${id(city, number)}'),
        );
        if (count == 0) {
          expect(card(99), findsOneWidget);
        } else {
          expect(card(1), findsOneWidget);
          await tester.scrollUntilVisible(card(2), 220,
              scrollable: find.byType(Scrollable).first);
          expect(card(2), findsOneWidget);
          expect(card(3), findsNothing);
          expect(card(99), findsNothing);
          final more = find.byKey(ValueKey('$city-more'));
          await tester.scrollUntilVisible(more, 200,
              scrollable: find.byType(Scrollable).first);
          await tester.pumpAndSettle();
          await tester.tap(more);
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(card(99), 200,
              scrollable: find.byType(Scrollable).first);
          expect(card(99), findsOneWidget);
        }
        expect(card(51), findsNothing);
        expect(requests.where((r) => r.url.path == '/v1/city/houses').length, 1);
        expect(requests.every((r) => r.method == 'GET'), isTrue);
        expect(tester.takeException(), isNull);
      }, () => MockClient((r) async {
        requests.add(r);
        if (r.url.path == '/v1/cities') return metro.jsonResponse(nyc.catalog());
        if (r.url.path == '/v1/city/houses') {
          return metro.jsonResponse({
            'houses': [row(city, 99, hasPhoto: false)],
            'total': 1,
            if (count > 0) 'featured_houses': [
              for (var i = 1; i <= count; i++) row(city, i),
            ],
          });
        }
        return http.Response('', 404);
      }));
    });
  }

  testWidgets('verified owner home uses authenticated curated bytes without opening or starting a card', (tester) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design': 'glass',
      'appearance.animations': false,
      'location.city': 'msk',
      'account.session': 'fixture-owner',
    });
    final requests = <http.Request>[];
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );
    try {
      await http.runWithClient(() async {
        final (account, transport) = await auth.mount(
          tester, address: auth.publicSite, design: 'glass',
        );
        final card = find.byKey(ValueKey('feed-house-msk-${id('msk', 1)}'));
        for (var i = 0; i < 20 && card.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(card, findsOneWidget);
        final context = tester.element(card);
        final house = HouseData.fromJson(row('msk', 1), cityId: 'msk');
        await tester.runAsync(() async {
          await precacheImage(houseImage(house.photo!), context);
        });
        await tester.pumpAndSettle();
        expect(find.byType(SteriaApp), findsOneWidget);
        expect(card, findsOneWidget);
        expect(find.byType(GlassHousePage), findsNothing);
        expect(find.byType(HousePage), findsNothing);
        expect(find.byType(BuildingReliabilitySummary), findsNothing);
        expect(find.text('Фото не загрузилось'), findsNothing);
        final featureMedia = '/v1/photo/${photo.imageId('msk', id('msk', 1))}';
        expect(requests.any((r) => r.url.path == featureMedia), isTrue);
        final protected = requests.where((r) =>
            !const ['/v1/auth', '/v1/auth/owner'].contains(r.url.path));
        expect(protected.every((r) => r.headers['Authorization'] == 'Bearer fixture-owner'), isTrue);
        expect(requests.every((r) => r.method == 'GET' &&
            !r.url.path.contains('/entry') &&
            r.url.queryParameters['session'] == null), isTrue);
        final cities = tester.element(card).read<CityCubit>();
        expect(cities.featuredFeedCache('msk'), contains(id('msk', 1)));
        await account.signOut();
        await tester.pumpAndSettle();
        expect(find.byType(SteriaApp), findsNothing);
        expect(transport.isOpen, isFalse);
        expect(cities.featuredFeedCache('msk'), isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await account.close();
      }, () => MockClient((r) async {
        requests.add(r);
        final p = r.url.path;
        if (p == '/v1/auth') return metro.jsonResponse({'providers': ['yandex']});
        if (p == '/v1/auth/owner') return metro.jsonResponse({'owner': true});
        if (p == '/v1/cities') return metro.jsonResponse(nyc.catalog());
        if (p == '/v1/city/houses') return metro.jsonResponse({
          'houses': [], 'total': 1, 'featured_houses': [row('msk', 1)],
        });
        if (p.startsWith('/v1/photo/')) return http.Response.bytes(png, 200);
        return http.Response('', 404);
      }));
    } finally {
      OwnerAccessTransport.active?.revoke();
      OwnerAccessTransport.active = null;
    }
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('Petersburg $design original featured photos and plain home', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design, 'appearance.animations': false,
        'location.city': 'spb', 'location.cities': json.encode(nyc.catalog()),
      });
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        await launch(tester, width: design == 'glass' ? 320 : 390, loadCities: true);
        expect(find.text(featuredHouses.first.name), findsWidgets);
        expect(find.byType(BuildingReliabilitySummary), findsNothing);
        expect(find.byType(SourceReportedBadge), findsNothing);
        expect(requests.where((r) => r.url.path == '/v1/city/houses'), isEmpty);
      }, () => MockClient((r) async {
        requests.add(r);
        return r.url.path == '/v1/cities' ? metro.jsonResponse(nyc.catalog()) : http.Response('', 404);
      }));
    });
  }
}
