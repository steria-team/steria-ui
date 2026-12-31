import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/card_media_stretch.dart';
import 'package:steriaf/ui/widgets/copy_address.dart';

import 'launch.dart';

const _house = HouseData(
  cityId: 'msk',
  featureId: 'msk-osm-way-123',
  name: 'Точный дом',
  address: 'Улица, 1',
);
const _year = CardFact(field: 'years', title: 'Год постройки', value: '1900');
const _address = CardFact(field: 'address', title: 'Адрес', value: 'Улица, 1');
const _unknownStyle = CardFact(field: 'style', title: 'Стиль', value: '');
const _lateStyle = CardFact(field: 'style', title: 'Стиль', value: 'Новый источник стиля');
const _purpose = CardFact(field: 'purpose', title: 'Назначение', value: 'Читаемое назначение');
const _architect = CardFact(field: 'architect', title: 'Архитектор', value: 'Известный архитектор');
const _initial = [_year, _unknownStyle, _purpose, _address, _architect];
const _enriched = [_year, _lateStyle, _purpose, _address, _architect];

Widget _factsFixture(ScrollController scroll,
    ValueNotifier<List<CardFact>> facts,
    {required bool glass, bool loading = false}) => MaterialApp(
  theme: glass ? glassThemeData(Brightness.dark) : ThemeData.light(),
  home: Scaffold(body: SingleChildScrollView(
    controller: scroll,
    child: Column(children: [
      const SizedBox(height: 180),
      ValueListenableBuilder<List<CardFact>>(
        valueListenable: facts,
        builder: (context, current, _) => BuildingCardFacts(
          house: _house, facts: current,
          mode: ResearchAccuracy.balanced,
          stabilizeLateFacts: glass, loading: loading,
          scrollController: scroll,
          afterPrimary: const SizedBox(height: 52),
          row: (i, fact) => SizedBox(
            height: fact.field == 'style' ? 122 : 80,
            child: Text(fact.value, key: ValueKey('fixture-${fact.field}')),
          ),
        ),
      ),
      const SizedBox(height: 800),
    ]),
  )),
);

