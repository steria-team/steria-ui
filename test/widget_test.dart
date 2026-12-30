import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/app_version.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/bloc/theme/theme.dart';
import 'package:steriaf/main.dart';
import 'package:steriaf/ui/glass/glass_app.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';

/// Starts the app the way a launch does.
Future<void> launch(WidgetTester tester, {double width = 390}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final appearance = await AppearanceCubit.load();
  await tester.pumpWidget(
    MultiBlocProvider(
      key: UniqueKey(),
      providers: [
        BlocProvider(create: (_) => NavigatorBloc()),
        BlocProvider(create: (_) => ThemeBloc()),
        BlocProvider(create: (_) => HouseBloc()),
        BlocProvider.value(value: appearance),
      ],
      child: SteriaApp(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Glass design is the default', (tester) async {
    await launch(tester);

    expect(find.byType(GlassApp), findsOneWidget);
    expect(find.byType(CupertinoTextField), findsOneWidget);
    expect(find.text('Название улицы и номер дома'), findsOneWidget);
  });

  testWidgets('Tabs change by tap and by drag', (tester) async {
    await launch(tester);
    final bar = find.byType(GlassTabBar);
    int index() => tester.widget<GlassTabBar>(bar).index;

    await tester.tap(find.descendant(of: bar, matching: find.text('Избранное')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    expect(index(), 1);

    await tester.timedDrag(
        bar, const Offset(150, 0), const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(index(), 2);
  });

  testWidgets('A card opens the house and the button closes it',
      (tester) async {
    await launch(tester);

    await tester.tap(find.text('Test'));
    await tester.pumpAndSettle();
    expect(find.byType(GlassHousePage), findsOneWidget);

    await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
    await tester.pumpAndSettle();
    expect(find.byType(GlassHousePage), findsNothing);
  });

  testWidgets('The previous design can be turned on, is remembered, and back',
      (tester) async {
    // The test font is far wider than the real one, and the classic settings
    // do not shrink their text, so an iPhone width would overflow here only.
    await launch(tester, width: 600);
    await tester.tap(find.text('Настройки').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Вернуть прошлый дизайн'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Вернуть прошлый дизайн'));
    await tester.pumpAndSettle();
    expect(find.byType(GlassApp), findsNothing);
    expect(find.text('Дизайн'), findsOneWidget);

    await launch(tester, width: 600);
    expect(find.byType(ClassicApp), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Воспользуйся строкой поиска'), findsOneWidget);

    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Новый'));
    await tester.pumpAndSettle();
    expect(find.byType(GlassApp), findsOneWidget);
    expect(find.byType(ClassicApp), findsNothing);
  });

  testWidgets('Nothing moves when the system asks to reduce motion',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await launch(tester);

    await tester.tap(find.text('Избранное').last);
    await tester.pump();
    await tester.pump();
    expect(tester.widget<GlassTabBar>(find.byType(GlassTabBar)).index, 1);
    expect(tester.hasRunningAnimations, isFalse);
  });

  test('Shown version matches pubspec.yaml', () {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains(RegExp('^version: ${RegExp.escape(appVersion)}\$', multiLine: true)),
    );
  });
}
