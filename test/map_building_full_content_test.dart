import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/building_card_loader.dart';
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
}
