import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';
import 'package:steriaf/ui/widgets/city_sheet_shell.dart';
import 'steria_sheet_test.dart' as fixture;

const geometry = SteriaSheetLayout(available: 760, compactHeight: 80,
  mediumHeight: 400, compactBottom: 90);
void main() {
  test('one shared city guard until close settles, selection single-flight', () {
    final coordinator=CitySheetCoordinator();
    var previousClosed=0;
    void close() => previousClosed++;
    coordinator.registerMapPreview(close);
    expect(coordinator.beginSelection(), isFalse);
    expect(coordinator.open(), isTrue);
    expect(previousClosed, 1);
    expect(coordinator.sheet.detent, SteriaSheetDetent.medium);
    expect(coordinator.open(), isFalse);
    expect(coordinator.beginSelection(), isTrue);
    expect(coordinator.beginSelection(), isFalse);
    coordinator.settledClosed();
    expect(coordinator.active, isTrue);
    coordinator.dismiss();
    expect(coordinator.active, isTrue);
    expect(coordinator.open(), isFalse);
    coordinator.settledClosed();
    expect(coordinator.active, isFalse);
    coordinator.unregisterMapPreview(close);
    expect(coordinator.open(), isTrue);
    expect(previousClosed, 1);
    coordinator.dismiss();
    expect(coordinator.beginSelection(), isFalse);
    coordinator.settledClosed();
    coordinator.dispose();
  });

  for (final (glass, dark, reduced) in [(true,false,false),(true,true,true),(false,false,false),(false,true,true)]) {
    testWidgets('new three positions and Escape, glass=$glass dark=$dark reduced=$reduced', (tester) async {
      final controller=SteriaSheetController();
      addTearDown(controller.dispose);
      final settled=<SteriaSheetDetent>[];
      var dismissed=0;
      await fixture.mount(tester, glass:glass,dark:dark,reduced:reduced,
        child: SteriaSheetHost(
          controller:controller, maxHeight:geometry.available,layout:geometry,
          onSettled:settled.add,onDismissed:()=>dismissed++,
          builder:(context,scroll)=>ListView(controller:scroll, children:[
            const Text('Content'),for(var i=0;i<4;i++)Text('Row $i')
          ]),
        ));
      await tester.pumpAndSettle();
      settled.clear();
      controller.showCompact();
      await tester.pumpAndSettle();
      expect(controller.detent,SteriaSheetDetent.compact);
      settled.clear();
      controller.showMedium();
      await tester.pumpAndSettle();
      expect(controller.detent,SteriaSheetDetent.medium);
      expect(controller.heightFraction,closeTo(geometry.fraction(SteriaSheetDetent.medium),.001));
      fixture.expectNoCross();
      final handle=find.byKey(fixture.detentKey);
      await tester.tap(handle); await tester.pumpAndSettle();
      expect(controller.detent,SteriaSheetDetent.full);
      await tester.tap(handle); await tester.pumpAndSettle();
      expect(controller.detent,SteriaSheetDetent.compact);
      await tester.tap(handle); await tester.pumpAndSettle();
      expect(controller.detent,SteriaSheetDetent.medium);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape); await tester.pumpAndSettle();
      expect(controller.detent,SteriaSheetDetent.closed);
      expect(dismissed,1);
      expect(settled,[SteriaSheetDetent.medium,SteriaSheetDetent.full,
        SteriaSheetDetent.compact,SteriaSheetDetent.medium,SteriaSheetDetent.closed]);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(),isNull);
    });
  }
}
