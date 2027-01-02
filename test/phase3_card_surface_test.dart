import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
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

  for (final centered in [false, true]) {
    testWidgets('held late facts retain loading space, centered=$centered', (tester) async {
      final facts = ValueNotifier<List<CardFact>>(_initial);
      final contact = ValueNotifier(false);
      final scroll = ScrollController();
      await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: SingleChildScrollView(controller: scroll, child: Column(children: [
          const SizedBox(height: 250),
          ValueListenableBuilder<List<CardFact>>(valueListenable: facts,
            builder: (context, current, _) => BuildingCardFacts(
              house: _house, facts: current, mode: ResearchAccuracy.balanced,
              stabilizeLateFacts: true, centeredSheetYear: centered,
              activeContact: contact, scrollController: scroll,
              loading: identical(current, _initial),
              afterPrimary: identical(current, _initial)
                  ? const SizedBox(height: 52) : const SizedBox.shrink(),
              row: (_, fact) => SizedBox(height: 80,
                child: Text(fact.value, key: ValueKey('held-${fact.field}'))),
            )),
          const SizedBox(height: 800),
        ])),
      )));
      await tester.pumpAndSettle();
      scroll.jumpTo(300);
      await tester.pumpAndSettle();
      final target = find.byKey(const ValueKey('held-purpose'));
      final before = tester.getTopLeft(target).dy;
      contact.value = true;
      facts.value = _enriched;
      await tester.pump();
      expect(find.text('Новый источник стиля'), findsNothing);
      expect(tester.getTopLeft(target).dy, closeTo(before, 1));
      contact.value = false;
      await tester.pumpAndSettle();
      expect(find.text('Новый источник стиля'), findsOneWidget);
      expect(tester.getTopLeft(target).dy, closeTo(before, 1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      scroll.dispose(); contact.dispose(); facts.dispose();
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

  for (final cancel in [false, true]) {
    testWidgets('Glass exact legacy partial purpose waits for held pointer and release (cancel=$cancel)', (tester) async {
      final legacy = HouseData.fromJson({
        'r_name': 'Тестовый дом',
        'r_adress': 'Тестовая улица, дом 42',
        'r_years_string': '1900',
        'r_architect': 'Тестовый архитектор',
        'r_style': 'Классицизм',
        'lat': 59.9345,
        'lon': 30.3075,
      });
      final exact = BuildingResearchIdentity.of(legacy)!;
      final catalog = {'cities': [{...City.spb.toJson(), 'building_research_enabled': true}]};
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'glass',
        'appearance.animations': false,
        'location.cities': jsonEncode(catalog),
        'location.city': 'spb',
      });
      http.Response json(Object body) => http.Response.bytes(
        utf8.encode(jsonEncode(body)), 200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
      final read = Completer<http.Response>();
      final writes = <String>[];
      var requested = false;
      await http.runWithClient(() async {
        await launch(tester);
        GlassHousePage.open(tester.element(find.byType(Scaffold).first), legacy,
            allowEntry: false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(requested, isTrue);
        expect(find.text('Тестовое назначение'), findsNothing);
        final facts = find.byType(BuildingCardFacts);
        final card = tester.widget<BuildingCardFacts>(facts);
        final controller = card.scrollController!;
        final architect = find.text('Тестовый архитектор');
        expect(architect, findsOneWidget);
        // Keep the existing architect row in the reading viewport, then
        // physically hold a finger while the exact read finishes.
        final above = tester.getTopLeft(architect).dy;
        // Leave room for the real gesture: the canonical card is shorter
        // than the old page, and dragging at its end animates the platform's
        // overscroll stretch independently from late-fact stabilization.
        final gestureLimit = (controller.position.maxScrollExtent - 100)
            .clamp(0.0, controller.position.maxScrollExtent).toDouble();
        controller.jumpTo((controller.offset + above - 180)
            .clamp(0.0, gestureLimit).toDouble());
        await tester.pump();
        expect(controller.position.maxScrollExtent - controller.offset,
            greaterThanOrEqualTo(100));
        final gesture = await tester.startGesture(const Offset(195, 600));
        await gesture.moveBy(const Offset(0, -24));
        await tester.pump(const Duration(milliseconds: 40));
        await gesture.moveBy(const Offset(0, -20));
        await tester.pump(const Duration(milliseconds: 40));
        expect(card.activeContact?.value, isTrue);
        // Even if a browser's scroll activity pauses while the finger
        // remains down, the raw contact must preserve the projection.
        (controller.position as ScrollPositionWithSingleContext).goIdle();
        await tester.pump();
        // Move the unchanged architect row as high as the content permits.
        // The purpose inserted above it must preserve this reading position.
        controller.jumpTo((controller.offset + tester.getTopLeft(architect).dy - 85)
            .clamp(0.0, controller.position.maxScrollExtent).toDouble());
        await tester.pump();
        expect(controller.position.isScrollingNotifier.value, isFalse);
        final heldY = tester.getTopLeft(architect).dy;
        read.complete(json({
          'city': 'spb', 'id': exact.id, 'requested_id': exact.id,
          'status': 'partial', 'stage': 'done',
          'search_available': false, 'entry_available': false,
          'free_status': 'known', 'auto_status': 'disabled',
          'auto_image_status': 'disabled', 'accuracy': 'balanced',
          'building_facts': {'purpose': {
            'value': 'Тестовое назначение', 'confidence': 'source_reported',
            'sources': [{'value': 'Тестовое назначение', 'confidence': 'source_reported',
              'source': {'url': 'https://example.org/mock/archive', 'title': 'Synthetic fixture'}}],
          }},
          'found_fields': ['purpose'], 'missing_fields': [], 'filtered_fields': [],
        }));
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          expect(find.text('Тестовое назначение'), findsNothing);
          expect(tester.getTopLeft(architect).dy, closeTo(heldY, 1));
          expect(card.activeContact?.value, isTrue);
        }
        if (cancel) {
          await gesture.cancel();
        } else {
          await gesture.up();
        }
        await tester.pumpAndSettle();
        expect(card.activeContact?.value, isFalse);
        expect(find.text('Тестовое назначение'), findsOneWidget);
        expect(tester.getTopLeft(architect).dy, closeTo(heldY, 1));
        final actual = tester.widget<BuildingCardFacts>(facts);
        final purpose = actual.facts.singleWhere((f) => f.field == 'purpose');
        expect(purpose.accuracy?.confidence, BuildingFactConfidence.sourceReported);
        expect(purpose.accuracy?.sources.single.url?.host, 'example.org');
        expect(writes, isEmpty);
        expect(tester.takeException(), isNull);
      }, () => MockClient((request) async {
        if (request.method != 'GET') writes.add(request.url.path);
        if (request.url.path == '/v1/cities') return json(catalog);
        if (request.url.path == '/v1/building-research/${exact.id}') {
          requested = true;
          return read.future;
        }
        return http.Response('', 404);
      }));
    });
  }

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
        final title = find.byKey(const ValueKey('building-sheet-scrolled-header'));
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

  testWidgets('enabling Reduce Motion stops an in-flight media return', (tester) async {
    SharedPreferences.setMockInitialValues({'appearance.design': 'glass'});
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      await launch(tester);
      await tester.tap(find.text('Исаакиевский собор'));
      await tester.pumpAndSettle();
      final scale = tester.widget<CardMediaStretch>(find.byType(CardMediaStretch)).scale;
      final pull = await tester.startGesture(const Offset(150, 160));
      await pull.moveBy(const Offset(0, 110));
      await tester.pump(const Duration(milliseconds: 16));
      await pull.moveBy(const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 16));
      final stretched = scale.value;
      expect(stretched, greaterThan(1));
      await pull.cancel();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(scale.value, greaterThan(1));
      expect(scale.value, lessThan(stretched));
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await tester.pump();
      expect(scale.value, 1);
      await tester.pumpAndSettle();
      expect(scale.value, 1);
      expect(requests.where((request) => request.method != 'GET'), isEmpty);
      expect(tester.takeException(), isNull);
    }, () => MockClient((request) async {
      requests.add(request);
      return http.Response('', 404);
    }));
  });

  testWidgets('a new touch interrupts media return and reverse drag releases the stretch', (tester) async {
    SharedPreferences.setMockInitialValues({'appearance.design': 'glass'});
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      await launch(tester);
      await tester.tap(find.text('Исаакиевский собор'));
      await tester.pumpAndSettle();
      final media = find.byType(CardMediaStretch);
      final scale = tester.widget<CardMediaStretch>(media).scale;
      final list = tester.widget<ListView>(
        find.ancestor(of: media, matching: find.byType(ListView)).first,
      );
      final pull = await tester.startGesture(const Offset(150, 160));
      await pull.moveBy(const Offset(0, 110));
      await tester.pump(const Duration(milliseconds: 16));
      await pull.moveBy(const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 16));
      await pull.cancel();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final returning = scale.value;
      expect(returning, greaterThan(1));
      final reverse = await tester.startGesture(const Offset(150, 160));
      await tester.pump(const Duration(milliseconds: 260));
      expect(scale.value, closeTo(returning, .0001),
          reason: 'The new contact owns the still-stretched picture');
      await reverse.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 16));
      await reverse.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 16));
      expect(list.controller!.offset, greaterThan(0));
      expect(scale.value, lessThan(returning));
      await reverse.cancel();
      await tester.pumpAndSettle();
      expect(scale.value, 1);
      expect(requests.where((request) => request.method != 'GET'), isEmpty);
      expect(tester.takeException(), isNull);
    }, () => MockClient((request) async {
      requests.add(request);
      return http.Response('', 404);
    }));
  });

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
