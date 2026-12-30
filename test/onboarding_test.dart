import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/onboarding/onboarding_cubit.dart';
import 'package:steriaf/main.dart';
import 'package:steriaf/ui/glass/glass_app.dart';
import 'package:steriaf/ui/glass/glass_settings_page.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';

import 'launch.dart';

void main() {
  final tour = find.byKey(const ValueKey('onboarding-tour'));

  testWidgets('New visitor can read four steps and finish only once', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await launch(tester, firstLaunch: true);
    expect(tour, findsOneWidget);
    expect(find.text('Узнайте историю здания'), findsOneWidget);
    expect(
      find.descendant(of: tour, matching: find.byType(GlassSurface)),
      findsWidgets,
    );
    void checkImage(int index, String name) {
      final image = tester.widget<Image>(
        find.byKey(ValueKey('onboarding-image-$index')),
      );
      expect(
        (image.image as AssetImage).assetName,
        'lib/data/onboarding/$name.webp',
      );
    }

    checkImage(0, 'building');
    var index = 0;
    for (final title in [
      'Познакомьтесь с архитекторами',
      'Посмотрите на дом по-новому',
      'Исследуйте город',
    ]) {
      await tester.tap(find.text('Далее'));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      index++;
      checkImage(index, ['building', 'architect', 'switch', 'nearby'][index]);
    }
    await tester.tap(find.text('Начать'));
    await tester.pumpAndSettle();
    expect(tour, findsNothing);
    expect(
      (await SharedPreferences.getInstance()).getBool(OnboardingCubit.seenKey),
      true,
    );
    await launch(tester, firstLaunch: true);
    expect(tour, findsNothing);
  });

  testWidgets('Skip is remembered', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await launch(tester, firstLaunch: true);
    await tester.tap(find.text('Пропустить'));
    await tester.pumpAndSettle();
    expect(tour, findsNothing);
    await launch(tester, firstLaunch: true);
    expect(tour, findsNothing);
  });

  for (final design in ['classic', 'glass']) {
    testWidgets('$design: returning visitor can reopen from settings', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'appearance.design': design});
      await launch(tester, width: 600, firstLaunch: true);
      expect(tour, findsNothing);
      await tester.tap(find.text('Настройки').last);
      await tester.pumpAndSettle();
      final help = find.text('Как пользоваться');
      if (design == 'glass') {
        await tester.scrollUntilVisible(
          help,
          150,
          scrollable: find.descendant(
            of: find.byType(GlassSettingsPage),
            matching: find.byType(Scrollable),
          ),
        );
      }
      await tester.ensureVisible(help);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Как пользоваться'));
      await tester.pumpAndSettle();
      expect(tour, findsOneWidget);
      final panes = find.descendant(
        of: tour,
        matching: find.byType(GlassSurface),
      );
      expect(panes, design == 'glass' ? findsWidgets : findsNothing);
      expect(
        find.text('Пример нового дизайна'),
        design == 'classic' ? findsOneWidget : findsNothing,
      );
      await tester.tap(find.text('Пропустить'));
      await tester.pumpAndSettle();
      expect(tour, findsNothing);
      expect(
        find.byType(design == 'glass' ? GlassApp : ClassicApp),
        findsOneWidget,
      );
      expect(find.text('Как пользоваться'), findsOneWidget);
    });
  }

  testWidgets('Sign-in callbacks and direct routes are not covered', (
    tester,
  ) async {
    for (final uri in [
      'https://example.org/?signin=ticket',
      'https://example.org/#/settings',
    ]) {
      SharedPreferences.setMockInitialValues({});
      final onboarding = await OnboardingCubit.load(Uri.parse(uri));
      expect(onboarding.state, false);
      await onboarding.close();
    }
  });

  testWidgets('Tour controls remain reachable on a short screen', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await launch(tester, firstLaunch: true);
    tester.view.physicalSize = const Size(320, 480);
    await tester.pumpAndSettle();
    expect(find.text('Пропустить').hitTestable(), findsOneWidget);
    expect(find.text('Далее').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Пропустить'));
    await tester.pumpAndSettle();
    expect(tour, findsNothing);
  });

  testWidgets('Dark mode uses a dark crop and native glass', (tester) async {
    SharedPreferences.setMockInitialValues({'appearance.themeMode': 'dark'});
    await launch(tester);
    final app = tester.element(find.byType(SteriaApp));
    app.read<OnboardingCubit>().open();
    await tester.pumpAndSettle();
    final pane = find.descendant(of: tour, matching: find.byType(GlassSurface));
    expect(pane, findsWidgets);
    final image = tester.widget<Image>(
      find.byKey(const ValueKey('onboarding-image-0')),
    );
    expect(
      (image.image as AssetImage).assetName,
      'lib/data/onboarding/dark-building.webp',
    );
  });
}
