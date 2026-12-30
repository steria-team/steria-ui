import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/onboarding/onboarding_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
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

  @override
  DateTime get runningBuild => DateTime.utc(2026, 12, 30, 12);

  @override
  Future<void> install(AppUpdate update) async {
    installed.add(update.buildTime);
    if (fails) throw Exception('not served yet');
  }
}

void main() {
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
          await tester.tap(find.text(tab).last);
          await tester.pumpAndSettle();
        }

        await launch(tester, width: 600);
        expect(requests, 0);

        await open('Настройки');
        expect(requests, 1);
        expect(find.textContaining('не удалось узнать версию'), findsOneWidget);

        online = true;
        await open('Поиск');
        await open('Настройки');
        expect(requests, 2);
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
        await tester.pumpAndSettle();
        expect(updater.installed, hasLength(2));
        expect(find.textContaining('загружаем'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }, () => client);
    });
  }
}
