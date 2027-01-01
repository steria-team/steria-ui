import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/glass/glass_route.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/widgets/motion_settings.dart';

import 'launch.dart';
import 'settings_navigation.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'Motion preference persists across launches, designs and themes',
    () async {
      final first = await AppearanceCubit.load();
      expect(first.state.animations, true);
      await first.setAnimations(false);
      first.setDesign(AppDesign.classic);
      first.setThemeMode(ThemeMode.dark);
      final second = await AppearanceCubit.load();
      expect(second.state.animations, false);
      await second.setAnimations(true);
      final third = await AppearanceCubit.load();
      expect(third.state.animations, true);
      await first.close();
      await second.close();
      await third.close();
    },
  );

  testWidgets('OS Reduce Motion overrides both settings values', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await launch(tester);
    final tab = tester.element(find.byType(GlassTabBar));
    expect(MediaQuery.disableAnimationsOf(tab), true);
    final appearance = tab.read<AppearanceCubit>();
    await appearance.setAnimations(false);
    await tester.pumpAndSettle();
    await appearance.setAnimations(true);
    await tester.pumpAndSettle();
    expect(MediaQuery.disableAnimationsOf(tab), true);
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('$design: small screen can switch animation off and on', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design,
        if (design == 'glass') 'appearance.themeMode': 'dark',
      });
      await launch(tester, width: 320);
      tester.view.physicalSize = const Size(320, 580);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Настройки').last);
      await tester.pumpAndSettle();
      await openCompactSettingsSection(tester, 'appearance');
      final toggle = find.byKey(const ValueKey('motion-switch'));
      await tester.scrollUntilVisible(
        toggle,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      final finder = design == 'glass'
          ? toggle
          : find.descendant(of: toggle, matching: find.byType(Switch));
      await tester.tap(finder);
      await tester.pumpAndSettle();
      expect(
        tester
            .element(find.byType(MotionSettings))
            .read<AppearanceCubit>()
            .state
            .animations,
        false,
      );
      expect(
        MediaQuery.disableAnimationsOf(
          tester.element(find.byType(MotionSettings)),
        ),
        true,
      );
      await tester.tap(finder);
      await tester.pumpAndSettle();
      expect(
        MediaQuery.disableAnimationsOf(
          tester.element(find.byType(MotionSettings)),
        ),
        false,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Motion disabled: no tab spring or card route motion', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'appearance.animations': false});
    await launch(tester);
    final tab = find.byType(GlassTabBar);
    expect(MediaQuery.disableAnimationsOf(tester.element(tab)), true);
    await tester.tap(
      find.descendant(of: tab, matching: find.text('Настройки')),
    );
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
    await tester.tap(find.descendant(of: tab, matching: find.text('Поиск')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Исаакиевский собор'));
    await tester.pump();
    expect(find.byIcon(CupertinoIcons.chevron_back), findsOneWidget);
    final route = ModalRoute.of(
      tester.element(find.byIcon(CupertinoIcons.chevron_back)),
    ) as GlassRoute;
    expect(route.transitionDuration, Duration.zero);
    await tester.pumpAndSettle();
  });

  testWidgets('High contrast uses solid glass without backdrop filters', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await launch(tester);
    final pane = find.byType(GlassSurface).first;
    expect(
      find.descendant(of: pane, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
  });
}
