import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/map_building_preview.dart';
import 'package:steriaf/ui/widgets/map_building_read.dart';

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

  testWidgets('compact shows only title/year; static wait delayed; medium only known rows and one explicit draw chooser', (tester) async {
    final semantics=tester.ensureSemantics();
    final city=CityCubit();
    final scroll=ScrollController();
    addTearDown(city.close); addTearDown(scroll.dispose);
    final compact=ValueNotifier<bool>(true);
    final snapshot=ValueNotifier<MapBuildingReadSnapshot>(snap(
      const HouseData(name:'Дом без сведений',address:'Улица, 7'),MapBuildingReadStatus.waiting));
    addTearDown(compact.dispose); addTearDown(snapshot.dispose);
    var expanded=0,draws=0,retries=0;
    await tester.pumpWidget(BlocProvider.value(value:city,child:MaterialApp(home:Scaffold(
      body:ValueListenableBuilder<bool>(valueListenable:compact,builder:(_,short,child)=>
        ValueListenableBuilder<MapBuildingReadSnapshot>(valueListenable:snapshot,builder:(_,value,child)=>
          MapBuildingPreview(snapshot:value,compact:short,scroll:scroll,
            expand:()=>expanded++,retry:()=>retries++,requestDrawing:()=>draws++))),
    ))));
    expect(find.text('Дом без сведений'),findsOneWidget);
    expect(find.text('Нарисовать'),findsNothing);
    expect(find.text('Подробнее'),findsNothing);
    expect(find.byType(HousePicture),findsNothing);
    await tester.pump(const Duration(milliseconds:201));
    expect(find.bySemanticsLabel('Читаю год постройки'),findsOneWidget);
    snapshot.value=snap(const HouseData(name:'Точный дом',address:'Новая улица, 1',
      year:'1902–1904',style:'Модерн',legacyId:'46c21a0ced64be76',
      illustration:'/v1/illustration/46c21a0ced64be76',lat:59.93,lon:30.30),MapBuildingReadStatus.ready);
    await tester.pump();
    expect(find.text('1902–1904'),findsOneWidget);
    expect(find.text('Модерн'),findsNothing);
    compact.value=false;await tester.pumpAndSettle();
    expect(find.text('Модерн'),findsOneWidget);
    expect(find.text('Архитекторы'),findsNothing);
    expect(find.text('Пока неизвестно'),findsNothing);
    expect(find.text('Поделиться'),findsOneWidget);
    expect(find.text('Маршрут'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('map-building-draw')));
    await tester.tap(find.byKey(const ValueKey('map-preview-details')));
    expect(draws,1);expect(expanded,1);
    expect(find.byType(HousePicture),findsNothing);
    snapshot.value=snap(const HouseData(name:'Точный дом',address:'Улица',style:'Модерн',
      hasCanonicalFacts:true,buildingFacts:{'style':BuildingFact(value:'Модерн',confidence:BuildingFactConfidence.aiFound)}),MapBuildingReadStatus.ready);
    await tester.pumpAndSettle();
    expect(find.text('Найдено ИИ · не проверено'),findsOneWidget);
    snapshot.value=snap(const HouseData(name:'Точный дом',address:'Улица',style:'Модерн',
      researchFacts:{'style':ResearchFact(aiFound:true,value:'Модерн')}),MapBuildingReadStatus.ready);
    await tester.pumpAndSettle();
    expect(find.textContaining('Найдено ИИ'),findsWidgets);
    snapshot.value=snap(const HouseData(name:'Точный дом',address:'Улица',year:'1972',
      hasCanonicalFacts:true,buildingFacts:{
        'name':BuildingFact(value:'Точный дом',confidence:BuildingFactConfidence.aiFound),
        'years':BuildingFact(value:'1972',confidence:BuildingFactConfidence.aiFound),
      }),MapBuildingReadStatus.ready);
    await tester.pumpAndSettle();
    expect(find.text('Найдено ИИ · не проверено'),findsNWidgets(2));
    compact.value=true;await tester.pumpAndSettle();
    expect(find.text('1972'),findsOneWidget);expect(find.text('Найдено ИИ · не проверено'),findsNothing);
    compact.value=false;await tester.pumpAndSettle();
    snapshot.value=snap(const HouseData(name:'Точный дом',address:'Улица',year:'1972',
      researchFacts:{'name':ResearchFact(aiFound:true,value:'Точный дом'),'years':ResearchFact(aiFound:true,value:'1972')}),MapBuildingReadStatus.ready);
    await tester.pumpAndSettle();expect(find.textContaining('Найдено ИИ'),findsNWidgets(2));
    snapshot.value=snap(const HouseData(name:'Точный дом',address:'Улица'),MapBuildingReadStatus.failed);
    await tester.pumpAndSettle();
    expect(find.text('Год не загрузился'),findsOneWidget);
    expect(find.text('Нарисовать'),findsNothing);
    await tester.tap(find.text('Повторить'));expect(retries,1);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    semantics.dispose();
  });
}
