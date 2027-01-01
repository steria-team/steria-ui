import 'dart:convert';
import 'dart:async';
import 'package:steriaf/api/owner_http.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/ui/widgets/house_picture_switch.dart';
import 'package:steriaf/ui/widgets/map_building_cover.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/map_building_preview.dart';
import 'package:steriaf/ui/widgets/map_building_read.dart';
import 'package:steriaf/ui/widgets/map_building_sheet.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/bloc/map/city_features.dart';

MapBuildingReadSnapshot snap(HouseData house,MapBuildingReadStatus status)=>
  MapBuildingReadSnapshot(seed:house,status:status);

void main(){
  test('year states, exact address fallback and strict canonical projection',(){
    const empty=HouseData(name:'',address:'Улица, 7');
    final waiting=MapBuildingPreviewData.from(snap(empty,MapBuildingReadStatus.waiting),null);
    expect(waiting.title,'Улица, 7'); expect(waiting.yearText,isNull);
    expect(MapBuildingPreviewData.from(snap(empty,MapBuildingReadStatus.failed),null).yearText,'Год не загрузился');
    expect(MapBuildingPreviewData.from(snap(empty,MapBuildingReadStatus.ready),null).yearText,'Год неизвестен');
    const known=HouseData(name:'Дом',address:'Улица, 7',year:'1902–1904',style:'Модерн',architect:'А. Тестов');
    final good=MapBuildingPreviewData.from(snap(known,MapBuildingReadStatus.ready),null);
    expect(good.yearText,'1902–1904');
    expect(good.rows.map((fact)=>fact.field),['address','style','architect']);
    const ai=HouseData(name:'Дом',address:'Улица, 7',year:'1972',
      hasCanonicalFacts:true,buildingFacts:{'years':BuildingFact(value:'1972',confidence:BuildingFactConfidence.aiFound)});
    expect(MapBuildingPreviewData.from(snap(ai,MapBuildingReadStatus.ready),ResearchAccuracy.expanded).yearText,'1972');
    expect(MapBuildingPreviewData.from(snap(ai,MapBuildingReadStatus.ready),ResearchAccuracy.strict).yearText,'Год скрыт точностью');
    const conflict=HouseData(name:'Дом',address:'Улица, 7',year:'1902',
      hasCanonicalFacts:true,buildingFacts:{'years':BuildingFact(value:'1902',confidence:BuildingFactConfidence.conflict,conflict:true)});
    expect(MapBuildingPreviewData.from(snap(conflict,MapBuildingReadStatus.ready),ResearchAccuracy.expanded).yearText,'Год: разночтения');
  });

  test('source-reported historical year is hidden in strict map preview but identity is stable',(){
    const house=HouseData(name:'Дом',address:'Улица, 7',year:'1877',legacyId:'46c21a0ced64be76',
      hasCanonicalFacts:true,buildingFacts:{
        'name':BuildingFact(value:'Дом',confidence:BuildingFactConfidence.mapDerived),
        'address':BuildingFact(value:'Улица, 7',confidence:BuildingFactConfidence.mapDerived),
        'years':BuildingFact(value:'1877',confidence:BuildingFactConfidence.sourceReported)});
    final open=MapBuildingPreviewData.from(snap(house,MapBuildingReadStatus.ready),ResearchAccuracy.expanded);
    final strict=MapBuildingPreviewData.from(snap(house,MapBuildingReadStatus.ready),ResearchAccuracy.strict);
    expect(open.yearText,'1877');expect(strict.yearText,'Год скрыт точностью');
    expect(strict.title,'Дом');expect(strict.house.address,house.address);expect(strict.house.legacyId,house.legacyId);
  });

  test('the summary names the style, its doubt and the address once', () {
    String summary(HouseData house) => MapBuildingPreviewData.from(snap(house, MapBuildingReadStatus.ready), null).summary;
    expect(summary(const HouseData(name: 'Дом', address: 'Улица, 7', style: 'Модерн')), 'Модерн · Улица, 7');
    expect(summary(const HouseData(name: '', address: 'Улица, 7')), isEmpty, reason: 'The address is already the title');
    expect(summary(const HouseData(name: 'Дом', address: 'Улица, 7', style: 'Модерн', hasCanonicalFacts: true,
      buildingFacts: {'style': BuildingFact(value: 'Модерн', confidence: BuildingFactConfidence.aiFound)})),
      'Модерн (найдено ИИ) · Улица, 7');
    expect(summary(const HouseData(name: 'Дом', address: 'Улица, 7', style: 'Модерн',
      researchFacts: {'style': ResearchFact(aiFound: true, value: 'Модерн')})), 'Модерн (найдено ИИ) · Улица, 7');
    expect(summary(const HouseData(name: 'Дом', address: 'Улица, 7', style: 'Модерн', hasCanonicalFacts: true,
      buildingFacts: {'style': BuildingFact(value: 'Модерн', confidence: BuildingFactConfidence.conflict, conflict: true)})),
      contains('(разночтения)'));
  });

  Future<void> show(WidgetTester tester, Widget Function(BuildContext) child, {double width = 390, double scale = 1}) async {
    tester.view.physicalSize = Size(width, 844); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final city = CityCubit(); addTearDown(city.close);
    final account = AccountCubit(); addTearDown(account.close);
    await tester.pumpWidget(MultiBlocProvider(providers: [BlocProvider.value(value: city), BlocProvider.value(value: account)],
      child: MaterialApp(home: Builder(builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: Scaffold(body: Align(alignment: Alignment.topLeft, child: Builder(builder: child))))))));
  }

  testWidgets('short: name, year, cross; a tap opens the card, no picture, late year', (tester) async {
    final semantics = tester.ensureSemantics();
    final snapshot = ValueNotifier(snap(const HouseData(name: 'Дом без сведений', address: 'Улица, 7'),
      MapBuildingReadStatus.waiting));
    addTearDown(snapshot.dispose);
    var opened = 0, closed = 0;
    await show(tester, (_) => ValueListenableBuilder(valueListenable: snapshot,
      builder: (_, value, _) => MapBuildingShort(snapshot: value, onOpen: () => opened++, onClose: () => closed++)));
    await tester.pump(const Duration(milliseconds: 201));
    expect(find.bySemanticsLabel('Читаю год постройки'), findsOneWidget);
    snapshot.value = snap(const HouseData(name: 'Дом', address: 'Улица, 7', year: '1912', style: 'Модерн'), MapBuildingReadStatus.ready);
    await tester.pump();
    expect(find.text('1912'), findsOneWidget);
    expect(find.textContaining('Модерн'), findsNothing);
    expect(find.byType(HousePicture), findsNothing);
    expect(find.byType(MapBuildingCover), findsNothing);
    await tester.tap(find.text('Дом')); expect(opened, 1);
    final close = find.byKey(const ValueKey('map-building-short-close'));
    expect(tester.getSize(close).shortestSide, greaterThanOrEqualTo(44));
    await tester.tap(close); expect(closed, 1); expect(opened, 1);
    semantics.dispose();
  });

  Widget card(BuildContext context, MapBuildingReadSnapshot snapshot, {MapBuildingDrawings? drawings, ScrollController? scroll,
      double progress = 0, double width = 362, VoidCallback? open, close, draw, retry}) {
    final height = MapBuildingCard.heightFor(context, width);
    return SizedBox(width: progress == 1 ? 390 : width, height: progress == 1 ? 844 : height, child: MapBuildingCard(snapshot: snapshot,
      drawings: drawings!, mediaSnapshot:snapshot, progress: AlwaysStoppedAnimation(progress), height: height, scroll: scroll!, full: progress == 1,
      onOpen: open ?? () {}, onClose: close ?? () {}, onBack: () {}, onDraw: draw ?? () {}, retry: retry ?? () {}));
  }

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.0), (320.0, 1.5)]) {
    testWidgets('card at $width and text $scale: a long name is whole, below the grip and the picture', (tester) async {
      final drawings = MapBuildingDrawings(), scroll = ScrollController();
      addTearDown(drawings.dispose); addTearDown(scroll.dispose);
      await show(tester, width: width, scale: scale, (context) => card(context, snap(const HouseData(
        name: 'Здание трансформаторной подстанции', address: 'Большая Конюшенная улица, 27', year: '1912–1914', style: 'Модерн'),
        MapBuildingReadStatus.ready), drawings: drawings, scroll: scroll, width: width - 28));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final title = tester.getRect(find.byKey(const ValueKey('map-building-title')));
      final cover = tester.getRect(find.byType(MapBuildingCover));
      expect(title.top, greaterThanOrEqualTo(cover.bottom));
      expect(cover.height, greaterThan(90));
      final year = tester.getRect(find.byKey(const ValueKey('map-building-year')));
      expect(year.top, greaterThanOrEqualTo(title.bottom));
      if (scale == 1) expect(tester.getRect(find.byKey(const ValueKey('map-building-summary'))).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(MapBuildingCard)).bottom));
      expect(find.text('Маршрут'), findsNothing);
      expect(find.text('Поделиться'), findsNothing);
    });
  }

  testWidgets('no picture: one «Нарисовать» in its place, a cross, uncertain words, retry', (tester) async {
    final semantics = tester.ensureSemantics();
    final drawings = MapBuildingDrawings(), scroll = ScrollController();
    addTearDown(drawings.dispose); addTearDown(scroll.dispose);
    final snapshot = ValueNotifier(snap(const HouseData(name: 'Точный дом', address: 'Улица, 1', year: '1972',
      legacyId: '46c21a0ced64be76', illustration: '/v1/illustration/46c21a0ced64be76', lat: 59.93, lon: 30.3,
      hasCanonicalFacts: true, buildingFacts: {
        'name': BuildingFact(value: 'Точный дом', confidence: BuildingFactConfidence.aiFound),
        'years': BuildingFact(value: '1972', confidence: BuildingFactConfidence.aiFound)}), MapBuildingReadStatus.ready));
    addTearDown(snapshot.dispose);
    var opened = 0, closed = 0, draws = 0, retries = 0;
    final calls = <http.Request>[];
    await http.runWithClient(() async {
      await show(tester, (context) => ValueListenableBuilder(valueListenable: snapshot, builder: (context, value, _) =>
        card(context, value, drawings: drawings, scroll: scroll, open: () => opened++, close: () => closed++,
          draw: () => draws++, retry: () => retries++)));
      await tester.pump(); await tester.pump();
      expect(calls, isEmpty, reason: 'Nothing is read before the card has settled');
      expect(find.text('Фото пока нет'), findsNothing, reason: 'Not known yet');
      drawings.watch(true); await tester.pumpAndSettle();
      expect(calls.map((r) => r.method), ['GET']);
      expect(find.text('Фото пока нет'), findsOneWidget);
      expect(find.text('Найдено ИИ · не проверено'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('map-building-draw')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('draw-building-from-card'))); expect(draws, 1); expect(opened, 0);
      await tester.tap(find.byKey(const ValueKey('map-building-close'))); expect(closed, 1);
      await tester.tapAt(tester.getTopLeft(find.byType(MapBuildingCover)) + const Offset(40, 60)); expect(opened, 1);
      await tester.tap(find.byKey(const ValueKey('map-building-title'))); expect(opened, 2);
      snapshot.value = snap(const HouseData(name: 'Точный дом', address: 'Улица, 1'), MapBuildingReadStatus.failed);
      await tester.pumpAndSettle();
      expect(find.text('Год не загрузился'), findsOneWidget);
      await tester.tap(find.text('Повторить')); expect(retries, 1);
      expect(calls.every((r) => r.method == 'GET'), isTrue);
    }, () => MockClient((r) async { calls.add(r); return http.Response('', 204); }));
    semantics.dispose();
  });

  testWidgets('ready drawings are labelled and paged; a running one is polled by GET only while the card is watched', (tester) async {
    final drawings = MapBuildingDrawings(), scroll = ScrollController();
    addTearDown(scroll.dispose);
    const house = HouseData(name: 'Дом', address: 'Улица, 1', legacyId: '46c21a0ced64be76',
      illustration: '/v1/illustration/a', illustrationBeta: '/v1/illustration/a/beta', lat: 59.93, lon: 30.3);
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');
    final calls = <http.Request>[]; var beta = false; var draws = 0;
    await http.runWithClient(() async {
      await show(tester, (context) => card(context, snap(house, MapBuildingReadStatus.ready), drawings: drawings,
        scroll: scroll, draw: () => draws++));
      await tester.pump(); drawings.watch(true); await tester.pump(); await tester.pump();
      expect(drawings.ready.keys, [PictureChoice.classic]); expect(drawings.running, isTrue);
      expect(find.text('Создано ИИ · примерный вид'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('map-building-draw'))); expect(draws, 1);
      final before = calls.length;
      drawings.watch(false); await tester.pump(const Duration(seconds: 20)); expect(calls, hasLength(before));
      beta = true; drawings.watch(true); await tester.pump(); await tester.pump();
      expect(drawings.ready, hasLength(2)); expect(drawings.running, isFalse);
      await tester.pumpAndSettle();
      await tester.drag(find.byKey(const ValueKey('map-building-drawings')), const Offset(-300, 0)); await tester.pumpAndSettle();
      expect(find.text('Создано ИИ Бета · примерный вид'), findsOneWidget);
      final settled = calls.length; await tester.pump(const Duration(seconds: 20)); expect(calls, hasLength(settled));
      expect(calls.every((r) => r.method == 'GET'), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((r) async { calls.add(r);
      if (r.url.path.endsWith('/beta') && !beta) return http.Response('{"status":"drawing","stage":"painting"}', 202);
      return http.Response.bytes(png, 200); }));
    drawings.dispose();
  });

  testWidgets('guest stored drawing cover has no drawing action or stale polling, revocation discards late bytes',(tester)async{
    final policy=OwnerAccessTransport(origin:Uri.parse(HouseRepository.baseUrl),currentSession:()=>'guest-test',onDenied:(){});
    OwnerAccessTransport.active=policy;addTearDown(()=>OwnerAccessTransport.active=null);
    expect(policy.confirmGuest('guest-test'),isTrue);
    final drawings=MapBuildingDrawings(pause:const Duration(milliseconds:100)),scroll=ScrollController();
    addTearDown(drawings.dispose);addTearDown(scroll.dispose);
    const house=HouseData(name:'Exact house',address:'Address 1',legacyId:'46c21a0ced64be76',
      illustration:'/v1/illustration/46c21a0ced64be76',illustrationBeta:'/v1/illustration/46c21a0ced64be76/beta');
    final png=base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');
    final calls=<http.Request>[];
    final late=Completer<http.Response>();
    await http.runWithClient(()async{
      await show(tester,(context)=>card(context,snap(house,MapBuildingReadStatus.ready),drawings:drawings,scroll:scroll,
        draw:()=>fail('guest drawing action')));
      await tester.pump();drawings.watch(true);await tester.pump();await tester.pump();
      expect(drawings.ready.keys,[PictureChoice.classic]);expect(drawings.running,isFalse);
      expect(find.byKey(const ValueKey('map-building-draw')),findsNothing);
      expect(find.text('Нарисовать'),findsNothing);expect(find.text('Промпт'),findsNothing);
      final before=calls.length;await tester.pump(const Duration(seconds:3));expect(calls,hasLength(before));
      drawings.offer({PictureChoice.classic:'/v1/illustration/46c21a0ced64be76?v=2'});
      await tester.pump();expect(drawings.ready,isEmpty);
      policy.revoke();late.complete(http.Response.bytes(png,200));await tester.pump();await tester.pump();
      expect(drawings.ready,isEmpty);expect(calls.every((r)=>r.method=='GET'&&r.headers['authorization']=='Bearer guest-test'),isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },()=>MockClient((r)async{
      calls.add(r);
      if(r.url.hasQuery)return late.future;
      if(r.url.path.endsWith('/beta'))return http.Response('{"status":"drawing","stage":"painting"}',202);
      return http.Response.bytes(png,200);
    }));
  });

  testWidgets('medium drawing status polling stops throughout a held physical movement',(tester)async{
    final session=MapBuildingSheetSession(read:(city,id)async=>FeatureDetail({'city':city,'id':id,'status':'known'}),
      onClose:(){},onChoose:(_,{required internal}){},onRestore:(_){},onPartialSettled:(){});
    addTearDown(session.dispose);
    final calls=<http.Request>[];
    await http.runWithClient(()async{
      session.select(const HouseData(name:'Exact',address:'Address',legacyId:'46c21a0ced64be76'));
      session.current!.drawings.offer({PictureChoice.classic:'/v1/illustration/46c21a0ced64be76'});
      session.settled(SteriaSheetDetent.medium);await tester.pump();await tester.pump();
      expect(calls,hasLength(1));expect(session.current!.mediaSettled,isTrue);
      session.moving();expect(session.current!.mediaSettled,isFalse);
      await tester.pump(const Duration(seconds:7));expect(calls,hasLength(1));
      session.settled(SteriaSheetDetent.medium);await tester.pump();await tester.pump();
      expect(calls,hasLength(2));expect(calls.every((r)=>r.method=='GET'),isTrue);
      session.forceClose();await tester.pump();
    },()=>MockClient((r)async{calls.add(r);return http.Response('{"status":"drawing","stage":"painting"}',202);}));
  });

  testWidgets('late photo is not mounted before physical media admission',(tester)async{
    final drawings=MapBuildingDrawings(),scroll=ScrollController();
    addTearDown(drawings.dispose);addTearDown(scroll.dispose);
    final photo=HousePhoto.fromJson({'url':'https://example.org/photo.jpg','page':'https://commons.wikimedia.org/wiki/File:A.jpg','author':'A','license':'CC0'});
    final late=snap(HouseData(name:'Exact',address:'Address',photo:photo,legacyId:'46c21a0ced64be76'),MapBuildingReadStatus.ready);
    final admitted=ValueNotifier(false);addTearDown(admitted.dispose);
    final calls=<http.Request>[];
    await http.runWithClient(()async{
      await show(tester,(context)=>ValueListenableBuilder(valueListenable:admitted,builder:(context,ready,_)=>SizedBox(width:362,height:MapBuildingCard.heightFor(context,362),
        child:MapBuildingCard(snapshot:late,mediaSnapshot:ready?late:null,drawings:drawings,progress:const AlwaysStoppedAnimation(0),height:MapBuildingCard.heightFor(context,362),
          scroll:scroll,full:false,onOpen:(){},onClose:(){},onBack:(){},onDraw:(){},retry:(){}))));
      await tester.pump();expect(find.byType(HouseImage,skipOffstage:false),findsNothing);
      expect(calls,isEmpty);expect(find.text('Exact'),findsWidgets);
      admitted.value=true;await tester.pump();expect(find.byType(HouseImage),findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },()=>MockClient((r)async{calls.add(r);return http.Response('',404);}));
  });

  testWidgets('a photo: pencil and cross over it, and no reading of drawings', (tester) async {
    final drawings = MapBuildingDrawings(), scroll = ScrollController();
    addTearDown(drawings.dispose); addTearDown(scroll.dispose);
    final calls = <http.Request>[];
    await http.runWithClient(() async {
      await show(tester, (context) => card(context, snap(HouseData(name: 'Дом', address: 'Улица, 1',
        legacyId: '46c21a0ced64be76', illustration: '/v1/illustration/a', lat: 59.93, lon: 30.3,
        photo: HousePhoto.fromJson({'url': 'https://example.com/a.jpg', 'page': 'https://commons.wikimedia.org/wiki/File:A.jpg', 'author': 'A', 'license': 'CC0'})), MapBuildingReadStatus.ready), drawings: drawings, scroll: scroll));
      await tester.pump(); drawings.watch(true); await tester.pump();
      expect(find.byKey(const ValueKey('map-building-draw')), findsOneWidget);
      expect(find.byKey(const ValueKey('map-building-close')), findsOneWidget);
      expect(find.text('Фото пока нет'), findsNothing);
      expect(calls.where((r) => r.url.path.contains('illustration')), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((r) async { calls.add(r); return http.Response('', 404); }));
  });
}
