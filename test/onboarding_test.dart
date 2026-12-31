import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:steriaf/ui/glass/glass_house_detail_row.dart';
import 'package:steriaf/ui/glass/glass_surroundings.dart';
import 'package:steriaf/ui/onboarding/onboarding.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';
import 'package:steriaf/ui/widgets/classic_house_detail_row.dart';
import 'package:steriaf/ui/widgets/classic_nearby_list.dart';
import 'package:steriaf/ui/widgets/house_picture_switch.dart';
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
    expect(
      find.descendant(of: tour, matching: find.byType(GlassHouseDetailRow)),
      findsNWidgets(2),
    );
    for (final title in [
      'Познакомьтесь с архитекторами',
      'Посмотрите на дом по-новому',
      'Исследуйте город',
    ]) {
      await tester.tap(find.text('Далее'));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
    }
    expect(
      find.descendant(of: tour, matching: find.byType(GlassNearbyList)),
      findsOneWidget,
    );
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
        find.descendant(
          of: tour,
          matching: find.byType(
            design == 'glass' ? GlassHouseDetailRow : ClassicHouseDetailRow,
          ),
        ),
        findsNWidgets(2),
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

  testWidgets('Dark mode uses live native glass rows', (tester) async {
    SharedPreferences.setMockInitialValues({'appearance.themeMode': 'dark'});
    await launch(tester);
    final app = tester.element(find.byType(SteriaApp));
    app.read<OnboardingCubit>().open();
    await tester.pumpAndSettle();
    final pane = find.descendant(of: tour, matching: find.byType(GlassSurface));
    expect(pane, findsWidgets);
    final rows = find.descendant(
      of: tour,
      matching: find.byType(GlassHouseDetailRow),
    );
    expect(rows, findsNWidgets(2));
    expect(Theme.of(tester.element(rows.first)).brightness, Brightness.dark);
  });

  for (final design in ['glass', 'classic']) {
    testWidgets(
      '$design: actual controls respond locally, no API or navigation',
      (tester) async {
        final calls = <Uri>[];
        final client = MockClient((request) async {
          calls.add(request.url);
          expect(request.method, 'GET');
          return http.Response('', 404);
        });
        SharedPreferences.setMockInitialValues({'appearance.design': design});
        await http.runWithClient(() async {
          await launch(tester, width: design == 'classic' ? 600 : 390);
          tester.element(find.byType(SteriaApp)).read<OnboardingCubit>().open();
          await tester.pumpAndSettle();
          final count = calls.length;
          Finder inside(Finder item) =>
              find.descendant(of: tour, matching: item);
          Future<void> tap(Finder item) async {
            await tester.ensureVisible(item);
            await tester.tap(item);
            await tester.pumpAndSettle();
          }

          await tap(find.text('Далее'));
          expect(inside(find.byType(ArchitectNames)), findsOneWidget);
          await tap(inside(find.text('Монферран О.')));
          expect(
            find.textContaining('откроются биография и работы'),
            findsOneWidget,
          );
          await tap(find.text('Далее'));
          final control = inside(find.byType(HousePictureSwitch));
          expect(control, findsOneWidget);
          expect(
            tester.widget<HousePictureSwitch>(control).selected,
            PictureChoice.photo,
          );
          await tap(
            inside(find.byKey(const ValueKey('picture-choice-classic'))),
          );
          expect(
            tester.widget<HousePictureSwitch>(control).selected,
            PictureChoice.classic,
          );
          await tap(inside(find.byKey(const ValueKey('picture-choice-beta'))));
          expect(
            tester.widget<HousePictureSwitch>(control).selected,
            PictureChoice.beta,
          );
          await tap(inside(find.byKey(const ValueKey('picture-choice-photo'))));
          expect(
            tester.widget<HousePictureSwitch>(control).selected,
            PictureChoice.photo,
          );
          await tap(find.text('Далее'));
          expect(
            inside(
              find.byType(
                design == 'glass' ? GlassNearbyList : ClassicNearbyList,
              ),
            ),
            findsOneWidget,
          );
          await tap(inside(find.text('Гостиница «Астория»')));
          expect(
            find.textContaining('в приложении откроется карточка здания'),
            findsOneWidget,
          );
          expect(calls.length, count);
          expect(tour, findsOneWidget);
          await tap(find.text('Начать'));
          expect(tour, findsNothing);
        }, () => client);
      },
    );
  }

  testWidgets(
    'Classic dark theme uses real rows and retains navigation on a short viewport',
    (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        BlocProvider(
          create: (_) => OnboardingCubit(null, showOnLaunch: true),
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: const OnboardingGate(child: Scaffold()),
          ),
        ),
      );
      expect(find.byType(ClassicHouseDetailRow), findsNWidgets(2));
      expect(find.text('Пропустить').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Далее'));
      await tester.pumpAndSettle();
      expect(find.byType(ArchitectNames), findsOneWidget);
      await tester.tap(find.text('Далее'));
      await tester.pumpAndSettle();
      expect(find.byType(HousePictureSwitch), findsOneWidget);
      await tester.tap(find.text('Далее'));
      await tester.pumpAndSettle();
      expect(find.byType(ClassicNearbyList), findsOneWidget);
      expect(find.text('Начать').hitTestable(), findsOneWidget);
      await tester.drag(
        find.text('Исследуйте город').hitTestable(),
        const Offset(140, 0),
      );
      await tester.pumpAndSettle();
      expect(find.byType(HousePictureSwitch), findsOneWidget);
      final smallHandle = find.byKey(const ValueKey('onboarding-drag-handle'));
      await tester.fling(smallHandle, const Offset(0, 65), 1000);
      await tester.pumpAndSettle();
      expect(tour, findsNothing);
    },
  );
  final handle = find.byKey(const ValueKey('onboarding-drag-handle'));
  final dragOffset = find.byKey(const ValueKey('onboarding-drag-offset'));

  for (final design in ['glass', 'classic']) {
    testWidgets('$design: swipe both ways, no wrap or accidental completion', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'appearance.design': design});
      await launch(tester, width: design == 'classic' ? 600 : 390);
      tester.element(find.byType(SteriaApp)).read<OnboardingCubit>().open();
      await tester.pumpAndSettle();
      Future<void> swipe(double dx) async {
        final point = tester.getCenter(handle);
        await tester.dragFrom(point, Offset(dx, 0));
        await tester.pumpAndSettle();
      }

      await swipe(160);
      expect(find.text('Узнайте историю здания'), findsOneWidget);
      final bodyGesture = await tester.startGesture(
        tester.getCenter(find.text('Узнайте историю здания')),
      );
      await bodyGesture.moveBy(const Offset(-32, 0));
      await tester.pump();
      await bodyGesture.moveBy(const Offset(-48, 0));
      await tester.pump();
      expect(
        tester.widget<Transform>(dragOffset).transform.getTranslation().x,
        lessThan(0),
      );
      await bodyGesture.up();
      await tester.pumpAndSettle();
      expect(find.text('Познакомьтесь с архитекторами'), findsOneWidget);
      await swipe(150);
      expect(find.text('Узнайте историю здания'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await swipe(-150);
      }
      expect(find.text('Исследуйте город'), findsOneWidget);
      await swipe(-150);
      expect(tour, findsOneWidget);
      expect(find.text('Начать'), findsOneWidget);
      await swipe(150);
      expect(find.text('Посмотрите на дом по-новому'), findsOneWidget);
      // The real segmented control still owns its tap.
      await tester.tap(find.byKey(const ValueKey('picture-choice-beta')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<HousePictureSwitch>(find.byType(HousePictureSwitch))
            .selected,
        PictureChoice.beta,
      );
    });

    testWidgets(
      '$design: short sheet drag cancels, longer drag dismisses and persists',
      (tester) async {
        SharedPreferences.setMockInitialValues({'appearance.design': design});
        await launch(
          tester,
          width: design == 'classic' ? 600 : 390,
          firstLaunch: true,
        );
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(OnboardingCubit.seenKey);
        tester.element(find.byType(SteriaApp)).read<OnboardingCubit>().open();
        await tester.pumpAndSettle();
        final initial = tester.getTopLeft(handle);
        final gesture = await tester.startGesture(tester.getCenter(handle));
        await gesture.moveBy(const Offset(0, 35));
        await tester.pump();
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump();
        expect(tester.getTopLeft(handle).dy, greaterThan(initial.dy));
        await gesture.cancel();
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(handle), initial);
        expect(tour, findsOneWidget);
        final short = await tester.startGesture(tester.getCenter(handle));
        await short.moveBy(const Offset(0, 45));
        await tester.pump(const Duration(milliseconds: 350));
        await short.up();
        await tester.pumpAndSettle();
        expect(tour, findsOneWidget);
        expect(tester.getTopLeft(handle), initial);
        expect(prefs.getBool(OnboardingCubit.seenKey), isNull);
        await tester.drag(handle, const Offset(0, 170));
        await tester.pumpAndSettle();
        expect(tour, findsNothing);
        expect(
          (await SharedPreferences.getInstance()).getBool(
            OnboardingCubit.seenKey,
          ),
          isTrue,
        );
        await launch(
          tester,
          width: design == 'classic' ? 600 : 390,
          firstLaunch: true,
        );
        expect(tour, findsNothing);
      },
    );
  }

  testWidgets('Short glass viewport scrolls the examples without dismissing', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await launch(tester, firstLaunch: true);
    tester.view.physicalSize = const Size(320, 480);
    await tester.pumpAndSettle();
    final scroll = find.byKey(const ValueKey('onboarding-scroll-0'));
    expect(scroll, findsOneWidget);
    await tester.drag(scroll, const Offset(0, -100));
    await tester.pumpAndSettle();
    final example = find.byKey(const ValueKey('onboarding-example-0'));
    final practice = tester.getRect(example).intersect(tester.getRect(scroll));
    expect(practice.height, greaterThan(0));
    await tester.dragFrom(practice.center, const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(tour, findsOneWidget);
    expect(find.text('Далее').hitTestable(), findsOneWidget);
    await tester.drag(handle, const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect(find.text('Познакомьтесь с архитекторами'), findsOneWidget);
  });

  testWidgets(
    'Reduced motion: direct drag follows the finger and settles without decoration',
    (tester) async {
      SharedPreferences.setMockInitialValues({'appearance.animations': false});
      await launch(tester);
      tester.element(find.byType(SteriaApp)).read<OnboardingCubit>().open();
      await tester.pumpAndSettle();
      final transform = tester.widget<Transform>(dragOffset);
      expect(transform.transform.getTranslation().y, 0);
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(const Offset(0, 65));
      await tester.pump();
      final moved = tester.widget<Transform>(dragOffset).transform.getTranslation().y;
      expect(moved, greaterThan(0));
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      expect(tester.widget<Transform>(dragOffset).transform.getTranslation().y,
          closeTo(moved + 30, 3));
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(tester.widget<Transform>(dragOffset).transform.getTranslation().y, closeTo(0, 1));
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.getSize(handle).height, greaterThanOrEqualTo(44));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('Познакомьтесь с архитекторами'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text('Узнайте историю здания'), findsOneWidget);
      await tester.drag(handle, const Offset(0, 180));
      await tester.pumpAndSettle();
      expect(tour, findsNothing);
      tester.element(find.byType(SteriaApp)).read<OnboardingCubit>().open();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tour, findsNothing);
    },
  );
  testWidgets('Onboarding title area at scroll top dismisses; practice area retains its gesture', (tester) async {
    SharedPreferences.setMockInitialValues({'appearance.animations': false});
    await launch(tester, width: 320, firstLaunch: true);
    tester.element(find.byType(SteriaApp)).read<OnboardingCubit>().open();
    await tester.pumpAndSettle();
    final title = find.text('Узнайте историю здания');
    final scroll = find.byKey(const ValueKey('onboarding-scroll-0'));
    final controller = tester.widget<SingleChildScrollView>(scroll).controller!;
    controller.jumpTo(0);
    await tester.pump();
    final start = await tester.startGesture(tester.getCenter(title));
    // A pointer held across a frame is not a horizontal swipe.
    await tester.pump(const Duration(milliseconds: 16));
    await start.moveBy(const Offset(0, 40));
    await tester.pump();
    final offset = tester.widget<Transform>(dragOffset).transform.getTranslation().y;
    expect(offset, greaterThan(0));
    await start.moveBy(const Offset(0, 30));
    await tester.pump();
    expect(tester.widget<Transform>(dragOffset).transform.getTranslation().y, closeTo(offset + 30, 3));
    await start.cancel();
    await tester.pumpAndSettle();
    expect(tour, findsOneWidget);
    expect(tester.widget<Transform>(dragOffset).transform.getTranslation().y, closeTo(0, 1));
    // The actual demo has its own interactions. A pointer starting there
    // cannot trigger sheet dismissal, including when the outer list is top.
    final example = find.byKey(const ValueKey('onboarding-example-0'));
    final practice = tester.getRect(example).intersect(tester.getRect(scroll));
    expect(practice.height, greaterThan(0));
    await tester.dragFrom(practice.center, const Offset(0, 180));
    await tester.pumpAndSettle();
    expect(tour, findsOneWidget);
    controller.jumpTo(0);
    await tester.pump();
    await tester.dragFrom(tester.getCenter(title), const Offset(0, 180));
    await tester.pumpAndSettle();
    expect(tour, findsNothing);
    expect((await SharedPreferences.getInstance()).getBool(OnboardingCubit.seenKey), isTrue);
    expect(tester.takeException(), isNull);
  });

}
