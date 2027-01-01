import 'dart:convert';
import 'dart:ui' show SemanticsAction,SemanticsFlag;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/house/building_fact.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/building_card_loader.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/sheet_fact_group.dart';
import 'package:steriaf/ui/widgets/house_picture_switch.dart';
import 'package:steriaf/ui/widgets/building_sheet_card_presentation.dart';
import 'package:steriaf/ui/widgets/building_sheet_navigation.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'launch.dart';
import 'metropolises_test.dart' as fixture;

void main(){
  for(final design in ['glass','classic']){
    testWidgets('$design uses same full card body inside sheet without page controls; scroll survives collapse', (tester)async{
      SharedPreferences.setMockInitialValues({
        'appearance.design':design,'appearance.animations':false,
        'location.city':'spb','location.cities':jsonEncode(fixture.catalog()),
      });
      const house=HouseData(name:'Точный дом',address:'Новая улица, 1',
        year:'1902–1904',style:'Модерн',architect:'А. Архитектор',
        purpose:HousePurpose(now:'Музей',was:'Доходный дом'),
        legacyId:'46c21a0ced64be76',lat:59.93,lon:30.3);
      final scroll=ScrollController();
      final full=ValueNotifier<bool>(true);
      addTearDown(scroll.dispose);addTearDown(full.dispose);
      final presentation=BuildingSheetCardPresentation(scroll:scroll,fullSettled:full,
        openBuilding:(_){},openArchitect:(_,__,___){});
      final requests=<http.Request>[];
      await http.runWithClient(()async{
        await launch(tester,loadCities:true);
        final ctx=tester.element(find.byType(Scaffold).first);
        // The nested navigator is constructed once; Offstage simulates partial collapse.
        Navigator.of(ctx).push(MaterialPageRoute(builder:(_)=>Scaffold(
          body:ValueListenableBuilder<bool>(valueListenable:full,
            builder:(_,visible,child)=>Offstage(offstage:!visible,child:child),
            child:BuildingSheetNavigator(rootTitle:house.name,fullSettled:full,
              root:(_)=>design=='glass'?GlassHousePage(house:house,sheet:presentation):
                HousePage(houseData:house,sheet:presentation))),
        )));
        await tester.pumpAndSettle();
        expect(find.byType(BuildingCardLoader),findsOneWidget);
        expect(find.byType(HousePicture),findsOneWidget);
        expect(find.byKey(const ValueKey('house-jump-nearby')),findsNothing);
        expect(find.text('Точный дом'),findsOneWidget);
        expect(find.text('1902–1904'),findsOneWidget);
        final year=tester.widget<Text>(find.text('1902–1904'));
        expect(year.textAlign,TextAlign.center);
        expect(scroll.hasClients,isTrue);
        expect(find.text('Маршрут'),findsNothing);
        expect(find.byKey(const ValueKey('building-share')).hitTestable(),findsOneWidget);
        // The plain header with the name replaces the title exactly when the
        // title has gone under it, also by a single jump, and goes away again.
        final header=find.byKey(const ValueKey('building-sheet-scrolled-header'));
        expect(header,findsNothing);
        scroll.jumpTo(scroll.position.maxScrollExtent);await tester.pump();
        expect(header,findsOneWidget);
        expect(find.descendant(of:header,matching:find.text('1902–1904')),findsOneWidget);
        scroll.jumpTo(0);await tester.pump();expect(header,findsNothing);
        final supplement=find.byKey(const ValueKey('building-sheet-completion'));
        await tester.ensureVisible(supplement);await tester.pumpAndSettle();
        final supplementOffset=scroll.offset;
        expect(supplementOffset,greaterThan(0));
        await tester.tap(supplement);await tester.pumpAndSettle();
        expect(find.text('Дополнить карточку'),findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('building-sheet-step-back')));await tester.pumpAndSettle();
        expect(find.byType(BuildingCardLoader),findsOneWidget);
        expect(scroll.offset,closeTo(supplementOffset,1),reason:'Returning from a typed step retains root scroll');
        // ListView may have disposed its offscreen photo; scroll back to
        // verify the original full card photo body is actually available.
        scroll.jumpTo(0);await tester.pumpAndSettle();
        expect(find.byType(HousePicture),findsOneWidget);
        final offset=scroll.position.maxScrollExtent.clamp(0.0,360.0).toDouble();
        expect(offset,greaterThan(0));
        scroll.jumpTo(offset);await tester.pumpAndSettle();
        full.value=false;await tester.pumpAndSettle();
        full.value=true;await tester.pumpAndSettle();
        expect(scroll.offset,closeTo(offset,1));
        expect(find.byType(BuildingCardLoader),findsOneWidget);
        expect(requests.every((r)=>r.method=='GET'),isTrue);
        expect(tester.takeException(),isNull);
        Navigator.of(ctx).pop();await tester.pumpAndSettle();
      },()=>MockClient((r)async{
        requests.add(r);
        if(r.url.path=='/v1/cities')return fixture.jsonResponse(fixture.catalog());
        if(r.url.path=='/v1/city/houses')return fixture.jsonResponse({'houses':[],'total':0});
        if(r.url.path=='/v1/house/nearby')return fixture.jsonResponse({'nearby':[]});
        return http.Response('',404);
      }));
    });
  }
  testWidgets('reference sheet keeps verified source in one reliability detail, uncertainty adjacent', (tester)async{
    const verified=BuildingFactConfidence.verified;
    const house=HouseData(name:'Точный дом',address:'Новая улица, 1',year:'1912',
      style:'Модерн',hasCanonicalFacts:true,researchFacts:{'address':ResearchFact(aiFound:true,value:'Новая улица, 1')},buildingFacts:{
        'name':BuildingFact(value:'Точный дом',confidence:verified),
        'address':BuildingFact(value:'Новая улица, 1',confidence:verified),
        'years':BuildingFact(value:'1912',confidence:verified),
        'style':BuildingFact(value:'Модерн',confidence:BuildingFactConfidence.aiFound),
      });
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(
      child:BuildingCardFacts(house:house,facts:buildingCardFacts(house,null),
        centeredSheetYear:true,row:(_,fact)=>SheetFactRow(fact:fact))))));
    expect(find.text('1912'),findsOneWidget);expect(find.text('Проверено'),findsNothing);
    expect(find.textContaining('Найдено ИИ'),findsOneWidget,reason:'Canonical verified address wins over stale legacy provenance');
    expect(find.byKey(const ValueKey('building-reliability-summary')),findsOneWidget);
    expect(find.textContaining('Пока не знаем'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('building-reliability-summary')));await tester.pumpAndSettle();
    expect(find.text('Проверено'),findsWidgets);expect(tester.takeException(),isNull);
  });

  testWidgets('sheet media selector exposes exactly one accessible action per visible item', (tester)async{
    final semantics=tester.ensureSemantics();
    var photo=0,more=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:HousePictureSwitch(
      choices:const [PictureChoice.photo],selected:PictureChoice.photo,horizontalScroll:true,
      onChanged:(_)=>photo++,onMore:()=>more++,moreLabel:'Нарисовать'))));
    final photoNodes=find.semantics.byPredicate((node)=>node.label=='Фото'&&node.getSemanticsData().hasAction(SemanticsAction.tap));
    final moreNodes=find.semantics.byPredicate((node)=>node.label=='Нарисовать'&&node.getSemanticsData().hasAction(SemanticsAction.tap));
    expect(photoNodes.evaluate(),hasLength(1));expect(moreNodes.evaluate(),hasLength(1));
    expect(photoNodes.evaluate().single.getSemanticsData().hasFlag(SemanticsFlag.isSelected),isTrue);
    final photoTarget=find.byKey(const ValueKey('picture-choice-photo')),moreTarget=find.byKey(const ValueKey('picture-choice-more'));
    expect(tester.getSize(photoTarget).height,greaterThanOrEqualTo(44));expect(tester.getSize(moreTarget).height,greaterThanOrEqualTo(44));
    await tester.tap(photoTarget);await tester.tap(moreTarget);expect(photo,1);expect(more,1);
    expect(tester.takeException(),isNull);semantics.dispose();
  });

}
