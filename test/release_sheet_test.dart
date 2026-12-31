import 'package:flutter/cupertino.dart' show CupertinoButton;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/app_version.dart';
import 'package:steriaf/bloc/release/release_cubit.dart';
import 'package:steriaf/data/releases.dart';
import 'package:steriaf/ui/version/release_sheet.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';

import 'launch.dart';

void main() {
  final uri = Uri.parse('https://example.org/');
  final sheet = find.byKey(const ValueKey('release-sheet'));
  final tour = find.byKey(const ValueKey('onboarding-tour'));

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'A fresh visitor skips the announcement and remembers the version',
    () async {
      final cubit = await ReleaseCubit.load(uri);
      expect(cubit.state, isNull);
      expect(
        (await SharedPreferences.getInstance()).getString(ReleaseCubit.seenKey),
        appVersion,
      );
      await cubit.close();
    },
  );

  test('A server-only release never replaces the app announcement', () async {
    SharedPreferences.setMockInitialValues({'onboarding.seen': true});
    const current = Release(app: '2.21.0', date: '2026-12-30', notes: ['App']);
    final cubit = await ReleaseCubit.load(
      uri,
      version: '2.21.0',
      history: [
        const Release(server: '9.0.0', date: '2026-12-30', notes: ['Server']),
        current,
      ],
    );
    expect(cubit.state, current);
    await cubit.dismiss();
    expect(cubit.state, isNull);
    expect(
      (await SharedPreferences.getInstance()).getString(ReleaseCubit.seenKey),
      '2.21.0',
    );
    final relaunch = await ReleaseCubit.load(
      uri,
      version: '2.21.0',
      history: [current],
    );
    expect(relaunch.state, isNull);
    await cubit.close();
    await relaunch.close();
  });

  test(
    'Sign-in links defer the sheet, but an update on a routed page does not',
    () async {
      SharedPreferences.setMockInitialValues({ReleaseCubit.seenKey: '2.20.0'});
      final linked = await ReleaseCubit.load(
        Uri.parse('https://example.org/?signin=abc'),
      );
      expect(linked.state, isNull);
      final normal = await ReleaseCubit.load(
        Uri.parse('https://example.org/#/settings'),
      );
      expect(normal.state?.app, appVersion);
      await normal.dismiss();
      final old = await ReleaseCubit.load(uri, version: '2.20.0');
      expect(old.state, isNull);
      await linked.close();
      await normal.close();
      await old.close();
    },
  );

  testWidgets('First launch displays only onboarding', (tester) async {
    await launch(tester, firstLaunch: true, releaseAnnouncements: true);
    expect(tour, findsOneWidget);
    expect(sheet, findsNothing);
    await tester.tap(find.text('Пропустить'));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
  });

  testWidgets('An unfinished tour takes precedence across an update', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({ReleaseCubit.seenKey: '2.20.0'});
    await launch(tester, firstLaunch: true, releaseAnnouncements: true);
    expect(tour, findsOneWidget);
    expect(sheet, findsNothing);
    await tester.tap(find.text('Пропустить'));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
  });

  testWidgets('Older release without artwork still has a dismissible sheet', (
    tester,
  ) async {
    final cubit = ReleaseCubit(
      null,
      const Release(
        app: '2.19.0',
        date: '2026-12-30',
        notes: ['Прежнее обновление'],
      ),
    );
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: const MaterialApp(home: ReleaseGate(child: SizedBox.expand())),
      ),
    );
    expect(find.text('Прежнее обновление'), findsOneWidget);
    expect(find.text('Приложение обновилось'), findsOneWidget);
    expect(find.byIcon(Icons.auto_awesome_outlined), findsOneWidget);
    await tester.tap(find.text('Отлично'));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    await cubit.close();
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('$design: update announcement displays only once', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design,
        ReleaseCubit.seenKey: '2.20.0',
      });
      await launch(
        tester,
        width: 600,
        firstLaunch: true,
        releaseAnnouncements: true,
      );
      expect(sheet, findsOneWidget);
      expect(tour, findsNothing);
      final surface = find.byKey(const ValueKey('release-glass-surface'));
      if (design == 'glass') {
        expect(surface, findsOneWidget);
        expect(tester.widget<GlassSurface>(surface).blur, isTrue);
        expect(
          find.descendant(of: surface, matching: find.byType(BackdropFilter)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: surface, matching: find.byType(CupertinoButton)),
          findsOneWidget,
        );
      } else {
        expect(surface, findsNothing);
        expect(
          find.descendant(of: sheet, matching: find.byType(FilledButton)),
          findsOneWidget,
        );
      }
      expect(find.byKey(const ValueKey('release-artwork')), findsOneWidget);
      expect(find.text('Что нового • $appVersion'), findsOneWidget);
      // The announcement is about the app; a server-only entry can be newer.
      final current = releases.firstWhere((r) => r.app == appVersion);
      expect(find.text(current.headline!), findsOneWidget);
      await tester.ensureVisible(find.text('Отлично'));
      await tester.tap(find.text('Отлично'));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(
        (await SharedPreferences.getInstance()).getString(ReleaseCubit.seenKey),
        appVersion,
      );
      await launch(
        tester,
        width: 600,
        firstLaunch: true,
        releaseAnnouncements: true,
      );
      expect(sheet, findsNothing);
    });
  }
  testWidgets(
    'Glass release is legible in dark mode and scrolls on small screens',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': 'glass',
        'appearance.themeMode': 'dark',
        'appearance.glassTint': 0.0,
        ReleaseCubit.seenKey: '2.20.0',
      });
      await launch(tester, firstLaunch: true, releaseAnnouncements: true);
      tester.view.physicalSize = const Size(320, 480);
      await tester.pumpAndSettle();
      final surface = find.byKey(const ValueKey('release-glass-surface'));
      expect(surface, findsOneWidget);
      expect(tester.widget<GlassSurface>(surface).minTint, greaterThan(0.7));
      expect(find.byKey(const ValueKey('release-artwork')), findsOneWidget);
      await tester.ensureVisible(find.text('Отлично'));
      await tester.tap(find.text('Отлично'));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
