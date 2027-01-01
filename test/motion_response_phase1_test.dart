import 'package:flutter/rendering.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:steriaf/ui/widgets/steria_motion.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'launch.dart';
import 'metropolises_test.dart' as fixture;

const _pressed = ValueKey('steria-pressed-highlight');
void main() {
  for (final dark in [false,true]) for (final reduced in [false,true]) {
    testWidgets('raw short taps visible without delaying the action; cancel/keyboard/disabled dark=$dark reduced=$reduced', (tester) async {
      tester.view.physicalSize=const Size(320,844); tester.view.devicePixelRatio=1;
      addTearDown(tester.view.reset);
      var actions=0;
      final key=const ValueKey('target');
      await tester.pumpWidget(MaterialApp(theme:glassThemeData(dark?Brightness.dark:Brightness.light),home:Scaffold(body:MediaQuery(
        data: const MediaQueryData(size:Size(320,844),textScaler: TextScaler.linear(1.65)).copyWith(disableAnimations:reduced),
        child:ListView(children:[
          SteriaPressable(key:key,label:'Проверить',onTap:()=>actions++,child:const Text('Проверить')),
          SteriaPressable(label:'Недоступно',disabledReason:'Сначала подтвердите доступ',onTap:null,child:const Text('Недоступно')),
          TextButton(onPressed:()=>actions++,child:const Text('Обычная кнопка')),
          for(var i=0;i<30;i++) const SizedBox(height:80,child:Text('Строка')),
        ]),
      ))));
      final button=find.byKey(key);
      expect(tester.getSize(button).height,greaterThanOrEqualTo(44));
      for(var i=0;i<20;i++) {
        final gesture=await tester.startGesture(tester.getCenter(button));
        await gesture.up();
        expect(actions,i+1,reason:'Callback is not delayed to minimum visual time');
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.descendant(of:button,matching:find.byKey(_pressed)),findsOneWidget);
      }
      await tester.pump(const Duration(milliseconds: 300)); await tester.pumpAndSettle();
      expect(find.byKey(_pressed),findsNothing);
      final drag=await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      expect(find.byKey(_pressed),findsOneWidget);
      await drag.moveBy(const Offset(0,80)); await tester.pump(); await drag.up(); await tester.pumpAndSettle();
      expect(actions,20); expect(find.byKey(_pressed),findsNothing);
      final cancelled=await tester.startGesture(tester.getCenter(button));
      await tester.pump(); await cancelled.cancel(); await tester.pumpAndSettle();
      expect(actions,20);
      // Semantics exposes a real action, and keyboard activation is independent of touch cancellation.
      final semantics = tester.ensureSemantics();
      expect(find.text('Сначала подтвердите доступ'),findsOneWidget);
      await tester.tap(find.text('Недоступно')); await tester.pumpAndSettle(); expect(actions,20);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab); await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter); await tester.pumpAndSettle();
      expect(actions,21);
      final ordinary=find.widgetWithText(TextButton,'Обычная кнопка');
      final tap=await tester.startGesture(tester.getCenter(ordinary)); await tap.up();
      expect(actions,22); await tester.pump(const Duration(milliseconds:16));
      expect(find.descendant(of:ordinary,matching:find.byKey(_pressed)),findsOneWidget);
      await tester.pump(const Duration(milliseconds:300)); await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame,isFalse);
      expect(tester.takeException(),isNull);
      semantics.dispose();
    });
  }
  test('shared edge resistance and velocity choose the physical rest target', () {
    expect(SteriaMotion.rubberBand(1.3,2), closeTo(1.3,.0001));
    expect(SteriaMotion.rubberBand(-1,2), inInclusiveRange(-.28,0));
    expect(SteriaMotion.rubberBand(3,2),inInclusiveRange(2,2.28));
    expect(SteriaMotion.tabDestination(.35,5,3),1);
    expect(SteriaMotion.tabDestination(1.35,5,3),2);
    expect(SteriaMotion.tabDestination(1.1,-5,3),0);
    expect(SteriaMotion.tabDestination(2,100,3),2);
  });
  testWidgets('tab pill can be caught, dragged relatively, cancelled and reselected', (tester) async {
    int index=0; final calls=<int>[];
    await tester.pumpWidget(BlocProvider(
      create: (_) => AppearanceCubit(),
      child: MaterialApp(
        theme: glassThemeData(Brightness.light),
        home: Scaffold(body: GlassBackground(child: Center(child: SizedBox(width:300,
          child: StatefulBuilder(builder:(context,setState)=>GlassTabBar(
            tabs:const [GlassTab(Icons.search,Icons.search,'Поиск'),
              GlassTab(Icons.map,Icons.map,'Карта'),GlassTab(Icons.settings,Icons.settings,'Настройки')],
            index:index,onChanged:(value){calls.add(value);setState(()=>index=value);},
          )),
        )))),
      ),
    ));
    final backdrop = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('glass-static-backdrop')));
    final initialPaints = backdrop.debugAsymmetricPaintCount + backdrop.debugSymmetricPaintCount;
    final bar=find.byType(GlassTabBar); final pill=find.byKey(const ValueKey('glass-tab-selection'));
    // Real tap commits immediately, then the indicator animates. Catch mid-flight.
    await tester.tap(find.text('Настройки')); expect(calls,[2]);
    await tester.pump(); // Start the ticker before advancing to a genuine mid-flight frame.
    await tester.pump(const Duration(milliseconds:70));
    final before=tester.getRect(pill).center.dx;
    final barRect=tester.getRect(bar);
    expect(before,inExclusiveRange(barRect.left+barRect.width/6,barRect.right-barRect.width/6));
    final catchGesture=await tester.startGesture(tester.getRect(bar).center);
    await tester.pump(const Duration(milliseconds:60));
    expect(tester.getRect(pill).center.dx,closeTo(before,2));
    await catchGesture.moveBy(const Offset(-55,0)); await tester.pump();
    expect(tester.getRect(pill).center.dx,lessThan(before));
    await catchGesture.cancel(); await tester.pumpAndSettle(); expect(calls,[2]);
    await tester.tap(find.text('Настройки')); await tester.pumpAndSettle(); expect(calls,[2,2]);
    await tester.tap(find.text('Поиск')); await tester.pumpAndSettle();
    await tester.timedDrag(bar,const Offset(120,0),const Duration(milliseconds:300)); await tester.pumpAndSettle();
    expect(index,greaterThanOrEqualTo(1)); expect(tester.binding.hasScheduledFrame,isFalse);
    expect(backdrop.debugAsymmetricPaintCount + backdrop.debugSymmetricPaintCount, initialPaints, reason: 'Moving the pill never repaints the full-screen decorative backdrop');
  });
  for (final reduced in [false, true]) {
    testWidgets('Glass sticky header only builds during its real progress interval, reduced=$reduced', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: glassThemeData(Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Scaffold(body: GlassPage(title: 'Настройки', children: [
            for (var i = 0; i < 30; i++) SizedBox(height: 100, child: Text('Строка $i')),
          ])),
        ),
      ));
      await tester.pumpAndSettle();
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
      final header = find.byKey(const ValueKey('glass-page-sticky-header'));
      Future<void> position(double offset) async {
        scroll.position.jumpTo(offset);
        await tester.pumpAndSettle();
        expect(scroll.position.pixels, offset);
      }
      expect(header, findsNothing);
      await position(8);
      expect(header, findsNothing);
      await position(24);
      expect(header, findsOneWidget);
      final first = tester.widget(header);
      await position(40);
      expect(identical(tester.widget(header), first), isFalse);
      await position(60);
      final settled = tester.widget(header);
      for (final offset in [100.0, 200.0, 300.0, 120.0, 58.0]) {
        await position(offset);
        expect(identical(tester.widget(header), settled), isTrue,
          reason: 'No identical blur/decoration rebuild at the settled plateau');
      }
      await position(38);
      expect(identical(tester.widget(header), settled), isFalse);
      await position(12);
      expect(header, findsNothing);
      await position(0);
      expect(header, findsNothing);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }
  for(final design in ['glass','classic']) {
    testWidgets('$design reselect Search and Settings scrolls to top; same city map filter survives tab changes', (tester) async {
      SharedPreferences.setMockInitialValues({'appearance.design':design,'appearance.animations':false,'location.city':'msk','location.cities':json.encode(fixture.catalog())});
      final calls=<http.Request>[];
      await http.runWithClient(() async {
        await launch(tester,width:390,loadCities:true);
        final bar=design=='glass'?find.byType(GlassTabBar):find.byType(BottomNavigationBar);
        Finder tab(String text)=>find.descendant(of:bar,matching:find.text(text));
        await tester.pumpAndSettle();
        final searchScroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
        searchScroll.position.jumpTo(searchScroll.position.maxScrollExtent.clamp(0, 200).toDouble());
        await tester.pumpAndSettle();
        expect(searchScroll.position.pixels, greaterThan(0));
        await tester.tap(tab('Поиск')); await tester.pumpAndSettle();
        expect(searchScroll.position.pixels, 0);
        await tester.tap(tab('Карта')); await tester.pumpAndSettle();
        final controller=tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
        controller.move(const LatLng(55.7501,37.6201),18); await tester.pump(const Duration(milliseconds:350)); await tester.pumpAndSettle();
        final filter=find.byKey(const ValueKey('map-information-filter-withInfo'));
        await tester.ensureVisible(filter); await tester.tap(filter); await tester.pumpAndSettle();
        final center=controller.camera.center; final zoom=controller.camera.zoom;
        // The compact root fits on a tall phone; exercise reselect at a
        // viewport where it genuinely needs scrolling.
        tester.view.physicalSize = const Size(390, 580);
        await tester.pumpAndSettle();
        await tester.tap(tab('Настройки')); await tester.pumpAndSettle();
        final settingScroll=find.byType(Scrollable).last;
        final state=tester.state<ScrollableState>(settingScroll);
        state.position.jumpTo(state.position.maxScrollExtent.clamp(0,200).toDouble()); await tester.pumpAndSettle();
        expect(state.position.pixels,greaterThan(0));
        if (design == 'glass') {
          final header = find.byKey(const ValueKey('glass-page-sticky-header'));
          final settled = tester.widget(header);
          state.position.jumpTo(100); await tester.pumpAndSettle();
          expect(identical(tester.widget(header), settled), isTrue);
        }
        await tester.tap(tab('Настройки')); await tester.pumpAndSettle(); expect(state.position.pixels,0);
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        await tester.tap(tab('Карта')); await tester.pumpAndSettle();
        expect(find.descendant(of:filter,matching:find.text('Со сведениями')),findsOneWidget);
        expect((tester.widget<Container>(find.byKey(const ValueKey('map-information-filter-withInfo-appearance'))).decoration as BoxDecoration).border!.dimensions.resolve(TextDirection.ltr).left,2.0);
        final next=tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
        expect(next.camera.center,center); expect(next.camera.zoom,zoom);
        expect(calls.where((r)=>r.method!='GET'),isEmpty);
        expect(tester.takeException(),isNull);
      },()=>MockClient((r)async{
        calls.add(r);
        if (r.url.path == '/v1/city/houses') return fixture.jsonResponse({
          'houses': [for (var i = 0; i < 20; i++) {
            ...fixture.house('msk'), 'feature_id': 'msk-osm-way-${100000+i}',
            'r_name': 'Дом $i', 'r_adress': 'Адрес $i',
          }], 'total': 20,
        });
        if(r.url.path=='/v1/map/features') {
          final raw=fixture.polygon('msk'); final feature=(raw['features'] as List).single as Map;
          return fixture.jsonResponse({...raw,'features':[{
            ...feature,'properties':{...feature['properties'] as Map,'has_meaningful_info':true},
          }]});
        }
        return fixture.response(r);
      }));
    });
  }
}
