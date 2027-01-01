import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/city_sheet_shell.dart';
import 'package:steriaf/ui/widgets/map_building_sheet.dart';
import 'package:steriaf/ui/widgets/map_contour_layer.dart';
import 'package:steriaf/ui/widgets/steria_tab_pages.dart';

import 'launch.dart';
import 'metropolises_test.dart' as fixture;

const _staleId = 'msk-osm-way-99';

http.Response _tileResponse(http.Request request, {bool stale = false}) {
  final page = fixture.polygon('msk');
  final box = request.url.queryParameters['bbox']!
      .split(',')
      .map(double.parse)
      .toList();
  final x = fixture.lon('msk'), y = fixture.lat('msk');
  // A server square only contains buildings intersecting that square. This
  // also makes the committed-fact regression prove a selective tile refresh.
  if (box[0] > x + .0005 ||
      box[2] < x - .0005 ||
      box[1] > y + .0005 ||
      box[3] < y - .0005) {
    page['features'] = <Object>[];
  } else if (stale) {
    (page['features'] as List).single['id'] = _staleId;
  }
  return fixture.jsonResponse(page);
}

void _seed(String design) => SharedPreferences.setMockInitialValues({
  'appearance.design': design,
  'appearance.animations': true,
  'location.city': 'msk',
  'location.cities': json.encode(fixture.catalog()),
});

Finder _bar(String design) => design == 'glass'
    ? find.byType(GlassTabBar)
    : find.byType(BottomNavigationBar);

Finder _tab(String design, String label) =>
    find.descendant(of: _bar(design), matching: find.text(label));

Iterable<String?> _contours(WidgetTester tester) => tester
    .widget<MapContourLayer>(find.byType(MapContourLayer))
    .polygons
    .map((polygon) => polygon.hitValue);

void _noMapError() => expect(
  find.textContaining('Не удалось загрузить объекты', skipOffstage: false),
  findsNothing,
);

