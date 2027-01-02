import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_http.dart' show OwnerAccessTransport;
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/glass/glass_settings_page.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/pages/settings_page.dart';
import 'package:steriaf/ui/widgets/map_home_settings.dart';
import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:steriaf/ui/widgets/motion_settings.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _tap(WidgetTester tester, String key) async {
  final item = _key(key);
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

Future<AppearanceCubit> _mount(
  WidgetTester tester, {
  AppDesign design = AppDesign.glass,
  bool guest = false,
  bool enabled = true,
  bool catalogue = true,
  bool animations = false,
  bool dark = false,
  double width = 390,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  SharedPreferences.setMockInitialValues({
    'account.session': 'test',
    'account.provider': 'yandex',
    'appearance.design': design.name,
    'appearance.animations': animations,
    'appearance.mapHome': enabled,
    if (catalogue)
      'location.cities': jsonEncode({
        'cities': [
          {...City.spb.toJson(), 'footprints': true},
        ],
      }),
  });
  if (guest) {
    OwnerAccessTransport.active = OwnerAccessTransport(
      origin: Uri.parse('https://example.test'),
      currentSession: () => 'test',
      onDenied: () {},
    )..confirmGuest('test');
    addTearDown(() => OwnerAccessTransport.active = null);
  }
  final appearance = await AppearanceCubit.load();
  final account = await AccountCubit.load();
  final cities = await CityCubit.load();
  final brightness = dark ? Brightness.dark : Brightness.light;
  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => appearance),
        BlocProvider(create: (_) => account),
        BlocProvider(create: (_) => cities),
        BlocProvider(create: (_) => HouseBloc()),
        BlocProvider(create: (_) => NavigatorBloc()),
      ],
      child: MaterialApp(
        theme: design == AppDesign.glass
            ? glassThemeData(brightness)
            : ThemeData(brightness: brightness),
        builder: (_, child) => MotionScope(child: child!),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              if (context.watch<AppearanceCubit>().state.mapHome &&
                  context.watch<CityCubit>().showControls) {
                return const Center(child: MapHomeAccountButton());
              }
              return design == AppDesign.glass
                  ? const GlassSettingsPage()
                  : SettingsPage(showBottomBar: false);
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return appearance;
}

void main() {
  testWidgets('duplicate account activation opens just one settings sheet', (
    tester,
  ) async {
    await _mount(tester);
    final avatar = _key('map-home-account');
    // A second queued activation can arrive after the modal blocks taps.
    final activate = tester.widget<SteriaPressable>(avatar).onTap!;
    await tester.tap(avatar);
    activate();
    await tester.pumpAndSettle();
    expect(_key('map-home-settings-close'), findsOneWidget);
    await _tap(tester, 'map-home-settings-close');
    expect(_key('map-home-settings-close'), findsNothing);
    expect(avatar.hitTestable(), findsOneWidget);
  });

  for (final design in AppDesign.values) {
    testWidgets(
      '$design setting enables the map, then avatar can switch it back',
      (tester) async {
        await http.runWithClient(() async {
          final appearance = await _mount(
            tester,
            design: design,
            enabled: false,
          );
          expect(_key('map-home-account'), findsNothing);
          await _tap(tester, 'map-home-switch');
          expect(appearance.state.mapHome, isTrue);
          await _tap(tester, 'map-home-account');
          expect(find.text('Вход через Яндекс'), findsOneWidget);
          expect(find.text('Новый главный экран'), findsOneWidget);
          await tester.tap(find.text('Новый главный экран'));
          await tester.pumpAndSettle();
          expect(appearance.state.mapHome, isFalse);
          expect(_key('map-home-settings-close'), findsNothing);
          expect((await AppearanceCubit.load()).state.mapHome, isFalse);
        }, () => MockClient((_) async => http.Response('', 404)));
      },
    );

    testWidgets('$design opens lazy sections from the avatar', (tester) async {
      final requests = <String>[];
      await http.runWithClient(
        () async {
          final appearance = await _mount(
            tester,
            design: design,
            dark: design == AppDesign.classic,
          );
          appearance.setThemeMode(
            design == AppDesign.classic ? ThemeMode.dark : ThemeMode.light,
          );
          await _tap(tester, 'map-home-account');
          expect(
            find.text(design == AppDesign.classic ? 'Тёмная' : 'Светлая'),
            findsOneWidget,
          );
          for (final entry in {
            'account': 'Выйти',
            'appearance': 'Дизайн',
            'map': 'Стиль карты',
            'research': 'Точность сведений',
            'management': 'Расходы и лимиты',
          }.entries) {
            await _tap(tester, 'settings-open-${entry.key}');
            expect(find.text(entry.value), findsWidgets);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
            expect(_key('map-home-settings-search'), findsOneWidget);
          }
          expect(requests, isEmpty);
          await _tap(tester, 'settings-open-drawings');
          expect(requests, ['GET /v1/illustrations/mine']);
          expect(find.text('Мои рисунки'), findsWidgets);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          await _tap(tester, 'settings-open-management');
          await _tap(tester, 'settings-open-drawing-stats');
          expect(requests.last, 'GET /v1/illustrations/stats');
          final drawings = find.text('Мои рисунки').last;
          await tester.ensureVisible(drawings);
          await tester.pumpAndSettle();
          await tester.tap(drawings);
          await tester.pumpAndSettle();
          expect(requests.last, 'GET /v1/illustrations/mine');
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          for (var i = 0; i < 2; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
          }
          await _tap(tester, 'settings-open-about');
          expect(find.text('Что нового?'), findsOneWidget);
          expect(requests.last, 'GET /v1/version');
          await tester.tap(find.text('Что нового?'));
          await tester.pumpAndSettle();
          expect(find.text('Что нового'), findsWidgets);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((request) async {
          requests.add('${request.method} ${request.url.path}');
          if (request.url.path == '/v1/illustrations/mine') {
            return http.Response('{"drawings":[]}', 200);
          }
          return http.Response('', 404);
        }),
      );
    });
  }

  testWidgets(
    'Guest search expands, filters sections and exposes no owner actions',
    (tester) async {
      await _mount(tester, guest: true, width: 320, scale: 1.7);
      await _tap(tester, 'map-home-account');
      expect(find.textContaining('Гость'), findsOneWidget);
      expect(find.text('Мои рисунки'), findsNothing);
      expect(find.text('Управление'), findsNothing);
      expect(find.text('Точность сведений'), findsOneWidget);
      final grip = _key('steria-sheet-grip-visual');
      final medium = tester.getCenter(grip).dy;
      expect(medium, inInclusiveRange(260, 300));
      final search = _key('map-home-settings-search');
      await tester.enterText(search, '  ГоРоДа ');
      await tester.pumpAndSettle();
      expect(tester.getCenter(grip).dy, lessThan(100));
      expect(find.text('Оформление'), findsNothing);
      expect(find.text('Карта и города'), findsOneWidget);
      await tester.enterText(search, 'журналы');
      await tester.pumpAndSettle();
      expect(find.text('Настройки не найдены'), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 340);
      await tester.pumpAndSettle();
      expect(search.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _tap(tester, 'map-home-settings-close');
      expect(search, findsNothing);
    },
  );

  testWidgets(
    'Settings grip, drag, outside tap, Back and Escape dismiss the sheet',
    (tester) async {
      await _mount(tester, animations: true);
      await _tap(tester, 'map-home-account');
      final grip = _key('steria-sheet-grip-visual');
      await _tap(tester, 'steria-sheet-detent');
      expect(tester.getCenter(grip).dy, lessThan(100));
      await tester.fling(grip, const Offset(0, 210), 1400);
      await tester.pumpAndSettle();
      expect(tester.getCenter(grip).dy, greaterThan(250));
      await tester.fling(grip, const Offset(0, 400), 1900);
      await tester.pumpAndSettle();
      expect(grip, findsNothing);
      await _tap(tester, 'map-home-account');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(grip, findsNothing);
      await _tap(tester, 'map-home-account');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(grip, findsNothing);
      await _tap(tester, 'map-home-account');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(grip, findsNothing);
    },
  );

  testWidgets('The keyboard preserves the settings query in landscape', (
    tester,
  ) async {
    await _mount(tester);
    await _tap(tester, 'map-home-account');
    final search = _key('map-home-settings-search');
    await tester.enterText(search, 'Дизайн');
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(700, 320);
    tester.view.viewInsets = const FakeViewPadding(bottom: 172);
    await tester.pumpAndSettle();
    expect(find.text('Дизайн'), findsOneWidget);
    expect(find.text('Оформление'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('The experiment is not offered without a usable catalogue', (
    tester,
  ) async {
    await _mount(tester, enabled: false, catalogue: false);
    expect(_key('map-home-switch'), findsNothing);
    expect(_key('map-home-account'), findsNothing);
  });

  testWidgets('Removing the map leaves no dangling settings popup', (
    tester,
  ) async {
    await _mount(tester);
    await _tap(tester, 'map-home-account');
    await _tap(tester, 'settings-open-map');
    final cities = tester.element(find.text('Стиль карты')).read<CityCubit>();
    await cities.setEnabled(false);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_key('map-home-settings-close'), findsNothing);
    expect(_key('map-home-switch'), findsOneWidget);
    await _tap(tester, 'map-home-switch');
    expect(_key('map-home-switch'), findsNothing);
  });
}