void main() {
  testWidgets('Glass late fact preserves an unchanged visible reading row', (tester) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final facts = ValueNotifier<List<CardFact>>(_initial);
    final scroll = ScrollController();
    await tester.pumpWidget(_factsFixture(scroll, facts, glass: true));
    await tester.pumpAndSettle();
    // Only the unchanged purpose/architect rows are in the reading window.
    scroll.jumpTo(400);
    await tester.pumpAndSettle();
    final target = find.byKey(const ValueKey('fixture-purpose'));
    final before = tester.getTopLeft(target).dy;
    facts.value = _enriched;
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Новый источник стиля'), findsOneWidget);
    expect(find.text('Читаемое назначение'), findsOneWidget);
    expect(tester.getTopLeft(target).dy, closeTo(before, 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    scroll.dispose(); facts.dispose();
  });

  for (final glass in [true, false]) {
    testWidgets('${glass ? 'Glass' : 'Classic'} late additive data during active scroll', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final facts = ValueNotifier<List<CardFact>>(_initial);
      final scroll = ScrollController();
      await tester.pumpWidget(_factsFixture(scroll, facts, glass: glass));
      await tester.pumpAndSettle();
      scroll.jumpTo(340);
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(const Offset(180, 700));
      await gesture.moveBy(const Offset(0, -45));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 16));
      expect(scroll.position.isScrollingNotifier.value, isTrue);
      final target = find.byKey(const ValueKey('fixture-purpose'));
      final before = tester.getTopLeft(target).dy;
      facts.value = _enriched;
      await tester.pump();
      if (glass) {
        expect(find.text('Новый источник стиля'), findsNothing);
        expect(tester.getTopLeft(target).dy, closeTo(before, 1));
      } else {
        expect(find.text('Новый источник стиля'), findsOneWidget,
            reason: 'Classic projection remains immediate');
      }
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(find.text('Новый источник стиля'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      scroll.dispose(); facts.dispose();
    });
  }

  testWidgets('accuracy change immediately removes a withheld value during a held addition', (tester) async {
    final scroll = ScrollController();
    var projection = (facts: _initial, mode: ResearchAccuracy.balanced, filtered: const <String>{});
    late StateSetter change;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, setState) {
        change = setState;
        return SingleChildScrollView(
          controller: scroll,
          child: Column(children: [
            const SizedBox(height: 250),
            BuildingCardFacts(
              house: _house, facts: projection.facts, mode: projection.mode,
              filteredFields: projection.filtered, stabilizeLateFacts: true,
              scrollController: scroll,
              row: (_, fact) => SizedBox(height: 80, child: Text(fact.value)),
            ),
            const SizedBox(height: 800),
          ]),
        );
      },
    ))));
    await tester.pumpAndSettle();
    scroll.jumpTo(200);
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(const Offset(150, 500));
    await gesture.moveBy(const Offset(0, -70));
    await tester.pump(const Duration(milliseconds: 16));
    expect(scroll.position.isScrollingNotifier.value, isTrue);
    change(() => projection = (facts: _enriched, mode: ResearchAccuracy.balanced, filtered: const <String>{}));
    await tester.pump();
    expect(find.text('Новый источник стиля'), findsNothing);
    const withheld = CardFact(field: 'purpose', title: 'Назначение', value: '');
    change(() => projection = (facts: const [_year, _lateStyle, withheld, _address, _architect],
        mode: ResearchAccuracy.strict, filtered: const {'purpose'}));
    await tester.pump();
    expect(find.text('Читаемое назначение'), findsNothing);
    expect(find.text('Новый источник стиля'), findsOneWidget);
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(find.text('Читаемое назначение'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    scroll.dispose();
    expect(tester.takeException(), isNull);
  });

  for (final setting in ['normal', 'system', 'app']) {
    testWidgets('Glass direct pull/cancel and compact title, motion=$setting', (tester) async {
      final reduced = setting != 'normal';
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'glass',
        'appearance.animations': setting != 'app',
        'appearance.themeMode': reduced ? 'dark' : 'light',
      });
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: setting == 'system');
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      if (reduced) {
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        // Enter the existing card through a visible home tile first.
        // Then exercise the actual narrow large-text card, not the unrelated
        // home screen under its bottom search overlay.
        await launch(tester, width: 390);
        await tester.tap(find.text('Исаакиевский собор'));
        await tester.pumpAndSettle();
        if (reduced) {
          tester.view.physicalSize = const Size(320, 844);
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          await tester.pumpAndSettle();
        }
        final media = find.byType(CardMediaStretch);
        expect(media, findsOneWidget);
        final scale = tester.widget<CardMediaStretch>(media).scale;
        final title = find.byKey(const ValueKey('glass-house-sticky-title'));
        expect(title, findsNothing);
        final pull = await tester.startGesture(const Offset(150, 160));
        await pull.moveBy(const Offset(0, 60));
        await tester.pump(const Duration(milliseconds: 16));
        await pull.moveBy(const Offset(0, 70));
        await tester.pump(const Duration(milliseconds: 16));
        expect(scale.value, greaterThan(1));
        expect(scale.value, lessThanOrEqualTo(1.12));
        await pull.cancel();
        await tester.pump();
        if (reduced) expect(scale.value, 1);
        await tester.pumpAndSettle();
        expect(scale.value, closeTo(1, .0001));
        final list = tester.widget<ListView>(
          find.ancestor(of: media, matching: find.byType(ListView)).first,
        );
        final scroll = list.controller!;
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(title, findsOneWidget);
        scroll.jumpTo(0);
        await tester.pumpAndSettle();
        expect(title, findsNothing);
        expect(requests.where((r) => r.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
      }, () => MockClient((r) async {
        requests.add(r);
        return http.Response('', 404);
      }));
    });
  }

  for (final glass in [false, true]) {
    testWidgets('copy has two-second accessible confirmation, glass=$glass', (tester) async {
      tester.view.physicalSize = const Size(320, 844);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final semantics = tester.ensureSemantics();
      // WidgetTester checks handles before addTearDown executes.
      try {
      final copied = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text']);
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      const address = 'Очень длинный адрес, дом 6, строение 1';
      await tester.pumpWidget(MaterialApp(
        theme: glass ? glassThemeData(Brightness.dark) : ThemeData.light(),
        home: const Scaffold(body: SingleChildScrollView(
          padding: EdgeInsets.all(16),
          child: CopyAddressValue(
            address: address, style: TextStyle(fontSize: 17), icon: Icons.copy,
          ),
        )),
      ));
      final button = find.byKey(const ValueKey('house-copy-address'));
      final check = find.byKey(const ValueKey('house-copy-address-confirmed'));
      final label = find.bySemanticsLabel('Скопировать адрес: $address');
      expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
      expect(tester.getSemantics(label).getSemanticsData().hasFlag(SemanticsFlag.isFocusable), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(tester.getSemantics(label).getSemanticsData().hasFlag(SemanticsFlag.isFocused), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(copied, [address]);
      expect(check, findsOneWidget);
      final data = tester.getSemantics(label).getSemanticsData();
      expect(data.value, 'Адрес скопирован');
      expect(data.flagsCollection.isLiveRegion, isTrue);
      expect(find.text('Адрес скопирован'), findsNothing,
          reason: 'The control, not a second toast, confirms success');
      await tester.pump(const Duration(milliseconds: 1900));
      expect(check, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      expect(check, findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(copied, [address, address]);
      expect(check, findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(check, findsNothing);
      expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });
  }
}