void main() {
  for (final design in ['glass', 'classic']) {
    for (final failed in [false, true]) {
      for (final finishWhileInactive in [false, true]) {
        final outcome = failed ? '503' : 'success';
        final timing = finishWhileInactive
            ? 'while inactive'
            : 'after new data';
        testWidgets(
          '$design: late map $outcome $timing cannot cross a tab scope',
          (tester) async {
            _seed(design);
            final oldReads =
                <({http.Request request, Completer<http.Response> answer})>[];
            final requests = <http.Request>[];
            var mapReads = 0;
            var holdOldScope = true;
            void finishOldReads() {
              for (final old in List.of(oldReads)) {
                old.answer.complete(
                  failed
                      ? http.Response('Unavailable', 503)
                      : _tileResponse(old.request, stale: true),
                );
              }
            }

            await http.runWithClient(
              () async {
                await launch(tester, loadCities: true);
                await tester.tap(_tab(design, 'Карта'));
                await tester.pump();
                await tester.pump(const Duration(milliseconds: 350));
                expect(oldReads, isNotEmpty);
                final initialBatch = mapReads;
                final mapState = tester.state(find.byType(CityMapPage));
                expect(_contours(tester), isEmpty);

                await tester.tap(_tab(design, 'Настройки'));
                await tester.pump();
                await tester.pump(const Duration(milliseconds: 40));
                expect(tester.state(find.byType(CityMapPage)), same(mapState));
                expect(
                  tester.widget<CityMapPage>(find.byType(CityMapPage)).active,
                  isFalse,
                );

                if (finishWhileInactive) {
                  finishOldReads();
                  await tester.pump();
                  // The outgoing map is still visible, so this also catches
                  // stale paints that disappear before the next settled frame.
                  expect(_contours(tester), isEmpty);
                  _noMapError();
                  expect(
                    mapReads,
                    initialBatch,
                    reason: 'Retired tile completion must not pump its queue',
                  );
                }

                // Reverse before the outgoing map is retired at 260 ms.
                holdOldScope = false;
                await tester.tap(_tab(design, 'Карта'));
                await tester.pump();
                expect(tester.state(find.byType(CityMapPage)), same(mapState));
                expect(
                  tester.widget<CityMapPage>(find.byType(CityMapPage)).active,
                  isTrue,
                );
                await tester.pump(const Duration(milliseconds: 350));
                await tester.pumpAndSettle();
                final freshBatch = mapReads - initialBatch;
                expect(
                  freshBatch,
                  greaterThan(initialBatch),
                  reason:
                      'The viewport has more squares than the held first batch',
                );
                expect(_contours(tester), [fixture.id('msk')]);

                if (!finishWhileInactive) {
                  final beforeOldCompletion = mapReads;
                  finishOldReads();
                  await tester.pumpAndSettle();
                  expect(
                    mapReads,
                    beforeOldCompletion,
                    reason:
                        'Late old tile completion must not start queued reads',
                  );
                }
                expect(_contours(tester), [fixture.id('msk')]);
                _noMapError();

                // Also ensure an obsolete reply cannot poison the viewport
                // cache: a later full tab round trip still shows current data.
                await tester.tap(_tab(design, 'Настройки'));
                await tester.pumpAndSettle();
                expect(
                  find.byType(CityMapPage, skipOffstage: false),
                  findsNothing,
                );
                await tester.tap(_tab(design, 'Карта'));
                await tester.pumpAndSettle();
                expect(_contours(tester), [fixture.id('msk')]);
                _noMapError();
                expect(
                  requests.where((request) => request.method != 'GET'),
                  isEmpty,
                );
                expect(tester.takeException(), isNull);
              },
              () => MockClient((request) async {
                requests.add(request);
                if (request.url.path == '/v1/map/features') {
                  mapReads++;
                  if (holdOldScope) {
                    final answer = Completer<http.Response>();
                    oldReads.add((request: request, answer: answer));
                    return answer.future;
                  }
                  return _tileResponse(request);
                }
                return fixture.response(request);
              }),
            );
          },
        );
      }
    }

    testWidgets(
      '$design: pending tile arrival and queue retire with a held map pointer',
      (tester) async {
        _seed(design);
        final requests = <http.Request>[];
        final pending =
            <({http.Request request, Completer<http.Response> answer})>[];
        var hold = true;
        int mapReads() => requests
            .where((request) => request.url.path == '/v1/map/features')
            .length;
        await http.runWithClient(
          () async {
            await launch(tester, loadCities: true);
            await tester.tap(_tab(design, 'Карта'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 350));
            expect(pending, isNotEmpty);
            final mapState = tester.state(find.byType(CityMapPage));
            final pointer = await tester.startGesture(
              tester.getTopLeft(find.byKey(const ValueKey('map-contour-tap'))) +
                  const Offset(35, 400),
            );
            final containing = pending.firstWhere(
              (read) =>
                  (json.decode(_tileResponse(read.request).body)['features']
                          as List)
                      .isNotEmpty,
            );
            containing.answer.complete(
              _tileResponse(containing.request, stale: true),
            );
            await tester.pump();
            expect(
              _contours(tester),
              isEmpty,
              reason: 'The held pointer batches arrivals for 150 ms',
            );

            await tester.tap(_tab(design, 'Настройки'));
            await tester.pump();
            final readsAtExit = mapReads();
            for (final read in List.of(pending)) {
              if (!read.answer.isCompleted) {
                read.answer.complete(_tileResponse(read.request, stale: true));
              }
            }
            await tester.pump(const Duration(milliseconds: 180));
            expect(tester.state(find.byType(CityMapPage)), same(mapState));
            expect(
              tester.widget<CityMapPage>(find.byType(CityMapPage)).active,
              isFalse,
            );
            expect(
              _contours(tester),
              isEmpty,
              reason: 'An arrival queued before leaving cannot paint afterward',
            );
            expect(
              mapReads(),
              readsAtExit,
              reason: 'No old queued square starts after tab departure',
            );
            _noMapError();
            await pointer.cancel();
            await tester.pump();
            expect(mapReads(), readsAtExit);

            hold = false;
            await tester.tap(_tab(design, 'Карта'));
            await tester.pump();
            expect(tester.state(find.byType(CityMapPage)), same(mapState));
            await tester.pumpAndSettle();
            expect(_contours(tester), [fixture.id('msk')]);
            expect(
              requests.where((request) => request.method != 'GET'),
              isEmpty,
            );
            expect(tester.takeException(), isNull);
          },
          () => MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/v1/map/features') {
              if (hold) {
                final answer = Completer<http.Response>();
                pending.add((request: request, answer: answer));
                return answer.future;
              }
              return _tileResponse(request);
            }
            return fixture.response(request);
          }),
        );
      },
    );

    testWidgets(
      '$design: a tab reversal resumes facts but retires detail reads',
      (tester) async {
        _seed(design);
        final detailRead = Completer<http.Response>();
        final requests = <http.Request>[];
        int mapReads() => requests
            .where((request) => request.url.path == '/v1/map/features')
            .length;
        await http.runWithClient(
          () async {
            await launch(tester, loadCities: true);
            await tester.tap(_tab(design, 'Карта'));
            await tester.pumpAndSettle();
            final initialReads = mapReads();
            expect(initialReads, greaterThan(1));
            final context = tester.element(find.byType(CityMapPage));
            final cities = context.read<CityCubit>();
            final navigator = context.read<NavigatorBloc>();
            final building = CitySheetScope.maybeOf(context)!
                .coordinator
                .building!;
            final mapState = tester.state(find.byType(CityMapPage));

            cities.notifyCommittedBuildingFacts('msk', fixture.id('msk'), 'r1');
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            await tester.tap(_tab(design, 'Настройки'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 40));
            cities.notifyCommittedBuildingFacts('msk', fixture.id('msk'), 'r2');
            await tester.pump();
            expect(mapReads(), initialReads);

            await tester.tap(_tab(design, 'Карта'));
            await tester.pump();
            expect(tester.state(find.byType(CityMapPage)), same(mapState));
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
            final resumedReads = mapReads();
            expect(
              resumedReads,
              initialReads * 2,
              reason: 'A new tab read scope loads each wanted square once',
            );
            await tester.pump(const Duration(milliseconds: 400));
            expect(
              mapReads(),
              resumedReads,
              reason: 'Revisions across the retired scope cannot duplicate fresh reads',
            );

            cities.notifyCommittedBuildingFacts('msk', fixture.id('msk'), 'r3');
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pumpAndSettle();
            expect(
              mapReads(),
              resumedReads + 1,
              reason: 'Only the square containing the changed exact building refreshes',
            );
            expect(_contours(tester), [fixture.id('msk')]);

            await tester.tapAt(
              tester.getCenter(find.byKey(const ValueKey('map-contour-tap'))),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 200));
            expect(building.current?.seed.featureId, fixture.id('msk'));
            expect(
              requests.where(
                (request) =>
                    request.url.path == '/v1/feature/${fixture.id('msk')}',
              ),
              hasLength(1),
            );

            // Confirmed external navigation must close the exact read scope even
            // while its outgoing map remains mounted for the horizontal slide.
            navigator.add(
              NavigatorChangePageByIndex(SteriaDestination.settings),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 40));
            expect(tester.state(find.byType(CityMapPage)), same(mapState));
            expect(building.active, isFalse);
            detailRead.complete(fixture.jsonResponse(fixture.detail('msk')));
            await tester.pumpAndSettle();
            expect(building.current, isNull);
            expect(
              find.byType(MapBuildingSheetHost, skipOffstage: false),
              findsNothing,
            );
            expect(
              find.byKey(
                const ValueKey('map-selected-pin'),
                skipOffstage: false,
              ),
              findsNothing,
            );
            expect(navigator.state, SteriaDestination.settings);
            expect(
              requests.where((request) => request.method != 'GET'),
              isEmpty,
            );
            expect(tester.takeException(), isNull);
          },
          () => MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/v1/feature/${fixture.id('msk')}') {
              return detailRead.future;
            }
            if (request.url.path == '/v1/map/features') {
              return _tileResponse(request);
            }
            return fixture.response(request);
          }),
        );
      },
    );

    testWidgets(
      '$design: disabling map during motion keeps Settings identity',
      (tester) async {
        _seed(design);
        final requests = <http.Request>[];
        await http.runWithClient(
          () async {
            await launch(tester, loadCities: true);
            final pages = find.byType(SteriaTabPages);
            final context = tester.element(pages);
            final cities = context.read<CityCubit>();
            final navigator = context.read<NavigatorBloc>();
            final motion = tester.widget<SteriaTabPages>(pages).controller;
            await tester.tap(_tab(design, 'Настройки'));
            TestGesture? gesture;
            if (design == 'glass') {
              await tester.pumpAndSettle();
              gesture = await tester.startGesture(
                tester.getCenter(_tab(design, 'Настройки')),
              );
              await gesture.moveBy(
                Offset(-tester.getSize(_bar(design)).width / 3, 0),
              );
              await tester.pump();
              expect(motion.isDragging, isTrue);
              expect(motion.selectedIndex, 2);
            } else {
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 40));
              expect(motion.isAnimating, isTrue);
            }
            expect(navigator.state, SteriaDestination.settings);
            expect(motion.value, inExclusiveRange(0, 2));

            await cities.setEnabled(false);
            await tester.pump();
            expect(motion.count, 2);
            expect(motion.selectedIndex, 1);
            expect(motion.value, 1);
            expect(motion.settled, isTrue);
            expect(navigator.state, SteriaDestination.settings);
            expect(_tab(design, 'Карта'), findsNothing);

            // The released old pointer must not reinterpret visual slot 1 as
            // the previous Map destination or send the user back to Search.
            await gesture?.up();
            await tester.pumpAndSettle();
            expect(navigator.state, SteriaDestination.settings);
            expect(motion.selectedIndex, 1);
            expect(find.byType(CityMapPage, skipOffstage: false), findsNothing);

            await cities.setEnabled(true);
            await tester.pumpAndSettle();
            expect(navigator.state, SteriaDestination.settings);
            expect(motion.count, 3);
            expect(motion.selectedIndex, 2);
            expect(motion.value, 2);
            await tester.tap(_tab(design, 'Поиск'));
            await tester.pumpAndSettle();
            expect(navigator.state, SteriaDestination.search);
            await tester.tap(_tab(design, 'Настройки'));
            await tester.pumpAndSettle();
            expect(navigator.state, SteriaDestination.settings);
            expect(motion.value, 2);
            expect(
              requests.where(
                (request) => request.url.path == '/v1/map/features',
              ),
              isEmpty,
            );
            expect(
              requests.where((request) => request.method != 'GET'),
              isEmpty,
            );
            expect(tester.takeException(), isNull);
          },
          () => MockClient((request) async {
            requests.add(request);
            return fixture.response(request);
          }),
        );
      },
    );
  }
}
