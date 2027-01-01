import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/widgets/city_controls.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';
import 'package:steriaf/ui/widgets/city_sheet_shell.dart';
import 'steria_sheet_test.dart' as fixture;
import 'metropolises_test.dart' as data;
import 'launch.dart';

const geometry = SteriaSheetLayout(available: 760, compactHeight: 80,
  mediumHeight: 400, compactBottom: 90);
void main() {
  test('one shared city guard until close settles, selection single-flight', () {
    final coordinator=CitySheetCoordinator();
    var previousClosed=0;
    void close() => previousClosed++;
    coordinator.registerMapPreview(close);
    expect(coordinator.beginSelection(), isFalse);
    expect(coordinator.open(openerBounds: const Rect.fromLTWH(10,10,44,44)), isTrue);
    coordinator.outsideTap(const Offset(20,20));
    expect(previousClosed, 1);
    expect(coordinator.sheet.detent, SteriaSheetDetent.medium);
    expect(coordinator.open(), isFalse);
    expect(coordinator.beginSelection(), isTrue);
    expect(coordinator.beginSelection(), isFalse);
    coordinator.settledClosed();
    expect(coordinator.active, isTrue);
    coordinator.outsideTap(const Offset(80,80));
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
          footer: const Text('Pinned footer'),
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
      if (reduced) {
        await tester.drag(find.text('Content'), const Offset(0,-360));
      } else {
        await tester.tap(handle);
      }
      await tester.pumpAndSettle();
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

  for (final (design,width,large) in [('glass',900.0,false),('classic',900.0,false),('glass',640.0,false),('classic',640.0,false),('glass',390.0,false),('classic',390.0,false),('glass',320.0,true),('classic',320.0,true)]) {
    testWidgets('city content and shared accuracy $design $width', (tester) async {
      final listed = {'cities': [
        for (final raw in data.catalog(metro:false)['cities'] as List)
          {...Map<String,dynamic>.from(raw as Map), 'building_research_enabled':true},
      ]};
      SharedPreferences.setMockInitialValues({
        'appearance.design':design, 'appearance.animations':false,
        'location.cities':jsonEncode(listed), 'location.city':'spb',
      });
      if (large) {
        tester.platformDispatcher.textScaleFactorTestValue=1.5;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      tester.view.padding = const FakeViewPadding(top: 28);
      final requests=<http.Request>[];
      await http.runWithClient(() async {
        await launch(tester,width:width);
        final opener=find.byKey(const ValueKey('city-selector'));
        final cubit=tester.element(opener).read<CityCubit>();
        await tester.tap(opener); await tester.pumpAndSettle();
        final sheet=find.byKey(const ValueKey('city-picker-sheet'));
        Finder inside(Finder f)=>find.descendant(of:sheet,matching:f);
        expect(find.byKey(const ValueKey('city-sheet-host')),findsOneWidget);
        expect(inside(find.text('Город')),findsOneWidget);
        if(!large) expect(tester.getSize(find.byKey(const ValueKey('city-row-spb'))).height,greaterThanOrEqualTo(48));
        final strict=inside(find.text('Строгая'));
        expect(strict,findsOneWidget);
        // Ahem has wider labels than the browser font. Narrow layouts use
        // complete rows only when the sum of the actual segment widths cannot fit.
        if (width <= 390 && cityAccuracyNeedsRows(tester.element(strict), width-48)) {
          expect(find.byKey(const ValueKey('city-accuracy-balanced')),findsOneWidget);
        }
        await tester.tap(strict); await tester.pumpAndSettle();
        expect(cubit.accuracy,ResearchAccuracy.strict);
        if (inside(find.text(cityAccuracyExplanation(ResearchAccuracy.strict))).evaluate().isEmpty) {
          await tester.sendEventToBinding(PointerScrollEvent(
            position: tester.getCenter(sheet), scrollDelta: const Offset(0, 240)));
          await tester.pumpAndSettle();
        }
        expect(inside(find.text(cityAccuracyExplanation(ResearchAccuracy.strict))),findsOneWidget);
        expect(tester.widget<SteriaSheetHost>(find.byKey(const ValueKey('city-sheet-host'))).controller.detent,
          SteriaSheetDetent.medium);
        final handle=find.byKey(fixture.detentKey);
        await tester.tap(handle); await tester.pumpAndSettle();
        expect(inside(find.text('Что значит точность')),findsOneWidget);
        expect(inside(find.byKey(const ValueKey('city-list-card'))),findsOneWidget);
        expect(inside(find.byKey(const ValueKey('city-accuracy-explanation-card'))),findsOneWidget);
        // At 320pt enlarged text, the lazy city list is below the medium
        // viewport. Measure its real target in the full detent.
        expect(tester.getSize(find.byKey(const ValueKey('city-row-spb'))).height,greaterThanOrEqualTo(48));
        final coverageCard=inside(find.byKey(const ValueKey('city-coverage-card')));
        if(coverageCard.evaluate().isEmpty) {
          await tester.scrollUntilVisible(coverageCard, 250, scrollable: inside(find.byType(Scrollable)).first);
          await tester.pumpAndSettle();
        }
        expect(coverageCard,findsOneWidget);
        expect(inside(find.text('Дополнительная информация')),findsOneWidget);
        // Full sheet still permits explicit dismissal in the top safe area.
        await tester.tapAt(const Offset(5, 5)); await tester.pumpAndSettle();
        expect(sheet,findsNothing);
        await tester.tap(opener); await tester.pumpAndSettle();
        await tester.tap(handle); await tester.pumpAndSettle();
        await tester.tap(handle); await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('city-compact-spb')),findsOneWidget);
        expect(tester.getSize(find.byKey(const ValueKey('city-compact-spb'))).height,greaterThanOrEqualTo(44));
        expect(find.byKey(const ValueKey('city-compact-samui')),findsOneWidget);
        expect(inside(find.text('Город')),findsNothing);
        expect(inside(find.text('Точность поиска сведений')),findsNothing);
        await tester.tap(find.byKey(const ValueKey('city-compact-spb')));
        await tester.pumpAndSettle();
        expect(sheet,findsNothing);
        expect(cubit.state.id,'spb');
        if (!large) {
          await tester.tap(opener); await tester.pumpAndSettle();
          await tester.tapAt(const Offset(5, 5)); await tester.pumpAndSettle();
          expect(sheet,findsNothing);
          await tester.tap(opener); await tester.pumpAndSettle();
          await tester.binding.handlePopRoute(); await tester.pumpAndSettle();
          expect(sheet,findsNothing);
          await tester.tap(opener); await tester.pumpAndSettle();
          await cubit.setEnabled(false); await tester.pumpAndSettle();
          expect(sheet,findsNothing);
        }
        expect(requests.every((r)=>r.method=='GET'),isTrue);
        expect(tester.takeException(),isNull);
      },()=>MockClient((r)async{
        requests.add(r);
        if(r.url.path=='/v1/cities')return data.jsonResponse(listed);
        if(r.url.path=='/v1/city/houses')return data.jsonResponse({'houses':[],'total':0});
        return http.Response('',404);
      }));
    });
  }

  // Test font metrics use Ahem, which is wider than the release renderer's
  // real Russian font. Exercise wide segmented rendering independently of
  // the shell's 640pt visual maximum; stock Chromium verifies actual 640pt.
  for (final glass in [true,false]) {
    testWidgets('wide accuracy control complete segment labels glass=$glass', (tester) async {
      final listed = {'cities': [
        for (final raw in data.catalog(metro:false)['cities'] as List)
          {...Map<String,dynamic>.from(raw as Map), 'building_research_enabled':true},
      ]};
      SharedPreferences.setMockInitialValues({
        'location.cities':jsonEncode(listed), 'location.city':'spb',
      });
      final cubit=await CityCubit.load();
      final controller=SteriaSheetController()..showMedium();
      final scroll=ScrollController();
      addTearDown(cubit.close);
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      tester.view.physicalSize=const Size(1200,844);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: glass ? glassThemeData(Brightness.light) : ThemeData.light(),
        home: Scaffold(body: CitySheetContent(controller:controller,layout:geometry,
          cities:cubit.cities,cubit:cubit,scroll:scroll,onChoose:(_){})),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('city-accuracy-strict')),findsNothing);
      expect(find.text('Сбалансированная'),findsOneWidget);
      await tester.tap(find.text('Строгая'));
      await tester.pumpAndSettle();
      expect(cubit.accuracy,ResearchAccuracy.strict);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  test('sheet primary labels exceed 4.5:1 even over black/white extreme map backgrounds',(){
    double contrast(Color a,Color b){
      final x=a.computeLuminance(),y=b.computeLuminance();
      return (x>y?x+.05:y+.05)/(x>y?y+.05:x+.05);
    }
    for(final brightness in [Brightness.light,Brightness.dark]){
      final theme=glassThemeData(brightness);
      final colors=theme.extension<GlassColors>()!;
      for(final backdrop in [Colors.black,Colors.white]){
        final surface=Color.alphaBlend(colors.glass.withValues(alpha:.78),backdrop);
        final inner=Color.alphaBlend(theme.colorScheme.surfaceContainerHighest.withValues(alpha:.65),surface);
        expect(contrast(colors.label,surface),greaterThanOrEqualTo(4.5));
        expect(contrast(colors.label,inner),greaterThanOrEqualTo(4.5));
      }
    }
  });
  testWidgets('one constant glass blur in partial, none at high contrast or full', (tester) async {
    final controller=SteriaSheetController();
    addTearDown(controller.dispose);
    await fixture.mount(tester,glass:true,dark:false,reduced:false,
      child:SteriaSheetHost(controller:controller,maxHeight:geometry.available,layout:geometry,
        builder:(_,c)=>ListView(controller:c,children:const [Text('Содержание')])));
    controller.showMedium();await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter),findsOneWidget);
    tester.platformDispatcher.accessibilityFeaturesTestValue=const FakeAccessibilityFeatures(highContrast:true);
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter),findsNothing);
    tester.platformDispatcher.accessibilityFeaturesTestValue=const FakeAccessibilityFeatures();
    controller.showFull();await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter),findsNothing);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
