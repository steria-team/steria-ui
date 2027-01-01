import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';

const handleKey = ValueKey('steria-sheet-handle');
const closeSemanticsKey = ValueKey('steria-sheet-close-semantics');

/// The owner asked for no cross in sheets (AGENTS.md).
void expectNoCross() {
  expect(find.byIcon(Icons.close), findsNothing);
  expect(find.byIcon(CupertinoIcons.xmark), findsNothing);
}
const detentKey = ValueKey('steria-sheet-detent');
const bodyKey = ValueKey('sheet-test-body');

Future<void> mount(
  WidgetTester tester, {
  required bool glass,
  required bool dark,
  required bool reduced,
  required Widget child,
}) async {
  tester.view.physicalSize = const Size(320, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = 1.65;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: reduced);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final brightness = dark ? Brightness.dark : Brightness.light;
  await tester.pumpWidget(BlocProvider(
    create: (_) => AppearanceCubit(),
    child: MaterialApp(
      theme: glass ? glassThemeData(brightness) : withClassicResponse(ThemeData(brightness: brightness)),
      home: Scaffold(body: child),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  test('velocity projection chooses physical detent, including skipped detent', () {
    expect(steriaSheetDestination(.48, 0), SteriaSheetDetent.half);
    expect(steriaSheetDestination(.74, 0), SteriaSheetDetent.half);
    expect(steriaSheetDestination(.75, 0), SteriaSheetDetent.full);
    expect(steriaSheetDestination(.5, -5), SteriaSheetDetent.closed);
    expect(steriaSheetDestination(.5, 5), SteriaSheetDetent.full);
    expect(steriaSheetDestination(.8, -3, singleHeight: true), SteriaSheetDetent.closed);
    expect(steriaModalDestinationForPixels(35, 0, 680), SteriaSheetDetent.full);
    expect(steriaModalDestinationForPixels(220, 0, 680), SteriaSheetDetent.closed);
    expect(steriaModalDestinationForPixels(25, 900, 680), SteriaSheetDetent.closed);
  });

  for (final glass in [false, true]) {
    for (final reduced in [false, true]) {
      testWidgets('map host nonmodal detents, direct drag and cancel glass=$glass reduced=$reduced', (tester) async {
        final controller = SteriaSheetController();
        var mapTaps = 0, dismissed = 0, content = 'Первое здание';
        late ScrollController scroll;
        late StateSetter replace;
        await mount(tester, glass: glass, dark: reduced, reduced: reduced,
          child: StatefulBuilder(builder: (context, setState) {
            replace = setState;
            return Stack(children: [
              Positioned.fill(child: GestureDetector(
                key: const ValueKey('map-underlay'), behavior: HitTestBehavior.opaque,
                onTap: () => mapTaps++, child: const ColoredBox(color: Colors.grey),
              )),
              Positioned.fill(child: SteriaSheetHost(
                controller: controller, maxHeight: 680, bottomInset: 24,
                contentIdentity: content,
                header: Text(content),
                onDismissed: () => dismissed++,
                builder: (context, inner) {
                  scroll = inner;
                  return ListView.builder(
                    key: bodyKey, controller: inner,
                    physics: const ClampingScrollPhysics(),
                    itemCount: 40,
                    itemBuilder: (_, i) => SizedBox(height: 60, child: Text('Строка $i')),
                  );
                },
              )),
            ]);
          }),
        );
        controller.showHalf();
        await tester.pumpAndSettle();
        expect(controller.detent, SteriaSheetDetent.half);
        expect(controller.heightFraction, closeTo(.5, .005));
        final handle = find.byKey(detentKey);
        expectNoCross();
        expect(tester.getSize(handle).height, greaterThanOrEqualTo(44));
        expect(tester.getSize(handle).width, greaterThanOrEqualTo(44));
        // Outside the half panel, pointer goes to the original map.
        await tester.tapAt(const Offset(160, 90));
        expect(mapTaps, 1);
        expect(dismissed, 0);

        scroll.jumpTo(180);
        await tester.pump();
        await tester.drag(find.byKey(bodyKey), const Offset(0, 65));
        await tester.pumpAndSettle();
        expect(scroll.offset, greaterThan(0));
        expect(controller.heightFraction, closeTo(.5, .005));
        expect(dismissed, 0);

        // At the top, downward pointer movement follows the panel.
        scroll.jumpTo(0);
        await tester.pump();
        final body = await tester.startGesture(tester.getCenter(find.byKey(bodyKey)));
        await body.moveBy(const Offset(0, 40));
        await tester.pump();
        final start = controller.heightFraction;
        await body.moveBy(const Offset(0, 68));
        await tester.pump();
        expect(controller.heightFraction, closeTo(start - .1, .025));
        await body.cancel();
        await tester.pumpAndSettle();
        expect(controller.heightFraction, closeTo(.5, .005));
        expect(dismissed, 0);

        // Direct header motion, no automatic collapse due to scroll.
        final drag = await tester.startGesture(tester.getCenter(handle));
        await drag.moveBy(const Offset(0, -40));
        await tester.pump();
        final current = controller.heightFraction;
        await drag.moveBy(const Offset(0, -68));
        await tester.pump();
        expect(controller.heightFraction, closeTo(current + .1, .025));
        await drag.moveBy(const Offset(0, -150));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
        expect(controller.detent, SteriaSheetDetent.full);
        expect(controller.heightFraction, closeTo(1, .005));
        expect(dismissed, 0);

        // A new building replaces the same panel rather than piling routes.
        scroll.jumpTo(120);
        replace(() => content = 'Второе здание');
        await tester.pumpAndSettle();
        expect(find.text('Первое здание'), findsNothing);
        expect(find.text('Второе здание'), findsOneWidget);
        expect(find.byKey(closeSemanticsKey), findsOneWidget);
        expect(scroll.offset, 0);
        expect(controller.detent, SteriaSheetDetent.full);

        await tester.tap(handle);
        await tester.pumpAndSettle();
        expect(controller.detent, SteriaSheetDetent.half);
        if (!reduced) {
          controller.showFull();
          await tester.pump(const Duration(milliseconds: 80));
          final catching = await tester.startGesture(tester.getCenter(handle));
          final caught = controller.heightFraction;
          await tester.pump(const Duration(milliseconds: 90));
          expect(controller.heightFraction, closeTo(caught, .01));
          await catching.cancel();
          await tester.pumpAndSettle();
          expect(controller.heightFraction, closeTo(1, .005));
        }
        // A screen reader closes it without any visible button.
        tester.semantics.tap(find.semantics.byLabel('Закрыть'));
        await tester.pumpAndSettle();
        expect(controller.heightFraction, 0);
        expect(dismissed, 1);
        expect(find.byKey(closeSemanticsKey), findsNothing);
        // Escape and a swipe of the handle close it too.
        controller.showHalf();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(dismissed, 2);
        controller.showHalf();
        await tester.pumpAndSettle();
        await tester.drag(handle, const Offset(0, 300));
        await tester.pumpAndSettle();
        expect(controller.heightFraction, 0);
        expect(dismissed, 3);
        await tester.tapAt(const Offset(160, 580));
        expect(mapTaps, 2);
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
      });

      testWidgets('ordinary typed modal one height, close/Escape and no stack glass=$glass reduced=$reduced', (tester) async {
        int? result = -1;
        await mount(tester, glass: glass, dark: reduced, reduced: reduced,
          child: Builder(builder: (context) => Center(child: TextButton(
            onPressed: () async {
              result = await showSteriaSheet<int>(
                context: context,
                builder: (sheetContext) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Выберите действие'),
                    TextButton(
                      onPressed: () => Navigator.of(sheetContext).pop(7),
                      child: const Text('Выбрать'),
                    ),
                  ],
                ),
              );
            },
            child: const Text('Открыть'),
          ))),
        );
        await tester.tap(find.text('Открыть'));
        await tester.pumpAndSettle();
        final sheet = find.byType(BottomSheet);
        expect(sheet, findsOneWidget);
        expect(tester.getSize(sheet).height, lessThan(400));
        expectNoCross();
        expect(tester.getSize(find.byKey(handleKey)).height, greaterThanOrEqualTo(44));
        expect(tester.getSize(find.byKey(handleKey)).width, greaterThanOrEqualTo(44));
        await tester.tap(find.text('Выбрать'));
        await tester.pumpAndSettle();
        expect(result, 7);
        expect(sheet, findsNothing);
        await tester.tap(find.text('Открыть'));
        await tester.pumpAndSettle();
        for (final close in <Future<void> Function()>[
          () => tester.tap(find.byKey(handleKey)),
          () async => tester.semantics.tap(find.semantics.byLabel('Закрыть')),
          () => tester.tapAt(const Offset(160, 20)), // outside the sheet
          () => tester.drag(find.byKey(handleKey), const Offset(0, 260)),
        ]) {
          result = -1;
          await close();
          await tester.pumpAndSettle();
          expect(result, isNull);
          expect(sheet, findsNothing);
          await tester.tap(find.text('Открыть'));
          await tester.pumpAndSettle();
          expect(sheet, findsOneWidget);
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        await tester.tap(find.text('Открыть'));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        expect(result, isNull);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('modal inner list scrolls first, top-bound drag cancels or dismisses', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    var completed = 0;
    await mount(tester, glass: true, dark: true, reduced: false,
      child: Builder(builder: (context) => Center(child: TextButton(
        onPressed: () async {
          await showSteriaSheet<void>(context: context, builder: (_) => SizedBox(
            height: 300,
            child: ListView.builder(
              key: bodyKey, controller: scroll,
              itemCount: 40,
              itemBuilder: (_, i) => SizedBox(height: 50, child: Text('Строка $i')),
            ),
          ));
          completed++;
        }, child: const Text('Открыть'),
      ))),
    );
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    scroll.jumpTo(200);
    await tester.pump();
    final before = tester.getTopLeft(sheet).dy;
    await tester.drag(find.byKey(bodyKey), const Offset(0, 65));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(0));
    expect(tester.getTopLeft(sheet).dy, closeTo(before, 1));
    expect(completed, 0);
    scroll.jumpTo(0);
    await tester.pump();
    final drag = await tester.startGesture(tester.getCenter(find.byKey(bodyKey)));
    await drag.moveBy(const Offset(0, 40));
    await tester.pump();
    final position = tester.getTopLeft(sheet).dy;
    await drag.moveBy(const Offset(0, 40));
    await tester.pump();
    expect(tester.getTopLeft(sheet).dy, closeTo(position + 40, 4));
    await drag.cancel();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(sheet).dy, closeTo(before, 1));
    expect(completed, 0);
    // A deliberate longer swipe dismisses, without a content action.
    final down = await tester.startGesture(tester.getCenter(find.byKey(bodyKey)));
    await down.moveBy(const Offset(0, 70));
    await tester.pump();
    await down.moveBy(const Offset(0, 200));
    await tester.pump();
    await down.up();
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(completed, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });
  for(final glass in [false,true]){
    testWidgets('building full settle is delivered after interrupted close and re-open glass=$glass', (tester) async{
      final controller=SteriaSheetController();final settled=<SteriaSheetDetent>[];
      var admitted=false;
      controller.addListener((){
        if(controller.detent!=SteriaSheetDetent.full) admitted=false;
      });
      await mount(tester,glass:glass,dark:false,reduced:false,child:SteriaSheetHost(
        controller:controller,maxHeight:680,buildingMockup:true,
        layout:const SteriaSheetLayout(available:680,compactHeight:92,mediumHeight:340,compactBottom:86),
        onMoving:()=>admitted=false,onSettled:(detent){settled.add(detent);admitted=detent==SteriaSheetDetent.full;},
        builder:(_,scroll)=>const SizedBox.expand()));
      controller.showFull();await tester.pumpAndSettle();
      expect(admitted,isTrue);settled.clear();
      controller.dismiss();await tester.pump(const Duration(milliseconds:40));expect(admitted,isFalse);
      // Cached exact selection arrives while the previous close is in flight;
      // the owner immediately expands it without waiting for medium settle.
      controller.showMedium();await tester.pump(const Duration(milliseconds:20));
      controller.showFull();await tester.pumpAndSettle();
      expect(controller.heightFraction,closeTo(1,.001));
      expect(settled,[SteriaSheetDetent.full]);expect(admitted,isTrue,
        reason:'The new physical full settle must be delivered despite last previous settled detent also being full');
      controller.showCompact();await tester.pumpAndSettle();
      final hit=tester.getRect(find.byKey(detentKey));
      final grip=tester.getRect(find.byKey(const ValueKey('steria-sheet-grip-visual')));
      expect(hit.height,greaterThanOrEqualTo(44));
      expect(grip.top-hit.top,greaterThanOrEqualTo(12),reason:'Compact visual bar starts inside capsule, not in invisible slop');
      await tester.pumpWidget(const SizedBox.shrink());controller.dispose();
    });
  }

}
