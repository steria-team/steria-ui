import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/version/update_banner.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/onboarding/onboarding_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'settings_navigation.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/app_version.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/version/app_update.dart';
import 'package:steriaf/ui/version/time_ago.dart';

import 'launch.dart';

/// Runs as a web build made at noon.
class FakeUpdater extends AppUpdater {
  final installed = <String>[];
  bool fails = true;
  Completer<void>? pending;

  @override
  DateTime get runningBuild => DateTime.utc(2026, 12, 30, 12);

  @override
  Future<void> install(AppUpdate update) async {
    installed.add(update.buildTime);
    final wait = pending;
    if (wait != null) await wait.future;
    if (fails) throw Exception('not served yet');
  }
}

void main() {

  for (final design in ['glass', 'classic']) {
    for (final width in [320.0, 390.0]) {
      for (final motion in ['animated', 'app-off', 'system-off']) {
        testWidgets(
          '$design update cat width=$width motion=$motion',
          (tester) async {
            SharedPreferences.setMockInitialValues({
              'appearance.design': design,
              'appearance.themeMode': width == 320 ? 'dark' : 'light',
              'appearance.animations': motion != 'app-off',
            });
            if (motion == 'system-off') {
              tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
                  const FakeAccessibilityFeatures(disableAnimations: true);
              addTearDown(
                tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
              );
            }
            final updater = FakeUpdater()..pending = Completer<void>();
            AppUpdater.instance = updater;
            addTearDown(() => AppUpdater.instance = const AppUpdater());
            final client = MockClient(
              (request) async => request.url.path.endsWith('version.json')
                  ? http.Response(
                      json.encode({
                        'version': '9.9.9',
                        'build_time': '2026-12-30T12:05:00Z',
                      }),
                      200,
                    )
                  : http.Response('', 404),
            );
            await http.runWithClient(() async {
              await launch(tester, width: width);
              final scene = find.byKey(const ValueKey('update-cat-scene'));
              final banner = find.byKey(const ValueKey('global-update-banner'));
              final button = find.text('Обновить');
              expect(scene, findsNothing);
              await tester.tap(button);
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 300));
              expect(scene, findsOneWidget);
              expect(
                find.descendant(
                  of: banner,
                  matching: find.textContaining('загружаем'),
                ),
                findsOneWidget,
              );
              expect(updater.installed, hasLength(1));
              expect(tester.getRect(banner).width, lessThanOrEqualTo(width - 24));
              expect(tester.getRect(banner).height, lessThanOrEqualTo(145));
              expect(tester.getRect(banner).contains(tester.getCenter(scene)), isTrue);
              expect(tester.takeException(), isNull);

              Future<Uint8List> frame() async {
                final boundary = tester.renderObject<RenderRepaintBoundary>(scene);
                final image = await boundary.toImage(pixelRatio: 1);
                final rgba = (await image.toByteData(
                  format: ui.ImageByteFormat.rawRgba,
                ))!.buffer.asUint8List();
                image.dispose();
                return rgba;
              }

              final first = (await tester.runAsync(frame))!;
              await tester.pump(const Duration(milliseconds: 800));
              final second = (await tester.runAsync(frame))!;
              final previewDir = Platform.environment['STERIA_UPDATE_PREVIEW_DIR'];
              if (previewDir != null &&
                  motion == 'animated' &&
                  ((design == 'glass' && width == 320) ||
                   (design == 'classic' && width == 390))) {
                await tester.runAsync(() async {
                  final card = tester.renderObject<RenderRepaintBoundary>(
                    find.byKey(const ValueKey('global-update-card-render')),
                  );
                  final image = await card.toImage(pixelRatio: 2);
                  final png = (await image.toByteData(
                    format: ui.ImageByteFormat.png,
                  ))!.buffer.asUint8List();
                  image.dispose();
                  await File(
                    '$previewDir/banner-$design-${width.toInt()}.png',
                  ).writeAsBytes(png);
                });
              }
              if (motion == 'animated') {
                expect(first, isNot(orderedEquals(second)));
              } else {
                expect(first, orderedEquals(second));
              }
              // No redundant action is offered during an accepted install.
              expect(button, findsNothing);
              expect(
                find.byKey(const ValueKey('global-update-action')),
                findsNothing,
              );
              // The opaque pending banner consumes its own hits.
              await tester.tapAt(tester.getCenter(banner));
              await tester.pump();
              expect(updater.installed, hasLength(1));
              updater.pending!.complete();
              await tester.pumpAndSettle();
              expect(scene, findsNothing);
              expect(
                find.descendant(
                  of: banner,
                  matching: find.textContaining('не получилось'),
                ),
                findsOneWidget,
              );
              expect(tester.takeException(), isNull);
              // Retry is available again, with no automatic extra request.
              expect(button, findsOneWidget);
              updater.pending = null;
              await tester.tap(button);
              await tester.pumpAndSettle();
              expect(updater.installed, hasLength(2));
              expect(scene, findsNothing);
              await tester.pumpWidget(const SizedBox.shrink());
            }, () => client);
          },
        );
      }
    }
  }
  test('Time since the update in words', () {
    final now = DateTime.utc(2026, 12, 30, 12);
    String ago(Duration passed) => timeAgo(now.subtract(passed), now: now);

    expect(ago(const Duration(minutes: -5)), 'только что');
    expect(ago(const Duration(seconds: 59)), 'только что');
    expect(ago(const Duration(minutes: 1)), '1 минуту назад');
    expect(ago(const Duration(minutes: 12)), '12 минут назад');
    expect(ago(const Duration(minutes: 22)), '22 минуты назад');
    expect(ago(const Duration(hours: 1)), '1 час назад');
    expect(ago(const Duration(hours: 21)), '21 час назад');
    expect(ago(const Duration(days: 3)), '3 дня назад');
    expect(ago(const Duration(days: 29)), '29 дней назад');
    expect(ago(const Duration(days: 60)), '2 месяца назад');
    expect(ago(const Duration(days: 364)), '12 месяцев назад');
    expect(ago(const Duration(days: 365)), '1 год назад');
    expect(ago(const Duration(days: 365 * 5)), '5 лет назад');
  });

  testWidgets(
    'glass: floating notification stays above onboarding below safe area',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'glass',
        'appearance.themeMode': 'dark',
        'appearance.animations': false,
      });
      final updater = FakeUpdater();
      AppUpdater.instance = updater;
      addTearDown(() => AppUpdater.instance = const AppUpdater());
      final client = MockClient(
        (request) async => request.url.path.endsWith('version.json')
            ? http.Response(
                json.encode({
                  'version': '9.9.9',
                  'build_time': '2026-12-30T12:05:00Z',
                }),
                200,
              )
            : http.Response('', 404),
      );
      await http.runWithClient(() async {
        await launch(tester, width: 320);
        BlocProvider.of<OnboardingCubit>(
          tester.element(find.byKey(const ValueKey('global-update-navigator'))),
        ).open();
        tester.view.padding = const FakeViewPadding(top: 24);
        await tester.pumpAndSettle();
        final banner = find.byKey(const ValueKey('global-update-banner'));
        final tour = find.byKey(const ValueKey('onboarding-tour'));
        expect(tour, findsOneWidget);
        expect(banner, findsOneWidget);
        expect(tester.getRect(banner).top, greaterThanOrEqualTo(32));
        expect(tester.getRect(banner).width, lessThanOrEqualTo(296));
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Обновить'));
        await tester.pumpAndSettle();
        expect(updater.installed, ['2026-12-30T12:05:00Z']);
        expect(tour, findsOneWidget);
        expect(find.textContaining('не получилось'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }, () => client);
    },
  );

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design: floating update owns pointer and AX actions over reset control',
      (tester) async {
        final handle = tester.ensureSemantics();
        tester.view.physicalSize = const Size(420, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({
          'appearance.animations': false,
        });
        final appearance = await AppearanceCubit.load();
        final navigator = NavigatorBloc();
        final updater = FakeUpdater();
        updater.fails = true;
        AppUpdater.instance = updater;
        addTearDown(() => AppUpdater.instance = const AppUpdater());
        addTearDown(appearance.close);
        addTearDown(navigator.close);
        var accidentalReset = 0, otherTap = 0;
        var available = true;
        await http.runWithClient(
          () async {
            await tester.pumpWidget(
              MultiBlocProvider(
                providers: [
                  BlocProvider.value(value: appearance),
                  BlocProvider.value(value: navigator),
                ],
                child: GlobalAppUpdate(
                  child: MaterialApp(
                    theme: design == 'glass'
                        ? glassThemeData(Brightness.light)
                        : null,
                    builder: (context, child) => AppUpdateBanner(child: child!),
                    home: Scaffold(
                      body: Stack(
                        children: [
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: 144,
                            child: TextButton(
                              onPressed: () {
                                accidentalReset++;
                              },
                              child: const Text('Сбросить рисунки ИИ'),
                            ),
                          ),
                          Positioned(
                            top: 220,
                            left: 20,
                            child: TextButton(
                              onPressed: () {
                                otherTap++;
                              },
                              child: const Text('Другое действие'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final banner = find.byKey(const ValueKey('global-update-banner'));
            final action = find.byKey(const ValueKey('global-update-action'));
            final reset = find.text('Сбросить рисунки ИИ');
            expect(banner, findsOneWidget);
            // The dangerous underlying control physically overlaps the floating
            // Update action. Never dispatch the gesture to the underlying route.
            expect(
              tester
                  .getRect(
                    find.ancestor(of: reset, matching: find.byType(TextButton)),
                  )
                  .contains(tester.getCenter(action)),
              isTrue,
            );
            await tester.tapAt(tester.getCenter(action));
            await tester.pumpAndSettle();
            expect(updater.installed, hasLength(1));
            expect(accidentalReset, 0);
            // An accessibility action has its own independently actionable node,
            // even though the underlying button is also in the semantics tree.
            tester.semantics.tap(find.semantics.byLabel('Обновить'));
            await tester.pumpAndSettle();
            expect(updater.installed, hasLength(2));
            expect(accidentalReset, 0);
            // Nonbutton padding/title cannot click through either.
            await tester.tapAt(
              tester.getTopLeft(banner) + const Offset(15, 12),
            );
            await tester.pumpAndSettle();
            expect(accidentalReset, 0);
            await tester.tap(find.text('Другое действие'));
            await tester.pumpAndSettle();
            expect(otherTap, 1);
            // The region vanishes cleanly after the update offer disappears.
            available = false;
            await tester.pump(const Duration(minutes: 2));
            await tester.pumpAndSettle();
            expect(banner, findsNothing);
            expect(find.semantics.byLabel('Обновить').evaluate(), isEmpty);
            await tester.tap(reset);
            await tester.pumpAndSettle();
            expect(accidentalReset, 1);
            await tester.pumpWidget(const SizedBox.shrink());
          },
          () => MockClient(
            (r) async => http.Response(
              json.encode({
                'version': '9.9.9',
                'build_time': available
                    ? '2026-12-30T12:05:00Z'
                    : '2026-12-30T12:00:00Z',
              }),
              200,
            ),
          ),
        );
        handle.dispose();
      },
    );
  }

  for (final design in ['glass', 'classic']) {
    testWidgets('$design: settings show both versions, asked at each opening', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'appearance.design': design});
      var requests = 0;
      var online = false;
      final updated = DateTime.now().toUtc().subtract(const Duration(hours: 3));
      final client = MockClient((request) async {
        // The sign-in and the drawings are not about versions.
        if (const [
          '/v1/auth',
          '/v1/illustrations/stats',
        ].contains(request.url.path)) {
          return http.Response('', 404);
        }
        requests++;
        expect(request.url.path, '/v1/version');
        return online
            ? http.Response(
                json.encode({
                  'version': '7.8.9',
                  'updated_at': updated.toIso8601String(),
                }),
                200,
              )
            : http.Response('', 404);
      });
      await http.runWithClient(() async {
        Future<void> open(String tab) async {
          await returnToSettingsRoot(tester);
          await tester.tap(find.text(tab).last);
          await tester.pumpAndSettle();
          if (tab == 'Настройки') await openCompactSettingsSection(tester, 'about');
        }

        await launch(tester, width: 600);
        expect(requests, 0);

        await open('Настройки');
        expect(requests, 1);
        await tester.scrollUntilVisible(find.textContaining('не удалось узнать версию'), 160, scrollable: find.byType(Scrollable).last);
        await tester.pumpAndSettle();
        expect(find.textContaining('не удалось узнать версию'), findsOneWidget);

        online = true;
        await open('Поиск');
        await open('Настройки');
        expect(requests, 2);
        await tester.scrollUntilVisible(find.textContaining('7.8.9'), 160, scrollable: find.byType(Scrollable).last);
        await tester.pumpAndSettle();
        expect(find.textContaining(appVersion), findsOneWidget);
        expect(find.textContaining('7.8.9'), findsOneWidget);
        expect(find.textContaining('обновлён 3 часа назад'), findsOneWidget);
      }, () => client);
    });

    testWidgets('$design: global update appears on a pushed page', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'appearance.design': design});
      final updater = FakeUpdater();
      AppUpdater.instance = updater;
      addTearDown(() => AppUpdater.instance = const AppUpdater());
      var available = false;
      var offline = false;
      var checks = 0;
      final client = MockClient((request) async {
        if (!request.url.path.endsWith('version.json')) {
          return http.Response('', 404);
        }
        checks++;
        if (offline) return http.Response('', 503);
        return http.Response(
          json.encode({
            'version': '9.9.9',
            'build_time': available
                ? '2026-12-30T12:05:00Z'
                : '2026-12-30T12:00:00Z',
          }),
          200,
        );
      });
      await http.runWithClient(() async {
        await launch(tester, width: design == 'classic' ? 600 : 390);
        final banner = find.byKey(const ValueKey('global-update-banner'));
        expect(checks, 1);
        expect(banner, findsNothing);

        await tester.tap(find.text('Исаакиевский собор'));
        await tester.pumpAndSettle();
        final detail = find.byType(
          design == 'glass' ? GlassHousePage : HousePage,
        );
        expect(detail, findsOneWidget);
        final before = tester.getRect(detail);
        available = true;
        await tester.pump(const Duration(minutes: 2));
        await tester.pumpAndSettle();
        expect(checks, 2);
        expect(banner, findsOneWidget);
        expect(detail, findsOneWidget);
        // Notification must float above the route without resizing or moving it.
        final notification = tester.getRect(banner);
        expect(tester.getRect(detail), before);
        expect(notification.top, greaterThanOrEqualTo(before.top + 8));
        expect(notification.bottom, lessThan(before.top + 150));
        expect(notification.width, lessThanOrEqualTo(480));
        expect(notification.left, greaterThan(before.left));
        expect(notification.right, lessThan(before.right));
        expect(notification.center.dx, closeTo(before.center.dx, 1));
        expect(find.text('Доступна версия 9.9.9'), findsOneWidget);
        expect(updater.installed, isEmpty);

        // A later unavailable build must not leave a false update offer.
        offline = true;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(banner, findsNothing);
        expect(checks, 3);
        await tester.pumpWidget(const SizedBox.shrink());
      }, () => client);
    });

    testWidgets('$design: a newer build is offered and installed', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'appearance.design': design});
      final updater = FakeUpdater();
      AppUpdater.instance = updater;
      addTearDown(() => AppUpdater.instance = const AppUpdater());
      Map<String, String> site = {'version': appVersion};
      final client = MockClient(
        (request) async => request.url.path.endsWith('version.json')
            ? http.Response(json.encode(site), 200)
            : http.Response('', 404),
      );
      await http.runWithClient(() async {
        final button = find.text('Обновить');
        Future<void> reopen() async {
          await tester.tap(find.text('Поиск').last);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Настройки').last);
          await tester.pumpAndSettle();
        }

        await launch(tester, width: 600);
        await reopen();
        expect(button, findsNothing);
        site['build_time'] = '2026-12-30T12:00:00Z';
        await reopen();
        expect(button, findsNothing);

        site['build_time'] = '2026-12-30T12:05:00Z';
        await reopen();
        expect(button, findsOneWidget);
        expect(find.textContaining('Доступно обновление'), findsOneWidget);

        // Coming back to the open settings is enough.
        site = {'version': '9.9.9', 'build_time': '2026-12-30T12:09:00Z'};
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pumpAndSettle();
        expect(find.textContaining('Доступна версия 9.9.9'), findsOneWidget);

        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(updater.installed, ['2026-12-30T12:09:00Z']);
        expect(find.textContaining('не получилось'), findsOneWidget);
        updater.fails = false;
        await tester.tap(button);
        // A successful installer stays pending until the browser reloads.
        // The cat deliberately animates, so settling would wait forever.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(updater.installed, hasLength(2));
        expect(find.textContaining('загружаем'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }, () => client);
    });
  }
}
