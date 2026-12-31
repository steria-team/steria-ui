import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/glass/glass_app.dart';
import 'package:steriaf/ui/glass/glass_settings_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/pages/settings_page.dart';

import 'launch.dart';

void main() {
  for (final width in [320.0, 390.0]) {
    testWidgets('Classic theme is selectable, persisted and shared at $width', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'classic',
        'appearance.themeMode': 'light',
        'appearance.animations': false,
      });
      await launch(tester, width: width);

      await tester.tap(find.text('Настройки'));
      await tester.pumpAndSettle();
      final settings = find.byType(SettingsPage);
      final theme = find.byKey(const ValueKey('classic-theme-mode'));
      Brightness brightness() =>
          Theme.of(tester.element(settings)).brightness;
      Future<void> choose(String label) async {
        await tester.tap(theme);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      expect(brightness(), Brightness.light);
      await choose('Тёмная');
      expect(brightness(), Brightness.dark);
      expect(
        (await SharedPreferences.getInstance()).getString('appearance.themeMode'),
        'dark',
      );

      await tester.tap(find.text('Поиск'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Исаакиевский собор'));
      await tester.pumpAndSettle();
      final house = find.byType(HousePage);
      expect(Theme.of(tester.element(house)).brightness, Brightness.dark);
      final license = find.textContaining('CC BY-SA');
      await tester.scrollUntilVisible(
        license,
        160,
        scrollable: find.descendant(
          of: house,
          matching: find.byType(Scrollable),
        ).first,
      );
      expect(license, findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Настройки'));
      await tester.pumpAndSettle();
      await choose('Светлая');
      expect(brightness(), Brightness.light);
      await choose('Авто');
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(brightness(), Brightness.dark);
      expect(
        (await SharedPreferences.getInstance()).getString('appearance.themeMode'),
        'system',
      );

      await tester.tap(find.text('Новый'));
      await tester.pumpAndSettle();
      expect(find.byType(GlassApp), findsOneWidget);
      final appearance = tester
          .element(find.byType(GlassApp))
          .read<AppearanceCubit>()
          .state;
      expect(appearance.themeMode, ThemeMode.system);
      expect(
        Theme.of(tester.element(find.byType(GlassSettingsPage))).brightness,
        Brightness.dark,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
