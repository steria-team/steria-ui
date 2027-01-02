import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/ui/glass/glass_home_page.dart';
import 'package:steriaf/ui/glass/glass_house_morph.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';

import 'launch.dart';

Finder flight(String part) => find.byKey(ValueKey('house-morph-$part-flight'));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('House identity is independent of ordering and unique by city/id', () {
    final photo = featuredHouses.first.photo!;
    HouseData sample(
      String city,
      String? id,
      String address, {
      HousePhoto? image,
    }) => HouseData(
      name: 'Any title',
      address: address,
      cityId: city,
      featureId: id,
      photo: image,
    );

    expect(
      houseMorphIdentity(sample('spb', 'way/1', 'Street 1', image: photo)),
      houseMorphIdentity(
        sample('spb', 'way/1', 'Renamed street', image: photo),
      ),
    );
    expect(
      houseMorphIdentity(sample('spb', 'way/1', 'Street', image: photo)),
      isNot(
        houseMorphIdentity(sample('samui', 'way/1', 'Street', image: photo)),
      ),
    );
    expect(
      houseMorphIdentity(sample('spb', null, '  STREET  1 ', image: photo)),
      houseMorphIdentity(sample('spb', null, 'street 1', image: photo)),
    );
    expect(houseMorphIdentity(sample('spb', 'way/1', 'Street')), isNull);
    final keys = featuredHouses.map(houseMorphIdentity).toList();
    expect(keys, isNot(contains(null)));
    expect(keys.toSet(), hasLength(keys.length));
  });

  testWidgets('Photo, panel, title and year fly together and reverse', (
    tester,
  ) async {
    await launch(tester);
    final house = featuredHouses.first;
    final id = houseMorphIdentity(house)!;
    Finder hero(String part) => find.byWidgetPredicate(
      (w) => w is Hero && w.tag == houseMorphTag(id, part),
    );
    final photoStart = tester.getRect(hero('photo'));
    final panelStart = tester.getRect(hero('panel'));
    final titleStart = tester.getRect(hero('title'));

    await tester.tap(find.text(house.name));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    for (final part in ['photo', 'panel', 'title', 'year']) {
      expect(flight(part), findsOneWidget, reason: part);
    }
    final first = tester.getRect(flight('photo'));
    final firstPanel = tester.getRect(flight('panel'));
    expect(first.top, lessThan(photoStart.top));
    expect(firstPanel.height, greaterThan(panelStart.height));
    expect(
      find.descendant(of: flight('title'), matching: find.text(house.name)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: flight('year'), matching: find.text(house.year!)),
      findsOneWidget,
    );
    expect(
      find.text(house.name),
      findsOneWidget,
      reason: 'Title is shown by one flight, not both endpoint pages',
    );
    await tester.pump(const Duration(milliseconds: 120));
    final second = tester.getRect(flight('photo'));
    expect(second.top, lessThan(first.top));
    expect(
      tester.getRect(flight('panel')).height,
      greaterThan(firstPanel.height),
    );
    await tester.pumpAndSettle();
    expect(find.byType(GlassHousePage), findsOneWidget);
    for (final part in ['photo', 'panel', 'title', 'year']) {
      expect(flight(part), findsNothing);
    }
    final titleEnd = tester.getRect(hero('title'));
    expect(titleEnd.top, lessThan(tester.getRect(hero('year')).top));
    final name = tester.widget<Text>(
      find.descendant(of: hero('title'), matching: find.text(house.name)),
    );
    expect(name.style?.fontSize, 24);
    await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    for (final part in ['photo', 'panel', 'title', 'year']) {
      expect(flight(part), findsOneWidget, reason: 'reverse $part');
    }
    expect(tester.getRect(flight('title')), isNot(titleEnd));
    await tester.pumpAndSettle();
    expect(find.byType(GlassHousePage), findsNothing);
    expect(tester.getRect(hero('title')), titleStart);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Interrupting a push safely returns to the card', (tester) async {
    await launch(tester);
    await tester.tap(find.text(featuredHouses.first.name));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    Navigator.of(tester.element(find.byType(GlassHousePage))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(GlassHousePage), findsNothing);
    expect(flight('title'), findsNothing);
    await tester.tap(find.text(featuredHouses.first.name));
    await tester.pumpAndSettle();
    expect(find.byType(GlassHousePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final setting in ['app', 'system']) {
    testWidgets('$setting reduce motion prevents all shared-element flights', (
      tester,
    ) async {
      if (setting == 'app') {
        SharedPreferences.setMockInitialValues({
          'appearance.animations': false,
        });
      } else {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
      }
      await launch(tester);
      expect(find.byType(Hero), findsNothing);
      await tester.tap(find.text(featuredHouses.first.name));
      await tester.pump();
      expect(find.byType(GlassHousePage), findsOneWidget);
      expect(flight('photo'), findsNothing);
      expect(flight('panel'), findsNothing);
      expect(flight('title'), findsNothing);
      expect(flight('year'), findsNothing);
      await tester.pumpAndSettle();
    });
  }

  testWidgets('Text search opens normally without inventing a photo flight', (
    tester,
  ) async {
    await launch(tester);
    final context = tester.element(find.byType(GlassHomePage));
    GlassHousePage.open(
      context,
      const HouseData(name: 'Текстовый результат', address: 'Улица, 2'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(flight('photo'), findsNothing);
    expect(flight('panel'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Текстовый результат'), findsOneWidget);
    expect(find.text('Фото пока нет'), findsOneWidget);
  });

  testWidgets('Classic cards retain their ordinary route', (tester) async {
    SharedPreferences.setMockInitialValues({'appearance.design': 'classic'});
    await launch(tester, width: 600);
    await tester.tap(find.text(featuredHouses.first.name));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(flight('photo'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(HousePage), findsOneWidget);
  });

  testWidgets('Edge swipe can reverse a completed house transition', (
    tester,
  ) async {
    await launch(tester);
    await tester.tap(find.text(featuredHouses.first.name));
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(const Offset(2, 300));
    await gesture.moveBy(const Offset(120, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(220, 0));
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(GlassHousePage), findsNothing);
    expect(flight('panel'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Opening a photo card never requests AI or sign-in', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('', 404);
    });
    await http.runWithClient(() async {
      await launch(tester);
      requests.clear();
      await tester.tap(find.text(featuredHouses.first.name));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
      await tester.pumpAndSettle();
      expect(requests.where((r) => r.method != 'GET'), isEmpty);
      expect(
        requests.where(
          (r) =>
              r.url.path.contains('/auth') ||
              r.url.path.contains('purpose'),
        ),
        isEmpty,
      );
      final storedDrawings = [
        featuredHouses.first.illustration,
        featuredHouses.first.illustrationBeta,
        featuredHouses.first.illustrationApproximate,
      ].nonNulls.map(Uri.parse).toList();
      for (final request in requests.where(
        (request) => request.url.path.contains('illustration'),
      )) {
        expect(storedDrawings.any((path) =>
          path.path == request.url.path && path.query == request.url.query),
          isTrue, reason: 'Only exact supplied stored drawings may be read');
      }
    }, () => client);
  });

  testWidgets('Small screen and larger type retain the shared title', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.20;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await launch(tester, width: 320);
    tester.view.physicalSize = const Size(320, 650);
    await tester.pumpAndSettle();
    await tester.tap(find.text(featuredHouses.first.name));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(flight('title'), findsOneWidget);
    expect(flight('year'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text(featuredHouses.first.name), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Enabling system Reduce Motion while open stops the return morph',
    (tester) async {
      await launch(tester);
      await tester.tap(find.text(featuredHouses.first.name));
      await tester.pumpAndSettle();
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
      await tester.pump();
      expect(flight('photo'), findsNothing);
      expect(flight('panel'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.byType(GlassHousePage), findsNothing);
    },
  );
}
