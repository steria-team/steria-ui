import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/app_version.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/main.dart';
import 'package:steriaf/ui/glass/glass_app.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/house_image.dart';

import 'launch.dart';
import 'settings_navigation.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Glass design is the default', (tester) async {
    await launch(tester);

    expect(find.byType(GlassApp), findsOneWidget);
    expect(find.byType(CupertinoTextField), findsOneWidget);
    expect(find.text('Название улицы и номер дома'), findsOneWidget);
  });

  testWidgets('Tabs change by tap and by drag', (tester) async {
    await launch(tester);
    final bar = find.byType(GlassTabBar);
    int index() => tester.widget<GlassTabBar>(bar).index;

    expect(find.descendant(of: bar, matching: find.text('Избранное')),
        findsNothing);

    await tester.tap(find.descendant(of: bar, matching: find.text('Настройки')));
    await tester.pumpAndSettle();
    expect(index(), 1);

    await tester.tap(find.descendant(of: bar, matching: find.text('Поиск')));
    await tester.pumpAndSettle();
    expect(index(), 0);

    await tester.timedDrag(
        bar, const Offset(150, 0), const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(index(), 1);
  });

  testWidgets('A card opens the house and the button closes it',
      (tester) async {
    await launch(tester);

    await tester.tap(find.text('Исаакиевский собор'));
    await tester.pumpAndSettle();
    expect(find.byType(GlassHousePage), findsOneWidget);
    expect(find.textContaining('CC BY-SA'), findsOneWidget);

    await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
    await tester.pumpAndSettle();
    expect(find.byType(GlassHousePage), findsNothing);
  });

  testWidgets('The previous design can be turned on, is remembered, and back',
      (tester) async {
    // The test font is far wider than the real one, and the classic settings
    // do not shrink their text, so an iPhone width would overflow here only.
    await launch(tester, width: 600);
    await tester.tap(find.text('Настройки').last);
    await tester.pumpAndSettle();
    await openCompactSettingsSection(tester, 'about');
    await tester.scrollUntilVisible(find.text(dataCredit), 160,
        scrollable: find.byType(Scrollable).hitTestable().first);
    expect(find.text(dataCredit), findsOneWidget);
    await returnToSettingsRoot(tester);
    await openCompactSettingsSection(tester, 'appearance');
    await tapSettingsItem(tester, find.byKey(const ValueKey('settings-design-classic')));
    await tester.pumpAndSettle();
    expect(find.byType(GlassApp), findsNothing);
    expect(find.text('Дизайн'), findsOneWidget);
    await tester.scrollUntilVisible(find.text(dataCredit), 160, scrollable: find.byType(Scrollable).last);
    expect(find.text(dataCredit), findsOneWidget);

    await launch(tester, width: 600);
    expect(find.byType(ClassicApp), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Избранное'), findsNothing);
    expect(find.text('Воспользуйся строкой поиска внизу'), findsOneWidget);

    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Новый'));
    await tester.pumpAndSettle();
    expect(find.byType(GlassApp), findsOneWidget);
    expect(find.byType(ClassicApp), findsNothing);
  });

  testWidgets('Reduce Motion replaces tab motion with only a short fade',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await launch(tester);

    await tester.tap(find.text('Настройки').last);
    await tester.pump();
    await tester.pump();
    expect(tester.widget<GlassTabBar>(find.byType(GlassTabBar)).index, 1);
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.hasRunningAnimations, isFalse);
  });

  test('Shown version matches pubspec.yaml', () {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains(RegExp('^version: ${RegExp.escape(appVersion)}\$', multiLine: true)),
    );
  });

  testWidgets('In the previous design a card opens more than once',
      (tester) async {
    SharedPreferences.setMockInitialValues({'appearance.design': 'classic'});
    await launch(tester, width: 600);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Исаакиевский собор'));
      await tester.pumpAndSettle();
      expect(find.byType(HousePage), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('CC BY-SA'), 120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('CC BY-SA'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(HousePage), findsNothing);
    }
  });

  test('Every building on the home page has a photo with a credit', () {
    for (final house in featuredHouses) {
      final photo = house.photo!;
      expect(photo.author, isNotEmpty, reason: house.name);
      expect(photo.license, isNotEmpty, reason: house.name);
      expect(File(photo.asset!).existsSync(), isTrue, reason: house.name);
    }
  });

  testWidgets('A photo shows an indicator until it is loaded', (tester) async {
    imageCache.clear();
    final photo = featuredHouses.first.photo!;
    await tester.pumpWidget(MaterialApp(home: HouseImage(photo: photo)));
    expect(find.byType(CupertinoActivityIndicator), findsOneWidget);

    await tester.runAsync(() => precacheImage(
        houseImage(photo), tester.element(find.byType(HouseImage))));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoActivityIndicator), findsNothing);
  });
}
