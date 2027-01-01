import 'dart:convert';
import 'dart:ui' show SemanticsAction, SemanticsFlag;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/glass/glass_app.dart';
import 'package:steriaf/ui/glass/glass_my_drawings_page.dart';
import 'package:steriaf/ui/glass/glass_settings_controls.dart';
import 'package:steriaf/ui/widgets/motion_settings.dart';
import 'package:steriaf/ui/widgets/reset_illustrations.dart';

import 'launch.dart';
import 'owner_expense_settings_test.dart' as expenses;
import 'settings_navigation.dart';

final _catalogue = {
  'cities': [
    {
      ...City.spb.toJson(),
      'footprints': true,
      'building_research_enabled': true,
    },
    {
      'id': 'samui',
      'name': 'Самуи',
      'lat': 9.512,
      'lon': 100.005,
      'zoom': 13,
      'footprints': true,
      'bounds': [99.89, 9.4, 100.13, 9.62],
      'building_research_enabled': true,
    },
  ],
};

http.Response _json(Object value) => http.Response.bytes(
  utf8.encode(jsonEncode(value)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Client _backend(List<http.Request> requests) =>
    MockClient((request) async {
      requests.add(request);
      expect(request.method, 'GET', reason: 'Settings navigation is read-only');
      switch (request.url.path) {
        case '/v1/auth':
          return _json({
            'providers': ['yandex'],
          });
        case '/v1/cities':
          return _json(_catalogue);
        case '/v1/city/houses':
          return _json({'houses': [], 'total': 0});
        case '/v1/version':
          return _json({'version': '0.40.0'});
        case '/v1/admin/ai-expenses':
          return _json(expenses.ledger(request.url.queryParameters['day']!));
        default:
          return http.Response('', 404);
      }
    });

Future<void> _open(
  WidgetTester tester, {
  double width = 390,
  String theme = 'light',
  bool signedIn = true,
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({
    'appearance.design': 'glass',
    'appearance.themeMode': theme,
    'appearance.animations': false,
    if (signedIn) 'account.session': 'owner',
    if (signedIn) 'account.provider': 'yandex',
  });
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await launch(tester, width: width, loadCities: true);
  await tester.tap(find.text('Настройки').last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'settings headings remain separate from buttons and beta switches',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final requests = <http.Request>[];
      try {
        await http.runWithClient(() async {
          await _open(tester);
          final ownerHeader = find.bySemanticsLabel('Для владельца');
          expect(ownerHeader, findsOneWidget);
          final ownerData = tester.getSemantics(ownerHeader).getSemanticsData();
          expect(ownerData.hasFlag(SemanticsFlag.isHeader), true);
          expect(ownerData.hasFlag(SemanticsFlag.isButton), false);
          expect(ownerData.hasFlag(SemanticsFlag.hasToggledState), false);
          expect(ownerData.hasAction(SemanticsAction.tap), false);
          final management = find.bySemanticsLabel(RegExp('^Управление'));
          expect(management, findsOneWidget);
          final managementData = tester
              .getSemantics(management)
              .getSemanticsData();
          expect(managementData.hasFlag(SemanticsFlag.isButton), true);
          expect(managementData.hasAction(SemanticsAction.tap), true);

          await openCompactSettingsSection(tester, 'research');
          final toggle = find.byKey(const ValueKey('hidden-treasures-switch'));
          await tester.scrollUntilVisible(
            toggle,
            160,
            scrollable: find.byType(Scrollable).hitTestable().first,
          );
          await Scrollable.ensureVisible(tester.element(toggle), alignment: .5);
          await tester.pumpAndSettle();
          final heading = find.bySemanticsLabel('Дополнительные сведения');
          expect(heading, findsOneWidget);
          final headingData = tester.getSemantics(heading).getSemanticsData();
          expect(headingData.hasFlag(SemanticsFlag.isHeader), true);
          expect(headingData.hasFlag(SemanticsFlag.isButton), false);
          expect(headingData.hasFlag(SemanticsFlag.hasToggledState), false);
          expect(headingData.hasAction(SemanticsAction.tap), false);
          final control = find.bySemanticsLabel(
            RegExp('^Спрятанные сокровища'),
          );
          expect(control, findsOneWidget);
          final before = tester.getSemantics(control).getSemanticsData();
          expect(before.hasFlag(SemanticsFlag.hasToggledState), true);
          expect(before.hasFlag(SemanticsFlag.isToggled), false);
          expect(before.hasAction(SemanticsAction.tap), true);
          await tapSettingsItem(tester, toggle);
          final after = tester.getSemantics(control).getSemanticsData();
          expect(after.hasFlag(SemanticsFlag.isToggled), true);
          await returnToSettingsRoot(tester);
          await openCompactSettingsSection(tester, 'appearance');
          for (final label in ['Liquid Glass', 'Классический']) {
            final choice = find.bySemanticsLabel(label);
            expect(choice, findsOneWidget);
            final data = tester.getSemantics(choice).getSemanticsData();
            expect(data.label, label);
            expect(data.hasFlag(SemanticsFlag.isButton), true);
            expect(
              data.hasFlag(SemanticsFlag.isSelected),
              label == 'Liquid Glass',
            );
            expect(data.hasAction(SemanticsAction.tap), true);
          }
          expect(requests.every((r) => r.method == 'GET'), true);
        }, () => _backend(requests));
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'about details, drawing history and expired logs remain reachable',
    (tester) async {
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        await _open(tester);
        await openCompactSettingsSection(tester, 'about');
        await tapSettingsItem(tester, find.text('Кто мы?'));
        expect(
          find.textContaining('Steria рассказывает о домах:'),
          findsOneWidget,
        );
        expect(find.byIcon(CupertinoIcons.xmark), findsNothing);
        await tester.tapAt(const Offset(12, 12));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Steria рассказывает о домах:'),
          findsNothing,
        );
        await returnToSettingsRoot(tester);
        await openCompactSettingsSection(tester, 'drawing-stats');
        await tapSettingsItem(tester, find.text('Мои рисунки'));
        expect(find.byType(GlassMyDrawingsPage), findsOneWidget);
        await returnToSettingsRoot(tester);
        await openCompactSettingsSection(tester, 'logs');
        await tapSettingsItem(
          tester,
          find.byKey(const ValueKey('settings-open-searchHistory')),
        );
        expect(find.text('История обращений'), findsOneWidget);
        expect(find.text('ИИ Бета'), findsOneWidget);
        await returnToSettingsRoot(tester);
        await openCompactSettingsSection(tester, 'logs');
        final account = tester
            .element(find.byType(GlassApp))
            .read<AccountCubit>();
        await account.signOut();
        await tester.pumpAndSettle();
        expect(find.text('Что пошло не так'), findsNothing);
        expect(find.text('Войдите в аккаунт владельца'), findsOneWidget);
        await tapSettingsItem(
          tester,
          find.byKey(const ValueKey('settings-open-account')),
        );
        expect(find.text('Войти через Яндекс'), findsOneWidget);
        expect(requests.every((r) => r.method == 'GET'), true);
        expect(tester.takeException(), isNull);
      }, () => _backend(requests));
    },
  );
  for (final statsStatus in [404, 503]) {
    testWidgets(
      'drawing reset remains explicit when statistics return $statsStatus',
      (tester) async {
        final requests = <http.Request>[];
        await http.runWithClient(
          () async {
            await _open(tester);
            await openCompactSettingsSection(tester, 'drawing-stats');
            await tapSettingsItem(tester, find.text(resetIllustrationsTitle));
            expect(find.byType(AlertDialog), findsOneWidget);
            expect(find.byType(TextField), findsOneWidget);
            expect(requests.where((r) => r.method != 'GET'), isEmpty);
            await tester.tap(find.text('Отмена'));
            await tester.pumpAndSettle();
            expect(find.byType(AlertDialog), findsNothing);
            expect(requests.where((r) => r.method != 'GET'), isEmpty);
            expect(tester.takeException(), isNull);
          },
          () => MockClient((request) async {
            requests.add(request);
            expect(request.method, 'GET');
            if (request.url.path == '/v1/cities') return _json(_catalogue);
            if (request.url.path == '/v1/city/houses')
              return _json({'houses': [], 'total': 0});
            return http.Response(
              '',
              request.url.path == '/v1/illustrations/stats' ? statsStatus : 404,
            );
          }),
        );
      },
    );
  }

  testWidgets('Escape returns from a settings subpage to the compact root', (
    tester,
  ) async {
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      await _open(tester);
      await openCompactSettingsSection(tester, 'appearance');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('settings-open-appearance')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('settings-glass-tint')), findsNothing);
      expect(tester.takeException(), isNull);
    }, () => _backend(requests));
  });

  testWidgets(
    'compact root defers diagnostics and preserves every settings route',
    (tester) async {
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        await _open(tester);
        for (final section in [
          'account',
          'appearance',
          'map',
          'research',
          'management',
          'about',
        ]) {
          expect(
            find.byKey(ValueKey('settings-open-$section')),
            findsOneWidget,
          );
        }
        expect(find.text('Мои рисунки'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('owner-expense-summary')),
          findsNothing,
        );
        expect(
          requests.where(
            (r) =>
                r.url.path.startsWith('/v1/admin/') ||
                r.url.path == '/v1/research/night' ||
                r.url.path == '/v1/illustrations/stats' ||
                r.url.path == '/v1/version',
          ),
          isEmpty,
        );

        for (final section in [
          'account',
          'appearance',
          'map',
          'research',
          'about',
          'expenses',
          'automatic',
          'experiments',
          'logs',
          'drawing-stats',
        ]) {
          await openCompactSettingsSection(tester, section);
          expect(
            find.byIcon(CupertinoIcons.chevron_back).hitTestable(),
            findsWidgets,
            reason: 'A visible return action for $section',
          );
          expect(tester.takeException(), isNull, reason: section);
          await returnToSettingsRoot(tester);
          expect(
            find.byKey(const ValueKey('settings-open-appearance')),
            findsOneWidget,
          );
        }
        expect(
          requests.where((r) => r.url.path == '/v1/admin/ai-expenses'),
          isNotEmpty,
        );
        expect(requests.where((r) => r.url.path == '/v1/version'), isNotEmpty);
        expect(requests.every((r) => r.method == 'GET'), isTrue);
      }, () => _backend(requests));
    },
  );

  testWidgets(
    'appearance controls persist; OS motion preference remains authoritative',
    (tester) async {
      final requests = <http.Request>[];
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await http.runWithClient(() async {
        await _open(tester);
        await openCompactSettingsSection(tester, 'appearance');
        final appearance = tester
            .element(find.byType(GlassApp))
            .read<AppearanceCubit>();
        await tapSettingsItem(tester, find.text('Тёмная'));
        expect(appearance.state.themeMode, ThemeMode.dark);
        expect(
          Theme.of(tester.element(find.byType(MotionSettings))).brightness,
          Brightness.dark,
        );
        await tapSettingsItem(tester, find.text('Светлая'));
        expect(appearance.state.themeMode, ThemeMode.light);
        await tapSettingsItem(tester, find.text('Авто'));
        expect(appearance.state.themeMode, ThemeMode.system);

        final slider = find.byType(CupertinoSlider);
        await tester.ensureVisible(slider);
        await tester.pumpAndSettle();
        final before = appearance.state.glassTint;
        await tester.drag(slider, const Offset(60, 0));
        await tester.pumpAndSettle();
        expect(appearance.state.glassTint, greaterThan(before));
        await tapSettingsItem(
          tester,
          find.byKey(const ValueKey('motion-switch')),
        );
        expect(appearance.state.animations, true);
        expect(
          MediaQuery.disableAnimationsOf(
            tester.element(find.byType(MotionSettings)),
          ),
          true,
        );

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('appearance.themeMode'), 'system');
        expect(
          prefs.getDouble('appearance.glassTint'),
          appearance.state.glassTint,
        );
        expect(prefs.getBool('appearance.animations'), true);
        await returnToSettingsRoot(tester);
        await openCompactSettingsSection(tester, 'appearance');
        expect(
          appearance.state.glassTint,
          prefs.getDouble('appearance.glassTint'),
        );
        expect(tester.takeException(), isNull);
      }, () => _backend(requests));
    },
  );

  testWidgets(
    'map and research controls save local preferences without starting work',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final requests = <http.Request>[];
      try {
        await http.runWithClient(() async {
          await _open(tester, width: 320);
          final context = tester.element(find.byType(GlassApp));
          final appearance = context.read<AppearanceCubit>();
          final cities = context.read<CityCubit>();
          await openCompactSettingsSection(tester, 'map');
          for (final style in SteriaMapStyle.values) {
            await tapSettingsItem(
              tester,
              find.byKey(ValueKey('map-style-${style.name}')),
            );
            expect(appearance.state.mapStyle, style);
            final choiceData = tester
                .getSemantics(find.byKey(ValueKey('map-style-${style.name}')))
                .getSemanticsData();
            expect(choiceData.label, glassMapStyleName(style));
            expect(choiceData.hasFlag(SemanticsFlag.isButton), true);
            expect(choiceData.hasFlag(SemanticsFlag.isSelected), true);
            expect(choiceData.hasAction(SemanticsAction.tap), true);
            expect(
              (await SharedPreferences.getInstance()).getString(
                'appearance.mapStyle',
              ),
              style.name,
            );
          }
          await tapSettingsItem(
            tester,
            find.text('Новый режим городов и карты'),
          );
          expect(cities.enabled, false);
          await returnToSettingsRoot(tester);
          await openCompactSettingsSection(tester, 'research');
          expect(
            find.textContaining('доступны в новом режиме городов и карты'),
            findsOneWidget,
          );
          await tapSettingsItem(
            tester,
            find.byKey(const ValueKey('settings-open-map')),
          );
          expect(find.byKey(const ValueKey('map-style-osm')), findsOneWidget);
          await returnToSettingsRoot(tester);
          await openCompactSettingsSection(tester, 'map');
          await tapSettingsItem(
            tester,
            find.text('Новый режим городов и карты'),
          );
          expect(cities.enabled, true);
          await returnToSettingsRoot(tester);
          await openCompactSettingsSection(tester, 'research');
          for (final accuracy in ResearchAccuracy.values) {
            await tapSettingsItem(tester, find.text(accuracy.title));
            expect(cities.accuracy, accuracy);
            final option = find.bySemanticsLabel(
              RegExp('^${RegExp.escape(accuracy.title)}'),
            );
            expect(option, findsOneWidget);
            final data = tester.getSemantics(option).getSemanticsData();
            expect(data.hasFlag(SemanticsFlag.hasCheckedState), true);
            expect(data.hasFlag(SemanticsFlag.isChecked), true);
          }
          await tapSettingsItem(
            tester,
            find.byKey(const ValueKey('hidden-treasures-switch')),
          );
          expect(cities.hiddenTreasures, true);
          final restored = await CityCubit.load();
          expect(restored.accuracy, ResearchAccuracy.expanded);
          expect(restored.hiddenTreasures, true);
          await restored.close();
          expect(requests.every((r) => r.method == 'GET'), true);
          expect(tester.takeException(), isNull);
        }, () => _backend(requests));
      } finally {
        semantics.dispose();
      }
    },
  );

  for (final width in [320.0, 390.0]) {
    for (final theme in ['light', 'dark']) {
      testWidgets('compact settings fit width=$width, $theme, enlarged text', (
        tester,
      ) async {
        final requests = <http.Request>[];
        await http.runWithClient(() async {
          await _open(tester, width: width, theme: theme, textScale: 1.7);
          for (final section in [
            'account',
            'appearance',
            'map',
            'research',
            'about',
            'management',
          ]) {
            await openCompactSettingsSection(tester, section);
            expect(tester.takeException(), isNull, reason: section);
            final back = find.byIcon(CupertinoIcons.chevron_back).hitTestable();
            expect(back, findsOneWidget);
            expect(tester.getRect(back).left, greaterThanOrEqualTo(0));
            expect(tester.getRect(back).right, lessThanOrEqualTo(width));
            if (section == 'appearance') {
              await tapSettingsItem(
                tester,
                find.text(theme == 'dark' ? 'Светлая' : 'Тёмная'),
              );
              expect(
                Theme.of(
                  tester.element(
                    find.text(theme == 'dark' ? 'Светлая' : 'Тёмная'),
                  ),
                ).brightness,
                theme == 'dark' ? Brightness.light : Brightness.dark,
              );
              await tapSettingsItem(
                tester,
                find.text(theme == 'dark' ? 'Тёмная' : 'Светлая'),
              );
            }
            if (section == 'map' || section == 'research') {
              final scroll = tester.state<ScrollableState>(
                find.byType(Scrollable).hitTestable().first,
              );
              scroll.position.jumpTo(100);
              await tester.pumpAndSettle();
              final header = find.byKey(
                const ValueKey('glass-page-sticky-header'),
              );
              final title = find.descendant(
                of: header,
                matching: find.text(
                  section == 'map' ? 'Карта и города' : 'Поиск сведений',
                ),
              );
              expect(title, findsOneWidget);
              expect(
                find.text('Настройки'),
                findsNothing,
                reason: 'The long back label yields to the sticky title',
              );
              expect(
                tester.getRect(back).right,
                lessThanOrEqualTo(tester.getRect(title).left),
              );
              expect(tester.takeException(), isNull);
            }
            await returnToSettingsRoot(tester);
          }
          expect(requests.every((r) => r.method == 'GET'), true);
        }, () => _backend(requests));
      });
    }
  }

  testWidgets(
    'signed-out root keeps account preferences and hides management',
    (tester) async {
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        await _open(tester, signedIn: false);
        expect(
          find.byKey(const ValueKey('settings-open-management')),
          findsNothing,
        );
        await openCompactSettingsSection(tester, 'account');
        expect(find.text('Войти через Яндекс'), findsOneWidget);
        await tapSettingsItem(tester, find.text('Войти через Яндекс'));
        expect(
          (await SharedPreferences.getInstance()).getString('account.provider'),
          'yandex',
        );
        expect(
          requests.where((r) => r.url.path.startsWith('/v1/admin/')),
          isEmpty,
        );
      }, () => _backend(requests));
    },
  );
}
