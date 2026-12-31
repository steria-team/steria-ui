import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/app_version.dart';
import 'package:steriaf/bloc/release/release_cubit.dart';
import 'package:steriaf/bloc/suggest/suggest.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/data/releases.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/glass/glass_search_bar.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/pages/house_page.dart';

import 'launch.dart';
import 'city_photo_parity_test.dart' as photo;

http.Response jsonResponse(Object data) => http.Response.bytes(
  utf8.encode(json.encode(data)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response suggestions(String title, String query) => jsonResponse({
  'suggestions': [
    {
      'type': 'house',
      'title': title,
      'subtitle': 'Fixture address',
      'query': query,
    },
  ],
});

const emptyMessage = 'Подсказок нет. Попробуйте другое название или адрес.';
const unavailableMessage = 'Не удалось получить подсказки.';

void main() {
  for (final reduced in [false, true]) {
    testWidgets('Glass suggestions grow/retract at field, stable query geometry; reduced=$reduced', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'glass',
        'appearance.animations': true,
        'appearance.themeMode': reduced ? 'dark' : 'light',
      });
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: reduced);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      if (reduced) {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      final responseB = Completer<http.Response>();
      final calls = <http.Request>[];
      final field = find.byType(EditableText);
      final reveal = find.byKey(const ValueKey('search-panel-reveal'));
      final surface = find.byKey(const ValueKey('search-panel-surface'));
      await http.runWithClient(() async {
        await launch(tester, width: 320);
        expect(reveal, findsNothing);
        await tester.enterText(field, 'A');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 70));
        final opening = tester.getSize(reveal).height;
        final fieldBottom = tester.getBottomLeft(field).dy;
        await tester.pump(SuggestCubit.pause);
        await tester.pumpAndSettle();
        final stable = tester.getRect(reveal);
        final surfaceRect = tester.getRect(surface);
        expect(stable.height, greaterThan(0));
        if (reduced) {
          expect(opening, closeTo(stable.height, .1));
        } else {
          expect(opening, lessThan(stable.height));
        }
        expect(tester.getBottomLeft(field).dy, closeTo(fieldBottom, .1));
        expect(find.text('Old search row'), findsOneWidget);
        await tester.enterText(field, 'B');
        await tester.pump();
        expect(tester.getRect(reveal), stable);
        expect(tester.getRect(surface), surfaceRect);
        expect(find.text('Old search row'), findsOneWidget);
        expect(find.text('Old search row').hitTestable(), findsNothing);
        await tester.pump(SuggestCubit.pause);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Загружаю подсказки…'), findsOneWidget);
        expect(tester.getRect(reveal), stable);
        expect(calls.where((r) => r.url.path == '/v1/suggest').length, 2);
        expect(calls.where((r) => r.url.path == '/v1/house'), isEmpty);
        responseB.complete(jsonResponse({'suggestions': [
          for (var i = 0; i < 8; i++)
            {'type':'house','title':'New row $i',
             'subtitle':'Fixture address $i','query':'B address $i'},
        ]}));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        expect(tester.getRect(reveal), stable);
        await tester.pumpAndSettle();
        expect(find.text('Old search row'), findsNothing);
        expect(find.text('New row 0').hitTestable(), findsOneWidget);
        expect(tester.getRect(reveal), stable);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        if (reduced) {
          expect(tester.getRect(reveal), stable);
        } else {
          expect(tester.getSize(reveal).height, lessThan(stable.height));
        }
        expect(find.text('New row 0').hitTestable(), findsNothing);
        await tester.pumpAndSettle();
        expect(reveal, findsNothing);
        expect(calls.where((r) => r.method == 'POST'), isEmpty);
        expect(calls.where((r) => r.url.path == '/v1/house'), isEmpty);
        expect(tester.binding.transientCallbackCount, 0);
        expect(tester.takeException(), isNull);
      }, () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == '/v1/suggest') {
          if (r.url.queryParameters['q'] == 'A') {
            return suggestions('Old search row', 'A address');
          }
          return responseB.future;
        }
        return http.Response('', 404);
      }));
    });
  }
  for (final design in ['glass', 'classic']) {
    Finder page() => design == 'glass'
        ? find.byType(GlassHousePage)
        : find.byType(HousePage);
    final field = find.byType(EditableText);
    final backdrop = find.byKey(const ValueKey('search-backdrop'));
    final cancel = find.byKey(const ValueKey('search-cancel'));

    testWidgets('$design keyboard focus reaches and activates current suggestion', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design,
        'appearance.animations': false,
      });
      final calls = <http.Request>[];
      final row = find.byKey(const ValueKey('suggestion-Keyboard selected'));
      await http.runWithClient(() async {
        await launch(tester, width: 320);
        await tester.enterText(field, 'Key');
        await tester.pump(SuggestCubit.pause);
        await tester.pumpAndSettle();
        expect(row, findsOneWidget);
        bool rowFocused() {
          final focusContext = FocusManager.instance.primaryFocus?.context;
          if (focusContext == null || row.evaluate().isEmpty) return false;
          final rowElement = tester.element(row);
          var found = identical(focusContext, rowElement);
          focusContext.visitAncestorElements((ancestor) {
            if (identical(ancestor, rowElement)) {
              found = true;
              return false;
            }
            return true;
          });
          return found;
        }
        for (var i = 0; i < 8 && !rowFocused(); i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          expect(row, findsOneWidget);
        }
        expect(rowFocused(), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(tester.widget<EditableText>(field).controller.text, 'Keyboard selected');
        expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(backdrop, findsNothing);
        expect(calls.where((r) => r.url.path == '/v1/house'), isEmpty);
        expect(calls.where((r) => r.method == 'POST'), isEmpty);
        expect(tester.takeException(), isNull);
      }, () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == '/v1/suggest') {
          return jsonResponse({'suggestions': [
            {'type':'street','title':'Keyboard avenue','subtitle':'',
             'query':'Keyboard selected'},
          ]});
        }
        return http.Response('', 404);
      }));
    });

    testWidgets('$design city change removes outgoing results immediately', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design,
        'appearance.animations': true,
        'location.cities': json.encode(photo.catalog()),
        'location.city': 'spb',
      });
      final lateResponse = Completer<http.Response>();
      final calls = <http.Request>[];
      await http.runWithClient(() async {
        await launch(tester, width: 320, loadCities: true);
        await tester.enterText(field, 'A');
        await tester.pump(SuggestCubit.pause);
        await tester.pumpAndSettle();
        expect(find.text('Old city row'), findsOneWidget);
        await tester.enterText(field, 'B');
        await tester.pump(SuggestCubit.pause);
        final cubit = tester.element(field).read<CityCubit>();
        await cubit.choose(cubit.cities.firstWhere((city) => city.id == 'msk'));
        await tester.pump();
        expect(cubit.state.id, 'msk');
        expect(find.text('Old city row'), findsNothing);
        lateResponse.complete(suggestions('Late old city row', 'B address'));
        await tester.pumpAndSettle();
        expect(find.text('Late old city row'), findsNothing);
        expect(find.text('Old city row'), findsNothing);
        expect(tester.widget<EditableText>(field).controller.text, isEmpty);
        expect(calls.where((r) => r.url.path == '/v1/suggest').length, 2);
        expect(calls.where((r) => r.url.path == '/v1/house'), isEmpty);
        expect(calls.where((r) => r.method == 'POST'), isEmpty);
        expect(tester.takeException(), isNull);
      }, () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == '/v1/cities') return jsonResponse(photo.catalog());
        if (r.url.path == '/v1/city/houses') {
          return jsonResponse({'houses': [], 'total': 0});
        }
        if (r.url.path == '/v1/suggest') {
          if (r.url.queryParameters['q'] == 'A') {
            return suggestions('Old city row', 'A address');
          }
          return lateResponse.future;
        }
        return http.Response('', 404);
      }));
    });

    testWidgets(
      '$design focus mode rejects stale A→B and outside tap cannot open a card',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'appearance.themeMode': 'dark',
        });
        final delayed = Completer<http.Response>();
        final calls = <http.Request>[];
        var bCount = 0;
        await http.runWithClient(
          () async {
            await launch(tester, width: design == 'glass' ? 320 : 390);
            await tester.enterText(field, 'A');
            await tester.pump(SuggestCubit.pause);
            await tester.pumpAndSettle();
            expect(find.text('Old fixture'), findsOneWidget);
            expect(backdrop, findsOneWidget);
            await tester.enterText(field, 'B');
            await tester.pump(SuggestCubit.pause);
            if (design == 'glass') {
              // The old frame is retained visually but not actionable.
              expect(find.text('Old fixture'), findsOneWidget);
              expect(find.text('Old fixture').hitTestable(), findsNothing);
            } else {
              expect(find.text('Old fixture'), findsNothing);
            }
            expect(page(), findsNothing);
            // A click in the catalogue area dismisses focus without activating a
            // real card underneath the search snapshot.
            final rect = tester.getRect(backdrop);
            await tester.tapAt(rect.topLeft + const Offset(25, 120));
            await tester.pumpAndSettle();
            expect(backdrop, findsNothing);
            delayed.complete(suggestions('Late B fixture', 'B address'));
            await tester.pumpAndSettle();
            expect(find.text('Late B fixture'), findsNothing);
            expect(page(), findsNothing);
            // Refocusing a retained draft repeats only the current query.
            await tester.tap(field);
            await tester.pump(SuggestCubit.pause);
            await tester.pumpAndSettle();
            expect(find.text('Fresh B fixture'), findsOneWidget);
            await tester.tap(find.text('Fresh B fixture'));
            await tester.pumpAndSettle();
            expect(page(), findsOneWidget);
            expect(calls.where((r) => r.url.path == '/v1/house'), hasLength(1));
            expect(calls.where((r) => r.method == 'POST'), isEmpty);
            Navigator.of(tester.element(page())).pop();
            await tester.pumpAndSettle();
            expect(page(), findsNothing);
            expect(backdrop, findsNothing);
            expect(
              tester.widget<EditableText>(field).controller.text,
              'Fresh B fixture',
            );
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            calls.add(r);
            if (r.url.path == '/v1/suggest') {
              final q = r.url.queryParameters['q'];
              if (q == 'A') return suggestions('Old fixture', 'A address');
              if (q == 'B') {
                bCount++;
                if (bCount == 1) return delayed.future;
                return suggestions('Fresh B fixture', 'B address');
              }
              return jsonResponse({'suggestions': []});
            }
            if (r.url.path == '/v1/house') {
              return jsonResponse({
                'r_name': 'Fresh B fixture',
                'r_adress': 'B address',
              });
            }
            return http.Response('', 404);
          }),
        );
      },
    );

    testWidgets(
      '$design cancelled submitted address cannot navigate after late response',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
        });
        final pending = Completer<http.Response>();
        var houseCalls = 0;
        await http.runWithClient(
          () async {
            await launch(tester);
            await tester.enterText(field, 'Address 123');
            await tester.pump(SuggestCubit.pause);
            await tester.pumpAndSettle();
            expect(find.text(emptyMessage), findsOneWidget);
            await tester.testTextInput.receiveAction(TextInputAction.search);
            await tester.pump();
            expect(houseCalls, 1);
            expect(cancel, findsOneWidget);
            await tester.tap(cancel);
            await tester.pumpAndSettle();
            expect(backdrop, findsNothing);
            pending.complete(
              jsonResponse({
                'r_name': 'Late address fixture',
                'r_adress': 'Address 123',
              }),
            );
            await tester.pumpAndSettle();
            expect(page(), findsNothing);
            expect(find.text('Late address fixture'), findsNothing);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            if (r.url.path == '/v1/suggest')
              return jsonResponse({'suggestions': []});
            if (r.url.path == '/v1/house') {
              houseCalls++;
              return pending.future;
            }
            return http.Response('', 404);
          }),
        );
      },
    );

    testWidgets(
      '$design empty and unavailable suggestions, compact keyboard and large text',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'appearance.themeMode': 'dark',
        });
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await http.runWithClient(
          () async {
            await launch(tester, width: design == 'glass' ? 320 : 390);
            tester.view.viewInsets = const FakeViewPadding(bottom: 336);
            await tester.enterText(field, 'none');
            await tester.pump(SuggestCubit.pause);
            await tester.pumpAndSettle();
            expect(find.text(emptyMessage), findsOneWidget);
            expect(tester.getBottomLeft(field).dy, lessThan(844 - 336));
            await tester.enterText(field, 'error');
            await tester.pump(SuggestCubit.pause);
            await tester.pumpAndSettle();
            expect(find.text(unavailableMessage), findsOneWidget);
            expect(find.text(emptyMessage), findsNothing);
            expect(cancel.hitTestable(), findsOneWidget);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
            expect(backdrop, findsNothing);
            expect(page(), findsNothing);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((r) async {
            if (r.url.path == '/v1/suggest') {
              return r.url.queryParameters['q'] == 'error'
                  ? http.Response('', 503)
                  : jsonResponse({'suggestions': []});
            }
            return http.Response('', 404);
          }),
        );
      },
    );

    testWidgets(
      '$design compact release footer, full notes and reduced-motion drag',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'appearance.themeMode': 'dark',
          ReleaseCubit.seenKey: '5.2.2',
        });
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await launch(
          tester,
          width: 320,
          firstLaunch: true,
          releaseAnnouncements: true,
        );
        tester.view.physicalSize = const Size(320, 480);
        await tester.pumpAndSettle();
        final sheet = find.byKey(const ValueKey('release-sheet'));
        expect(sheet, findsOneWidget);
        expect(find.text('Отлично').hitTestable(), findsOneWidget);
        expect(
          find.byKey(const ValueKey('release-close')).hitTestable(),
          findsOneWidget,
        );
        final all = find.byKey(const ValueKey('release-all-notes'));
        expect(all.hitTestable(), findsOneWidget);
        await tester.tap(all);
        await tester.pumpAndSettle();
        // A server-only entry of the history can be newer than the app.
        final current = releases.firstWhere((r) => r.app == appVersion);
        expect(find.text(current.notes.last), findsOneWidget);
        final body = find.byKey(const ValueKey('release-body'));
        await tester.drag(body, const Offset(0, -300));
        await tester.pumpAndSettle();
        expect(sheet, findsOneWidget);
        expect(find.text('Отлично').hitTestable(), findsOneWidget);
        final handle = find.byKey(const ValueKey('release-drag-handle'));
        await tester.drag(handle, const Offset(0, 35));
        await tester.pumpAndSettle();
        expect(sheet, findsOneWidget);
        await tester.drag(handle, const Offset(0, 175));
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        expect(
          (await SharedPreferences.getInstance()).getString(
            ReleaseCubit.seenKey,
          ),
          appVersion,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Desktop release Escape persists once and keeps the application route',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'glass',
        ReleaseCubit.seenKey: '5.2.2',
      });
      await launch(
        tester,
        width: 1000,
        firstLaunch: true,
        releaseAnnouncements: true,
      );
      final sheet = find.byKey(const ValueKey('release-sheet'));
      expect(sheet, findsOneWidget);
      expect(find.text('Отлично').hitTestable(), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(find.text(featuredHouses.first.name), findsOneWidget);
      expect(
        (await SharedPreferences.getInstance()).getString(ReleaseCubit.seenKey),
        appVersion,
      );
    },
  );

  testWidgets(
    'Platform back dismisses the release overlay without popping the app',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'glass',
        ReleaseCubit.seenKey: '5.2.2',
      });
      await launch(tester, firstLaunch: true, releaseAnnouncements: true);
      final sheet = find.byKey(const ValueKey('release-sheet'));
      expect(sheet, findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(find.byType(GlassSearchBar), findsOneWidget);
      expect(
        (await SharedPreferences.getInstance()).getString(ReleaseCubit.seenKey),
        appVersion,
      );
    },
  );

  test(
    'Partial OSM suggestions are not cached as a complete successful lookup',
    () async {
      final cubit = SuggestCubit();
      addTearDown(cubit.close);
      var normal = 0, osm = 0;
      await http.runWithClient(
        () async {
          cubit.changeCity('samui', osm: true);
          for (var i = 0; i < 2; i++) {
            final next = cubit.stream.firstWhere(
              (state) => state.text == 'Test' && !state.loading,
            );
            cubit.type('Test');
            final result = await next;
            expect(result.items.single.title, 'Named fixture');
            expect(result.incomplete, isTrue);
            cubit.type('');
          }
          expect(normal, 2);
          expect(osm, 2);
        },
        () => MockClient((r) async {
          if (r.url.path == '/v1/suggest') {
            normal++;
            return suggestions('Named fixture', 'Name');
          }
          if (r.url.path == '/v1/osm/search') {
            osm++;
            return http.Response('', 503);
          }
          return http.Response('', 404);
        }),
      );
    },
  );

  for (final (design, action) in [
    ('glass', 'edit'),
    ('classic', 'clear'),
    ('glass', 'tab'),
  ]) {
    testWidgets('$design $action invalidates an in-flight explicit search', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design,
        'appearance.animations': false,
      });
      final pending = Completer<http.Response>();
      final field = find.byType(EditableText);
      await http.runWithClient(
        () async {
          await launch(tester);
          await tester.enterText(field, 'Address 7');
          await tester.pump(SuggestCubit.pause);
          await tester.pumpAndSettle();
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pump();
          if (action == 'edit') {
            await tester.enterText(field, 'Different address');
            await tester.pump(SuggestCubit.pause);
          } else if (action == 'clear') {
            await tester.tap(find.byIcon(Icons.clear));
            await tester.pump();
          } else {
            final bar = find.byType(GlassTabBar);
            await tester.tap(
              find.descendant(of: bar, matching: find.text('Настройки')),
            );
            await tester.pumpAndSettle();
          }
          pending.complete(
            jsonResponse({
              'r_name': 'Cancelled house',
              'r_adress': 'Address 7',
            }),
          );
          await tester.pumpAndSettle();
          if (action == 'tab') {
            await tester.tap(
              find.descendant(
                of: find.byType(GlassTabBar),
                matching: find.text('Поиск'),
              ),
            );
            await tester.pumpAndSettle();
          }
          expect(find.byType(GlassHousePage), findsNothing);
          expect(find.byType(HousePage), findsNothing);
          expect(find.text('Cancelled house'), findsNothing);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((r) async {
          if (r.url.path == '/v1/suggest')
            return jsonResponse({'suggestions': []});
          if (r.url.path == '/v1/house') return pending.future;
          return http.Response('', 404);
        }),
      );
    });
  }

  testWidgets(
    'Release handle moves with drag, cancelled drag returns and swipe persists',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'glass',
        'appearance.animations': true,
        ReleaseCubit.seenKey: '5.2.2',
      });
      await launch(
        tester,
        width: 390,
        firstLaunch: true,
        releaseAnnouncements: true,
      );
      final sheet = find.byKey(const ValueKey('release-sheet'));
      final handle = find.byKey(const ValueKey('release-drag-handle'));
      final transform = find.byKey(const ValueKey('release-drag-offset'));
      final drag = await tester.startGesture(tester.getCenter(handle));
      await drag.moveBy(const Offset(0, 45));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.widget<Transform>(transform).transform.getTranslation().y,
        greaterThan(0),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
      expect(
        tester.widget<Transform>(transform).transform.getTranslation().y,
        closeTo(0, 1),
      );
      await tester.drag(handle, const Offset(0, 180));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(
        (await SharedPreferences.getInstance()).getString(ReleaseCubit.seenKey),
        appVersion,
      );
    },
  );
  for (final design in ['glass', 'classic']) {
    testWidgets('$design release body scroll first; reduced direct top drag and cancel/close', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design, 'appearance.animations': false,
        ReleaseCubit.seenKey: '5.2.2',
      });
      tester.platformDispatcher.textScaleFactorTestValue = 1.65;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await launch(tester, width: 320, firstLaunch: true, releaseAnnouncements: true);
      tester.view.physicalSize = const Size(320, 480);
      await tester.pumpAndSettle();
      final sheet = find.byKey(const ValueKey('release-sheet'));
      final body = find.byKey(const ValueKey('release-body'));
      final transform = find.byKey(const ValueKey('release-drag-offset'));
      final handle = find.byKey(const ValueKey('release-drag-handle'));
      await tester.tap(find.byKey(const ValueKey('release-all-notes')));
      await tester.pumpAndSettle();
      final scroll = tester.widget<SingleChildScrollView>(body).controller!;
      expect(scroll.position.maxScrollExtent, greaterThan(100));
      scroll.jumpTo(100);
      await tester.pump();
      await tester.drag(body, const Offset(0, 40));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      expect(tester.widget<Transform>(transform).transform.getTranslation().y, 0);
      scroll.jumpTo(0);
      await tester.pump();
      final gesture = await tester.startGesture(tester.getCenter(body));
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      final moved = tester.widget<Transform>(transform).transform.getTranslation().y;
      expect(moved, greaterThan(0));
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      expect(tester.widget<Transform>(transform).transform.getTranslation().y, closeTo(moved + 30, 3));
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
      expect(tester.widget<Transform>(transform).transform.getTranslation().y, closeTo(0, 1));
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.getSize(handle).height, greaterThanOrEqualTo(44));
      expect(find.text('Отлично').hitTestable(), findsOneWidget);
      await tester.drag(body, const Offset(0, 175));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect((await SharedPreferences.getInstance()).getString(ReleaseCubit.seenKey), appVersion);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('release closing motion can be caught and cancelled before persistence', (tester) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design': 'glass', 'appearance.animations': true,
      ReleaseCubit.seenKey: '5.2.2',
    });
    await launch(tester, width: 390, firstLaunch: true, releaseAnnouncements: true);
    final handle = find.byKey(const ValueKey('release-drag-handle'));
    final transform = find.byKey(const ValueKey('release-drag-offset'));
    final sheet = find.byKey(const ValueKey('release-sheet'));
    final swipe = await tester.startGesture(tester.getCenter(handle));
    await swipe.moveBy(const Offset(0, 135));
    await tester.pump();
    await swipe.up();
    await tester.pump();
    expect(sheet, findsOneWidget);
    expect(handle.hitTestable(), findsOneWidget);
    final catchGesture = await tester.startGesture(tester.getCenter(handle));
    final caught = tester.widget<Transform>(transform).transform.getTranslation().y;
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.widget<Transform>(transform).transform.getTranslation().y, closeTo(caught, 3));
    // Reverse the caught sheet by a real pointer movement, then cancel it.
    await catchGesture.moveBy(const Offset(0, -50));
    await tester.pump();
    expect(tester.widget<Transform>(transform).transform.getTranslation().y, lessThan(caught));
    await catchGesture.cancel();
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
    expect(tester.widget<Transform>(transform).transform.getTranslation().y, closeTo(0, 1));
    expect((await SharedPreferences.getInstance()).getString(ReleaseCubit.seenKey), '5.2.2');
    await tester.tap(find.byKey(const ValueKey('release-close')));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect((await SharedPreferences.getInstance()).getString(ReleaseCubit.seenKey), appVersion);
  });

}
