import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/steria_tab_motion.dart';
import 'package:steriaf/ui/widgets/steria_tab_pages.dart';

import 'launch.dart';
import 'metropolises_test.dart' as fixture;

void main() {
  testWidgets('one position moves pages and pill without rebuilding content', (
    tester,
  ) async {
    final motion = SteriaTabMotionController(vsync: tester, count: 3);
    final builds = [0, 0, 0];
    var actions = 0;
    await tester.pumpWidget(
      BlocProvider(
        create: (_) => AppearanceCubit(),
        child: MaterialApp(
          theme: glassThemeData(Brightness.light),
          home: GlassBackground(
            child: Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: SteriaTabPages(
                      controller: motion,
                      pages: [
                        for (var i = 0; i < 3; i++)
                          SteriaTabPage(
                            destination: [0, 2, 1][i],
                            maintainState: i != 1,
                            builder: (_, active) {
                              builds[i]++;
                              return Center(
                                child: TextButton(
                                  onPressed: () => actions++,
                                  child: Text('Page $i'),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                  GlassTabBar(
                    controller: motion,
                    index: 0,
                    onChanged: (_) {},
                    tabs: const [
                      GlassTab(Icons.search, Icons.search, 'Search'),
                      GlassTab(Icons.map, Icons.map, 'Map'),
                      GlassTab(Icons.settings, Icons.settings, 'Settings'),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(builds, [1, 0, 1]);
    motion.beginDrag();
    motion.dragBy(.4);
    await tester.pump();
    FractionalTranslation position(int id) =>
        tester.widget(find.byKey(ValueKey('steria-tab-page-transform-$id')));
    expect(position(0).translation.dx, closeTo(-.4, .0001));
    expect(position(2).translation.dx, closeTo(.6, .0001));
    final bar = tester.getRect(find.byType(GlassTabBar));
    final pill = tester.getRect(
      find.byKey(const ValueKey('glass-tab-selection')),
    );
    expect((pill.left - bar.left - 4) / (bar.width / 3), closeTo(.4, .0001));
    expect(find.text('Page 0').hitTestable(), findsNothing);
    expect(find.text('Page 1').hitTestable(), findsNothing);
    final afterMount = List<int>.of(builds);
    for (var i = 0; i < 10; i++) {
      motion.dragBy(.03);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(
      builds,
      afterMount,
      reason: 'A movement frame only transforms cached content',
    );
    motion.cancelDrag();
    await tester.pumpAndSettle();
    expect(find.text('Page 1'), findsNothing);
    expect(find.text('Page 0').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Page 0'));
    expect(actions, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    motion.dispose();
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('$design slides all destinations and retires outgoing map', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design,
        'appearance.animations': true,
        'location.city': 'msk',
        'location.cities': json.encode(fixture.catalog()),
      });
      final requests = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(tester, loadCities: true);
          final bar = design == 'glass'
              ? find.byType(GlassTabBar)
              : find.byType(BottomNavigationBar);
          Finder tab(String label) =>
              find.descendant(of: bar, matching: find.text(label));
          final motion = tester
              .widget<SteriaTabPages>(find.byType(SteriaTabPages))
              .controller;
          await tester.tap(tab('Настройки'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 90));
          expect(motion.value, inExclusiveRange(0, 2));
          expect(find.byType(CityMapPage, skipOffstage: false), findsOneWidget);
          expect(
            tester
                .widget<CityMapPage>(
                  find.byType(CityMapPage, skipOffstage: false),
                )
                .active,
            isFalse,
          );
          await tester.pumpAndSettle();
          expect(find.byType(CityMapPage, skipOffstage: false), findsNothing);
          expect(
            requests.where((r) => r.url.path == '/v1/map/features'),
            isEmpty,
          );
          await tester.tap(tab('Карта'));
          await tester.pumpAndSettle();
          expect(motion.value, 1);
          expect(
            requests.where((r) => r.url.path == '/v1/map/features'),
            isNotEmpty,
          );
          final map = tester.state(find.byType(CityMapPage));
          final reads = requests
              .where((r) => r.url.path == '/v1/map/features')
              .length;
          await tester.tap(tab('Поиск'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 40));
          expect(
            tester.state(find.byType(CityMapPage, skipOffstage: false)),
            same(map),
          );
          expect(
            tester
                .widget<CityMapPage>(
                  find.byType(CityMapPage, skipOffstage: false),
                )
                .active,
            isFalse,
          );
          await tester.pumpAndSettle();
          expect(find.byType(CityMapPage, skipOffstage: false), findsNothing);
          expect(
            requests.where((r) => r.url.path == '/v1/map/features').length,
            reads,
          );
          expect(requests.where((r) => r.method != 'GET'), isEmpty);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((request) async {
          requests.add(request);
          return fixture.response(request);
        }),
      );
    });
  }

  testWidgets(
    'held Glass preview cannot read map features or change destination',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'glass',
        'appearance.animations': true,
        'location.city': 'msk',
        'location.cities': json.encode(fixture.catalog()),
      });
      final requests = <http.Request>[];
      await http.runWithClient(
        () async {
          await launch(tester, loadCities: true);
          final bar = find.byType(GlassTabBar);
          final motion = tester.widget<GlassTabBar>(bar).controller!;
          final gesture = await tester.startGesture(
            tester.getTopLeft(bar) + const Offset(40, 32),
          );
          await gesture.moveBy(Offset(tester.getSize(bar).width / 3, 0));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 700));
          expect(motion.selectedIndex, 0);
          expect(motion.isDragging, isTrue);
          expect(find.byType(CityMapPage), findsOneWidget);
          expect(
            tester.widget<CityMapPage>(find.byType(CityMapPage)).active,
            isFalse,
          );
          expect(
            requests.where((r) => r.url.path == '/v1/map/features'),
            isEmpty,
          );
          await gesture.cancel();
          await tester.pumpAndSettle();
          expect(motion.value, 0);
          expect(find.byType(CityMapPage, skipOffstage: false), findsNothing);
          expect(requests.where((r) => r.method != 'GET'), isEmpty);
        },
        () => MockClient((request) async {
          requests.add(request);
          return fixture.response(request);
        }),
      );
    },
  );
}
