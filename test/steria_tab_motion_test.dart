import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';
import 'package:steriaf/ui/widgets/steria_tab_icon.dart';
import 'package:steriaf/ui/widgets/steria_tab_motion.dart';

const _tabs = [
  GlassTab(
    Icons.search,
    Icons.search,
    'Поиск',
    iconKind: SteriaTabIconKind.search,
  ),
  GlassTab(Icons.map, Icons.map, 'Карта', iconKind: SteriaTabIconKind.map),
  GlassTab(
    Icons.settings,
    Icons.settings,
    'Настройки',
    iconKind: SteriaTabIconKind.settings,
  ),
];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'one bounded position settles once, reverses and catches without a jump',
    (tester) async {
      final motion = SteriaTabMotionController(vsync: tester, count: 3);
      addTearDown(motion.dispose);
      final settled = <bool>[];
      motion.addListener(() => settled.add(motion.settled));
      expect(motion.settled, isTrue);
      motion.select(2);
      expect(motion.selectedIndex, 2);
      expect(motion.isAnimating, isTrue);
      expect(motion.settled, isFalse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final outbound = motion.value;
      expect(motion.velocity.isFinite, isTrue);
      expect(outbound, inExclusiveRange(0, 2));
      motion.catchMotion();
      await tester.pump(const Duration(milliseconds: 90));
      expect(motion.value, outbound);
      expect(motion.settled, isFalse);
      motion.select(0);
      expect(motion.value, outbound);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(motion.value, inExclusiveRange(0, outbound));
      await tester.pumpAndSettle();
      expect(motion.value, 0);
      expect(motion.settled, isTrue);
      expect(
        settled.last,
        isTrue,
        reason: 'Outgoing pages retire on the final notification',
      );
      motion.catchMotion();
      motion.select(0);
      expect(motion.isAnimating, isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  testWidgets(
    'drag previews, cancels, projects velocity and clamps both edges',
    (tester) async {
      final motion = SteriaTabMotionController(vsync: tester, count: 3);
      addTearDown(motion.dispose);
      motion.dragBy(1);
      expect(motion.value, 0);
      expect(motion.endDrag(2), 0);
      motion.beginDrag();
      motion.dragBy(.4);
      expect(motion.value, closeTo(.4, .0001));
      expect(motion.selectedIndex, 0);
      expect(motion.nearestIndex, 0);
      expect(motion.isDragging, isTrue);
      expect(motion.settled, isFalse);
      motion.cancelDrag();
      await tester.pumpAndSettle();
      expect(motion.value, 0);
      motion.beginDrag();
      motion.dragBy(.4);
      expect(motion.endDrag(5), 1);
      await tester.pumpAndSettle();
      expect(motion.value, 1);
      motion.beginDrag();
      motion.dragBy(8);
      expect(motion.value, 2);
      expect(motion.nearestIndex, 2);
      expect(motion.endDrag(100), 2);
      await tester.pumpAndSettle();
      motion.beginDrag();
      motion.dragBy(-8);
      expect(motion.value, 0);
      expect(motion.endDrag(-100), 0);
      await tester.pumpAndSettle();
      expect(motion.value, 0);
      expect(motion.settled, isTrue);
    },
  );

  testWidgets(
    'reduce motion stops auto travel, leaves direct drag and ignores release momentum',
    (tester) async {
      final motion = SteriaTabMotionController(vsync: tester, count: 3);
      addTearDown(motion.dispose);
      motion.select(2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(motion.value, inExclusiveRange(0, 2));
      motion.sync(index: 2, count: 3, reduced: true);
      expect(motion.value, 2);
      expect(motion.settled, isTrue);
      motion.select(0);
      expect(motion.value, 0);
      motion.beginDrag();
      motion.dragBy(.3);
      motion.sync(index: 0, count: 3, reduced: false);
      motion.sync(index: 0, count: 3, reduced: true);
      expect(motion.value, .3);
      expect(motion.isDragging, isTrue);
      expect(motion.endDrag(8), 0);
      expect(motion.value, 0);
      expect(motion.settled, isTrue);
      motion.sync(index: 1, count: 3, reduced: true);
      expect(motion.value, 1);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  testWidgets('hiding the map retires drag and maps settings to the new slot', (
    tester,
  ) async {
    final motion = SteriaTabMotionController(vsync: tester, count: 3, index: 2);
    addTearDown(motion.dispose);
    motion.beginDrag();
    motion.dragBy(-.6);
    motion.sync(index: 1, count: 2, reduced: false);
    expect(motion.count, 2);
    expect(motion.selectedIndex, 1);
    expect(motion.value, 1);
    expect(motion.isDragging, isFalse);
    expect(motion.settled, isTrue);
    motion.dragBy(1);
    expect(motion.endDrag(-8), 1);
    motion.sync(index: 0, count: 2, reduced: false);
    await tester.pumpAndSettle();
    expect(motion.value, 0);
  });

  for (final reduced in [false, true]) {
    testWidgets(
      'bar shares exact paint position, commits only on release and cancels vertical motion reduced=$reduced',
      (tester) async {
        final motion = SteriaTabMotionController(vsync: tester, count: 3);
        addTearDown(motion.dispose);
        final calls = <int>[];
        await tester.pumpWidget(
          _BarHarness(
            controller: motion,
            onChanged: calls.add,
            reduced: reduced,
          ),
        );
        final bar = find.byType(GlassTabBar);
        final pill = find.byKey(const ValueKey('glass-tab-selection'));
        final origin = tester.getTopLeft(bar).dx + 4;
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Поиск')),
        );
        await gesture.moveBy(const Offset(48, 0));
        await tester.pump();
        expect(motion.value, closeTo(.48, .001));
        expect(
          tester.getTopLeft(pill).dx,
          closeTo(origin + motion.value * 100, .01),
        );
        expect(calls, isEmpty);
        await gesture.moveBy(const Offset(12, 0));
        await tester.pump();
        expect(motion.value, closeTo(.6, .001));
        await gesture.cancel();
        await tester.pumpAndSettle();
        expect(motion.value, 0);
        expect(calls, isEmpty);
        final vertical = await tester.startGesture(
          tester.getCenter(find.text('Карта')),
        );
        await vertical.moveBy(const Offset(1, -35));
        await vertical.up();
        await tester.pumpAndSettle();
        expect(calls, isEmpty);
        expect(motion.selectedIndex, 0);
        await tester.tap(find.text('Настройки'));
        expect(calls, [2]);
        await tester.pumpAndSettle();
        expect(motion.value, 2);
        final from = tester.getCenter(find.text('Настройки'));
        final drag = await tester.startGesture(from);
        await drag.moveBy(const Offset(-110, 0));
        await tester.pump(const Duration(milliseconds: 200));
        expect(calls, [2]);
        await drag.up();
        await tester.pumpAndSettle();
        expect(calls, [2, 1]);
        expect(motion.value, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'secondary pointer cannot commit; reselect and keyboard remain usable',
    (tester) async {
      final motion = SteriaTabMotionController(vsync: tester, count: 3);
      addTearDown(motion.dispose);
      final calls = <int>[];
      await tester.pumpWidget(
        _BarHarness(controller: motion, onChanged: calls.add),
      );
      final first = await tester.startGesture(
        tester.getCenter(find.text('Поиск')),
        pointer: 1,
      );
      final second = await tester.startGesture(
        tester.getCenter(find.text('Настройки')),
        pointer: 2,
      );
      await second.up();
      await tester.pump();
      expect(calls, isEmpty);
      await first.cancel();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Поиск'));
      await tester.pumpAndSettle();
      expect(calls, [0]);
      final icon = tester.widget<SteriaTabIcon>(
        find.byType(SteriaTabIcon).first,
      );
      expect(icon.replayToken, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(calls.length, 2);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unclaimed two-pointer press resumes the caught destination without a tap',
    (tester) async {
      final motion = SteriaTabMotionController(vsync: tester, count: 3);
      addTearDown(motion.dispose);
      final calls = <int>[];
      await tester.pumpWidget(
        _BarHarness(controller: motion, onChanged: calls.add),
      );
      await tester.tap(find.text('Настройки'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      final first = await tester.startGesture(
        tester.getCenter(find.text('Поиск')),
        pointer: 10,
      );
      final second = await tester.startGesture(
        tester.getCenter(find.text('Карта')),
        pointer: 11,
      );
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
      expect(calls, [2]);
      expect(motion.value, 2);
      await tester.tap(find.text('Поиск'));
      await tester.pumpAndSettle();
      expect(calls, [2, 0]);
    },
  );

  testWidgets(
    'replacing shared and owned controllers detaches old listeners safely',
    (tester) async {
      final key = GlobalKey<_BarHarnessState>();
      final external = SteriaTabMotionController(
        vsync: tester,
        count: 3,
        index: 2,
      );
      addTearDown(external.dispose);
      await tester.pumpWidget(_BarHarness(key: key, onChanged: (_) {}));
      await tester.tap(find.text('Настройки'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        _BarHarness(key: key, controller: external, onChanged: (_) {}),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Поиск'));
      await tester.pumpAndSettle();
      expect(external.value, 0);
      await tester.pumpWidget(_BarHarness(key: key, onChanged: (_) {}));
      await tester.pumpAndSettle();
      final pill = find.byKey(const ValueKey('glass-tab-selection'));
      final before = tester.getTopLeft(pill);
      external.select(2);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(pill), before);
      await tester.tap(find.text('Карта'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(pill).dx, closeTo(before.dx + 100, .001));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Escape cancels the held drag and the next keyboard tap works', (
    tester,
  ) async {
    final motion = SteriaTabMotionController(vsync: tester, count: 3);
    addTearDown(motion.dispose);
    final calls = <int>[];
    await tester.pumpWidget(
      _BarHarness(controller: motion, onChanged: calls.add),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    final drag = await tester.startGesture(
      tester.getCenter(find.text('Поиск')),
    );
    await drag.moveBy(const Offset(70, 0));
    await tester.pump();
    expect(motion.value, greaterThan(0));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(motion.value, 0);
    await drag.up();
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(calls, [0]);
  });

  for (final searchFocused in [false, true]) {
    testWidgets(
      'Escape cancels pointer drag without pre-focusing the bar searchFocused=$searchFocused',
      (tester) async {
        final motion = SteriaTabMotionController(vsync: tester, count: 3);
        final searchFocus = FocusNode();
        addTearDown(motion.dispose);
        addTearDown(searchFocus.dispose);
        final calls = <int>[];
        await tester.pumpWidget(
          _BarHarness(
            controller: motion,
            onChanged: calls.add,
            searchFocus: searchFocus,
          ),
        );
        if (searchFocused) searchFocus.requestFocus();
        await tester.pump();
        expect(searchFocus.hasFocus, searchFocused);
        final drag = await tester.startGesture(
          tester.getCenter(find.text('Поиск')),
        );
        await drag.moveBy(const Offset(70, 0));
        await tester.pump();
        expect(motion.isDragging, isTrue);
        expect(
          searchFocus.hasFocus,
          searchFocused,
          reason: 'Pointer down and drag do not steal keyboard focus',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
        expect(
          motion.isDragging,
          isTrue,
          reason: 'Ordinary keys do not cancel the gesture',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(motion.isDragging, isFalse);
        expect(motion.value, 0);
        await drag.up();
        await tester.pumpAndSettle();
        expect(
          calls,
          isEmpty,
          reason: 'A release after Escape must not commit',
        );
        expect(searchFocus.hasFocus, searchFocused);
        await tester.tap(find.text('Карта'));
        await tester.pumpAndSettle();
        expect(calls, [1]);
        expect(
          searchFocus.hasFocus,
          searchFocused,
          reason: 'Only the shell callback decides whether to unfocus search',
        );
      },
    );
  }

  testWidgets('removing a held bar retires its temporary keyboard handler', (
    tester,
  ) async {
    final motion = SteriaTabMotionController(vsync: tester, count: 3);
    addTearDown(motion.dispose);
    await tester.pumpWidget(_BarHarness(controller: motion, onChanged: (_) {}));
    final drag = await tester.startGesture(
      tester.getCenter(find.text('Поиск')),
    );
    await drag.moveBy(const Offset(70, 0));
    await tester.pump();
    final position = motion.value;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(
      motion.value,
      position,
      reason:
          'A removed bar no longer handles keys for its external controller',
    );
    expect(motion.isDragging, isTrue);
    await drag.cancel();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('slot changes during a held press retire that tap', (
    tester,
  ) async {
    final harness = GlobalKey<_BarHarnessState>();
    final calls = <int>[];
    await tester.pumpWidget(_BarHarness(key: harness, onChanged: calls.add));
    final press = await tester.startGesture(
      tester.getCenter(find.text('Поиск')),
    );
    harness.currentState!.hideMap();
    await tester.pump();
    await press.up();
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();
    expect(calls, [1]);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'three labels and 44pt targets fit 320px with enlarged text dark=$dark',
      (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          _BarHarness(onChanged: (_) {}, dark: dark, textScale: 2),
        );
        for (final tab in _tabs) {
          expect(find.text(tab.label), findsOneWidget);
        }
        for (final icon in tester.widgetList<SteriaTabIcon>(
          find.byType(SteriaTabIcon),
        )) {
          expect(icon.size, 25);
        }
        expect(tester.getSize(find.byType(GlassTabBar)), const Size(300, 64));
        await tester.tap(find.text('Карта'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'standalone fallback, changed topology and interruption stay responsive',
    (tester) async {
      final harness = GlobalKey<_BarHarnessState>();
      final calls = <int>[];
      await tester.pumpWidget(_BarHarness(key: harness, onChanged: calls.add));
      await tester.tap(find.text('Настройки'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final pill = find.byKey(const ValueKey('glass-tab-selection'));
      final before = tester.getTopLeft(pill).dx;
      final press = await tester.startGesture(
        tester.getCenter(find.text('Карта')),
      );
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.getTopLeft(pill).dx, closeTo(before, .001));
      await press.cancel();
      await tester.pumpAndSettle();
      expect(calls, [2]);
      harness.currentState!.hideMap();
      await tester.pumpAndSettle();
      expect(find.text('Карта'), findsNothing);
      await tester.tap(find.text('Поиск'));
      await tester.pumpAndSettle();
      expect(calls.last, 0);
      expect(tester.takeException(), isNull);
    },
  );
}

class _BarHarness extends StatefulWidget {
  const _BarHarness({
    super.key,
    this.controller,
    required this.onChanged,
    this.reduced = false,
    this.dark = false,
    this.textScale = 1,
    this.searchFocus,
  });
  final SteriaTabMotionController? controller;
  final ValueChanged<int> onChanged;
  final bool reduced;
  final bool dark;
  final double textScale;
  final FocusNode? searchFocus;
  @override
  State<_BarHarness> createState() => _BarHarnessState();
}

class _BarHarnessState extends State<_BarHarness> {
  int index = 0;
  bool map = true;
  void hideMap() => setState(() {
    map = false;
    index = index == 2 ? 1 : 0;
  });
  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => AppearanceCubit(),
    child: MaterialApp(
      theme: glassThemeData(widget.dark ? Brightness.dark : Brightness.light),
      home: MediaQuery(
        data: MediaQueryData(
          disableAnimations: widget.reduced,
          textScaler: TextScaler.linear(widget.textScale),
        ),
        child: Scaffold(
          body: GlassBackground(
            child: Center(
              child: SizedBox(
                width: 300,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.searchFocus != null)
                      TextField(focusNode: widget.searchFocus),
                    GlassTabBar(
                      controller: widget.controller,
                      index: index,
                      tabs: map ? _tabs : [_tabs.first, _tabs.last],
                      onChanged: (value) {
                        widget.onChanged(value);
                        setState(() => index = value);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
