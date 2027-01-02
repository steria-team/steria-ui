import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart' show Pressable;
import 'package:steriaf/ui/widgets/building_card_loader.dart';
import 'package:steriaf/ui/widgets/building_detail_page.dart';
import 'package:steriaf/ui/widgets/building_sheet_card_presentation.dart';
import 'package:steriaf/ui/widgets/building_sheet_navigation.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/house_surroundings.dart';
import 'package:steriaf/ui/widgets/unified_building_research.dart';

import 'building_detail_navigation.dart';

const _id = '46c21a0ced64be76';
const _house = HouseData(
  name: 'Карточка здания',
  address: 'Новая улица, 1',
  legacyId: _id,
  lat: 59.93,
  lon: 30.3,
  year: '1912',
  style: 'Модерн',
  illustration: '/v1/illustration/$_id?v=2',
);
http.Response _json(Object value, [int status = 200]) => http.Response.bytes(
  utf8.encode(json.encode(value)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  for (final glass in [true, false]) {
    testWidgets(
      '${glass ? 'glass' : 'classic'} nested steps suspend root media, research and nearby reads until visible and settled',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'account.session': 'fixture-owner',
          'location.cities': json.encode({
            'cities': [
              {...City.spb.toJson(), 'building_research_enabled': true},
            ],
          }),
        });
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final account = await AccountCubit.load();
        final cities = await CityCubit.load();
        final appearance = AppearanceCubit();
        final settled = ValueNotifier(true);
        final scroll = ScrollController();
        final navigator = GlobalKey<BuildingSheetNavigatorState>();
        addTearDown(account.close);
        addTearDown(cities.close);
        addTearDown(appearance.close);
        addTearDown(settled.dispose);
        addTearDown(scroll.dispose);
        final requests = <http.Request>[];
        var nearbyFailed = true;
        int reads(String path) =>
            requests.where((request) => request.url.path == path).length;
        const drawingPath = '/v1/illustration/$_id';
        const researchPath = '/v1/building-research/$_id';
        const nearbyPath = '/v1/house/nearby';
        final presentation = BuildingSheetCardPresentation(
          scroll: scroll,
          fullSettled: settled,
          openBuilding: (_) {},
          openArchitect: (_, _, _) {},
        );

        await http.runWithClient(
          () async {
            await tester.pumpWidget(
              MultiBlocProvider(
                providers: [
                  BlocProvider.value(value: account),
                  BlocProvider.value(value: cities),
                  BlocProvider.value(value: appearance),
                ],
                child: MaterialApp(
                  theme: glass
                      ? glassThemeData(Brightness.light)
                      : ThemeData.light(),
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(disableAnimations: true),
                    child: child!,
                  ),
                  home: Scaffold(
                    body: BuildingSheetNavigator(
                      key: navigator,
                      rootTitle: _house.name,
                      fullSettled: settled,
                      root: (_) => BuildingDetailPage(
                        house: _house,
                        sheet: presentation,
                      ),
                    ),
                  ),
                ),
              ),
            );
            for (var frame = 0; frame < 8; frame++) {
              await tester.pump(const Duration(milliseconds: 30));
            }
            final picture = tester.widget<HousePicture>(
              find.byType(HousePicture),
            );
            final card = tester.widget<BuildingCardLoader>(
              find.byType(BuildingCardLoader),
            );
            final research = tester.widget<UnifiedBuildingResearch>(
              find.byType(UnifiedBuildingResearch),
            );
            final nearby = tester.widget<HouseSurroundingsLoader>(
              find.byType(HouseSurroundingsLoader),
            );
            final effectiveGate = picture.sheetFullSettled!;
            expect(
              effectiveGate,
              isNot(same(settled)),
              reason: 'The host gate alone cannot detect a nested step',
            );
            final researchGate = card.settledEntry!;
            expect(research.settledEntry, same(researchGate));
            expect(researchGate.value, isTrue);
            expect(nearby.readGate, same(effectiveGate));
            expect(effectiveGate.value, isTrue);
            expect(reads(drawingPath), greaterThan(0));
            expect(reads(researchPath), greaterThan(0));
            expect(reads(nearbyPath), 1);
            final retryLabel = find.text(
              'Не удалось загрузить соседние здания. Повторить',
            );
            final retry = glass
                ? tester
                      .widget<Pressable>(
                        find.ancestor(
                          of: retryLabel,
                          matching: find.byType(Pressable),
                        ),
                      )
                      .onTap!
                : tester
                      .widget<TextButton>(
                        find.ancestor(
                          of: retryLabel,
                          matching: find.byType(TextButton),
                        ),
                      )
                      .onPressed!;

            navigator.currentState!.step<void>(
              (_) => const Center(child: Text('Работы архитектора')),
              title: 'Архитектор',
              previousTitle: _house.name,
              compactHeader: true,
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            expect(settled.value, isTrue);
            expect(effectiveGate.value, isFalse);
            expect(researchGate.value, isFalse);
            final hiddenDrawingReads = reads(drawingPath),
                hiddenResearchReads = reads(researchPath);
            retry();
            await tester.pump(const Duration(seconds: 10));
            expect(reads(drawingPath), hiddenDrawingReads);
            expect(reads(researchPath), hiddenResearchReads);
            expect(
              reads(nearbyPath),
              1,
              reason: 'Even a retained retry callback is gated while hidden',
            );

            navigator.currentState!.step<void>(
              (_) => const Center(child: Text('Список источников')),
              title: 'Источники',
              previousTitle: 'Архитектор',
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            expect(effectiveGate.value, isFalse);
            expect(researchGate.value, isFalse);
            navigator.currentState!.back();
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            expect(find.text('Работы архитектора'), findsOneWidget);
            expect(
              effectiveGate.value,
              isFalse,
              reason: 'Popping only the sources does not reveal the building',
            );
            await tester.pump(const Duration(seconds: 4));
            expect(reads(drawingPath), hiddenDrawingReads);
            expect(reads(researchPath), hiddenResearchReads);

            navigator.currentState!.back();
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            expect(effectiveGate.value, isTrue);
            expect(reads(drawingPath), greaterThan(hiddenDrawingReads));
            expect(reads(researchPath), greaterThan(hiddenResearchReads));
            nearbyFailed = false;
            retry();
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 50));
            expect(reads(nearbyPath), 2);

            settled.value = false;
            await tester.pump();
            expect(effectiveGate.value, isFalse);
            expect(researchGate.value, isFalse);
            final collapsedDrawingReads = reads(drawingPath),
                collapsedResearchReads = reads(researchPath);
            await tester.pump(const Duration(seconds: 10));
            expect(reads(drawingPath), collapsedDrawingReads);
            expect(reads(researchPath), collapsedResearchReads);
            settled.value = true;
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 50));
            expect(effectiveGate.value, isTrue);
            expect(reads(drawingPath), greaterThan(collapsedDrawingReads));
            expect(reads(researchPath), greaterThan(collapsedResearchReads));
            expect(
              requests.every((request) => request.method == 'GET'),
              isTrue,
            );
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump();
          },
          () => MockClient((request) async {
            requests.add(request);
            if (request.url.path == drawingPath)
              return _json({'status': 'drawing', 'stage': 'sketch'}, 202);
            if (request.url.path == researchPath)
              return _json({
                'city': 'spb',
                'id': _id,
                'requested_id': _id,
                'accuracy': request.url.queryParameters['accuracy'],
                'status': 'running',
                'stage': 'searching',
                'search_available': false,
                'job_id': 'fixture-running',
                'building_facts': {},
                'found_fields': [],
                'missing_fields': ['purpose'],
              });
            if (request.url.path == nearbyPath)
              return nearbyFailed
                  ? http.Response('', 500)
                  : _json({
                      'house': {
                        'r_name': _house.name,
                        'r_adress': _house.address,
                        'lat': 59.93,
                        'lon': 30.3,
                      },
                      'nearby': [],
                    });
            return http.Response('', 404);
          }),
        );
      },
    );
    testWidgets(
      '${glass ? 'glass' : 'classic'} map supplement permits explicit research and pauses polling only when that step is hidden',
      (tester) => _checkSupplement(tester, glass),
    );
  }

  testWidgets(
    'scroll arbitration follows the active nested step and restores its previous position',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final full = ValueNotifier(true);
      final root = ScrollController(),
          architect = ScrollController(),
          sources = ScrollController();
      final navigator = GlobalKey<BuildingSheetNavigatorState>();
      addTearDown(full.dispose);
      addTearDown(root.dispose);
      addTearDown(architect.dispose);
      addTearDown(sources.dispose);
      Widget list(ScrollController controller, String label) => ListView(
        controller: controller,
        children: [Text(label), const SizedBox(height: 2000)],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              disableAnimations: true,
            ),
            child: Scaffold(
              body: BuildingSheetNavigator(
                key: navigator,
                rootTitle: 'Здание',
                fullSettled: full,
                root: (_) => list(root, 'Корневая карточка'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      root.jumpTo(180);
      await tester.pump();
      expect(
        navigator.currentState!.activeAtTop,
        isNull,
        reason: 'Root scroll is supplied by the map session',
      );
      navigator.currentState!.step<void>(
        (_) => list(architect, 'Работы'),
        title: 'Архитектор',
        previousTitle: 'Здание',
      );
      await tester.pumpAndSettle();
      expect(
        navigator.currentState!.activeAtTop,
        isTrue,
        reason: 'The hidden root offset must not control a fresh step',
      );
      architect.jumpTo(220);
      await tester.pump();
      expect(navigator.currentState!.activeAtTop, isFalse);
      root.jumpTo(0);
      await tester.pump();
      expect(
        navigator.currentState!.activeAtTop,
        isFalse,
        reason: 'Hidden root notifications cannot overwrite the active step',
      );
      navigator.currentState!.step<void>(
        (_) => list(sources, 'Материалы'),
        title: 'Источники',
        previousTitle: 'Архитектор',
      );
      await tester.pumpAndSettle();
      expect(navigator.currentState!.activeAtTop, isTrue);
      sources.jumpTo(100);
      await tester.pump();
      expect(navigator.currentState!.activeAtTop, isFalse);
      navigator.currentState!.back();
      await tester.pumpAndSettle();
      expect(architect.offset, 220);
      expect(navigator.currentState!.activeAtTop, isFalse);
      architect.jumpTo(0);
      await tester.pump();
      expect(navigator.currentState!.activeAtTop, isTrue);
      navigator.currentState!.back();
      await tester.pumpAndSettle();
      expect(navigator.currentState!.activeAtTop, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}

Future<void> _checkSupplement(WidgetTester tester, bool glass) async {
  SharedPreferences.setMockInitialValues({
    'account.session': 'fixture-owner',
    'appearance.animations': false,
    'location.cities': json.encode({
      'cities': [
        {...City.spb.toJson(), 'building_research_enabled': true},
      ],
    }),
  });
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final account = await AccountCubit.load();
  final cities = await CityCubit.load();
  final appearance = AppearanceCubit();
  final settled = ValueNotifier(true);
  final scroll = ScrollController();
  final navigator = GlobalKey<BuildingSheetNavigatorState>();
  addTearDown(account.close);
  addTearDown(cities.close);
  addTearDown(appearance.close);
  addTearDown(settled.dispose);
  addTearDown(scroll.dispose);
  final requests = <http.Request>[];
  var started = false, stage = 'reading_sources';
  const researchPath = '/v1/building-research/$_id';
  const drawingPath = '/v1/illustration/$_id';
  int reads(String path) =>
      requests.where((r) => r.method == 'GET' && r.url.path == path).length;
  Iterable<http.Request> getPosts() =>
      requests.where((r) => r.method == 'POST');
  final presentation = BuildingSheetCardPresentation(
    scroll: scroll,
    fullSettled: settled,
    openBuilding: (_) {},
    openArchitect: (_, _, _) {},
  );
  await http.runWithClient(
    () async {
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider.value(value: account),
            BlocProvider.value(value: cities),
            BlocProvider.value(value: appearance),
          ],
          child: MaterialApp(
            theme: glass ? glassThemeData(Brightness.light) : ThemeData.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: Scaffold(
              body: BuildingSheetNavigator(
                key: navigator,
                rootTitle: _house.name,
                fullSettled: settled,
                root: (_) =>
                    BuildingDetailPage(house: _house, sheet: presentation),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mediaGate = tester
          .widget<HousePicture>(find.byType(HousePicture))
          .sheetFullSettled!;
      final researchGate = tester
          .widget<BuildingCardLoader>(find.byType(BuildingCardLoader))
          .settledEntry!;
      expect(getPosts(), isEmpty);
      await openBuildingSupplement(tester);
      expect(
        find.byKey(const ValueKey('building-sheet-step-back')),
        findsOneWidget,
      );
      expect(mediaGate.value, isFalse);
      expect(researchGate.value, isTrue);
      final frozenDrawingReads = reads(drawingPath);
      final action = find.byKey(const ValueKey('unified-research-start'));
      await revealBuildingFact(tester, action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(getPosts(), hasLength(1));
      expect(getPosts().single.url.path, researchPath);
      expect(getPosts().single.headers['x-steria-intent'], 'explicit-search');
      expect(find.text('Читаю источники'), findsOneWidget);
      final firstReads = reads(researchPath);
      stage = 'checking_sources';
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(reads(researchPath), greaterThan(firstReads));
      expect(find.text('Сверяю источники'), findsOneWidget);
      expect(reads(drawingPath), frozenDrawingReads);
      expect(getPosts(), hasLength(1));

      navigator.currentState!.step<void>(
        (_) => const Center(child: Text('Другие источники')),
        title: 'Источники',
        previousTitle: 'Дополнить карточку',
      );
      await tester.pumpAndSettle();
      expect(researchGate.value, isFalse);
      final hiddenReads = reads(researchPath);
      await tester.pump(const Duration(seconds: 10));
      expect(reads(researchPath), hiddenReads);
      expect(reads(drawingPath), frozenDrawingReads);
      navigator.currentState!.back();
      await tester.pumpAndSettle();
      expect(researchGate.value, isTrue);
      expect(mediaGate.value, isFalse);
      expect(reads(researchPath), greaterThan(hiddenReads));

      settled.value = false;
      await tester.pump();
      expect(researchGate.value, isFalse);
      final collapsedReads = reads(researchPath);
      await tester.pump(const Duration(seconds: 10));
      expect(reads(researchPath), collapsedReads);
      settled.value = true;
      await tester.pumpAndSettle();
      expect(researchGate.value, isTrue);
      expect(reads(researchPath), greaterThan(collapsedReads));
      expect(getPosts(), hasLength(1));
      await closeBuildingSupplement(tester);
      expect(mediaGate.value, isTrue);
      expect(reads(drawingPath), greaterThan(frozenDrawingReads));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
    () => MockClient((request) async {
      requests.add(request);
      if (request.url.path == researchPath) {
        if (request.method == 'POST') started = true;
        return _json({
          'city': 'spb',
          'id': _id,
          'requested_id': _id,
          'accuracy': request.url.queryParameters['accuracy'],
          'status': started ? 'running' : 'not_tried',
          'stage': started ? stage : '',
          'search_available': !started,
          if (started) 'job_id': 'supplement-job',
          'quota': {'remaining': 3, 'global_remaining': 10},
          'building_facts': {},
          'found_fields': [],
          'missing_fields': ['purpose'],
        }, request.method == 'POST' ? 202 : 200);
      }
      if (request.url.path == drawingPath)
        return _json({'status': 'drawing', 'stage': 'sketch'}, 202);
      return http.Response('', 404);
    }),
  );
}
