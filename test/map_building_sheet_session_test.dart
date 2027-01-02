import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/widgets/map_building_sheet.dart';
import 'package:steriaf/ui/widgets/map_building_read.dart';
import 'package:steriaf/ui/widgets/building_sheet_navigation.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';
import 'package:steriaf/ui/widgets/steria_sheet_layout.dart';

HouseData house(int id)=>HouseData(name:'Дом $id',address:'Улица, $id',cityId:'msk',featureId:'msk-osm-way-$id');
void main(){
  testWidgets('rapid map selection, one read, actual settled gate, ambiguous and close', (tester)async{
    final reads=<String>[];var closed=0,partial=0;final restored=<HouseData>[];
    final session=MapBuildingSheetSession(read:(city,id)async{reads.add(id);return FeatureDetail({'city':city,'id':id,'status':'known'});},
      onClose:()=>closed++,onChoose:(_,{required internal}){},onRestore:restored.add,onPartialSettled:()=>partial++);
    addTearDown(session.dispose);
    for(var i=1;i<=10;i++)session.select(house(i));
    expect(session.active,isTrue);expect(session.sheet.detent,SteriaSheetDetent.medium);
    expect(session.current!.settled.value,isFalse);
    await tester.pump(const Duration(milliseconds:149));expect(reads,isEmpty);
    await tester.pump(const Duration(milliseconds:2));await tester.pump();expect(reads,['msk-osm-way-10']);
    expect(session.snapshot.status,MapBuildingReadStatus.ready);
    session.settled(SteriaSheetDetent.medium);expect(partial,1);
    session.expand();expect(session.current!.settled.value,isFalse);
    session.moving();session.settled(SteriaSheetDetent.compact);expect(partial,2);
    expect(session.current!.settled.value,isFalse);
    session.draw();expect(session.current!.drawRequest.value,1);
    session.settled(SteriaSheetDetent.full);expect(session.current!.settled.value,isTrue);
    session.sheet.showCompact();expect(session.current!.settled.value,isFalse);
    session.showChoices([house(7),house(8)]);expect(session.ambiguous,isTrue);
    session.expand();expect(session.sheet.detent,SteriaSheetDetent.compact);
    session.dismiss();session.settled(SteriaSheetDetent.closed);expect(closed,1);
    session.forceClose();expect(closed,1);expect(restored,isEmpty);
    await tester.pump();
  });
  testWidgets('internal steps preserve previous gate and exact cached identity; no guessed legacy feature', (tester)async{
    final reads=<String>[];final restored=<HouseData>[];
    final session=MapBuildingSheetSession(read:(city,id)async{reads.add(id);return FeatureDetail({'city':city,'id':id,'status':'known'});},
      onClose:(){},onChoose:(_,{required internal}){},onRestore:restored.add,onPartialSettled:(){});
    addTearDown(session.dispose);
    session.layout=const SteriaSheetLayout(available:844,compactHeight:86,mediumHeight:364,compactBottom:86,partialBottom:14);
    final one=house(1),two=house(2);
    session.select(one);await tester.pump(const Duration(milliseconds:151));await tester.pump();
    session.expand();session.settled(SteriaSheetDetent.full);final prior=session.current!;
    prior.drawRequest.value=5;
    session.select(two,internal:true);await tester.pump(const Duration(milliseconds:151));await tester.pump();
    expect(session.history.single,prior);expect(prior.settled.value,isFalse);expect(session.current!.settled.value,isTrue);
    expect(session.current!.drawRequest.value,0);expect(reads,['msk-osm-way-1','msk-osm-way-2']);
    expect(session.back(),isTrue);expect(session.current,prior);expect(restored,[one]);expect(prior.drawRequest.value,5);
    expect(reads,['msk-osm-way-1','msk-osm-way-2']);
    const legacy=HouseData(name:'Точный старый дом',address:'Невский, 1',legacyId:'46c21a0ced64be76');
    session.select(legacy,internal:true);expect(session.snapshot.exactLegacyRecord,isTrue);expect(session.snapshot.house,legacy);
    expect(reads,['msk-osm-way-1','msk-osm-way-2']);
    expect(session.back(),isTrue);expect(session.current,prior);
    // The arrow of the full card leads to the floating one, not off the map.
    expect(session.back(),isTrue);expect(session.sheet.detent,SteriaSheetDetent.medium);expect(session.active,isTrue);
    expect(session.back(),isTrue);session.settled(SteriaSheetDetent.closed);
    expect(session.active,isFalse);await tester.pump();
  });
  for(final exact in [house(1),const HouseData(name:'Старый дом',address:'Невский, 1',legacyId:'46c21a0ced64be76')]){
    testWidgets('${exact.cityId} same exact work creates a retained card step and returns to architect', (tester)async{
      final reads=<String>[];
      late MapBuildingSheetSession session;
      session=MapBuildingSheetSession(read:(city,id)async{
        reads.add(id);return FeatureDetail({'city':city,'id':id,'status':'known'});
      },onClose:(){},onChoose:(house,{required internal})=>session.select(house,internal:internal),
        onRestore:(_){},onPartialSettled:(){});
      addTearDown(session.dispose);
      session.layout=const SteriaSheetLayout(available:844,compactHeight:86,mediumHeight:364,compactBottom:86,partialBottom:14);
      session.select(exact);
      await tester.pump(const Duration(milliseconds:151));await tester.pump();
      session.expand();session.settled(SteriaSheetDetent.full);
      final original=session.current!;
      final architectScroll=ScrollController();
      addTearDown(architectScroll.dispose);
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:ListenableBuilder(listenable:session,
        builder:(context,_)=>Stack(children:[
          for(final entry in [...session.history,if(session.current case final entry?)entry])
            Offstage(key:ObjectKey(entry),offstage:!identical(entry,session.current),
              child:BuildingSheetNavigator(key:entry.navigator,rootTitle:entry.seed.name,fullSettled:entry.settled,
                root:(context)=>Column(children:[Text('Карточка ${entry.seed.name}'),TextButton(
                  onPressed:()=>BuildingSheetNavigationScope.maybeOf(context)!.step<void>(context,
                    (_)=>ListView(controller:architectScroll,children:[const SizedBox(height:240),
                      TextButton(onPressed:()=>session.select(exact,internal:true),child:const Text('Исходная работа')),
                      const SizedBox(height:900)]),
                    title:'Архитектор'),child:const Text('Открыть архитектора'))]))),
        ])))));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Открыть архитектора'));await tester.pumpAndSettle();
      expect(original.navigator.currentState!.activeTitle,'Архитектор');
      architectScroll.jumpTo(120);await tester.pump();
      final retainedOffset=architectScroll.offset;
      await tester.tap(find.text('Исходная работа'));await tester.pumpAndSettle();
      expect(session.current,isNot(same(original)));
      expect(session.history.single,same(original));
      expect(session.current!.snapshot.detail,same(original.snapshot.detail));
      expect(session.current!.snapshot.exactLegacyRecord,original.snapshot.exactLegacyRecord);
      expect(session.current!.settled.value,isTrue);expect(original.settled.value,isFalse);
      expect(find.text('Карточка ${exact.name}'),findsOneWidget);
      expect(find.text('Исходная работа'),findsNothing);
      expect(reads,exact.featureId==null?isEmpty:[exact.featureId]);
      expect(session.back(),isTrue);await tester.pumpAndSettle();
      expect(session.current,same(original));expect(find.text('Исходная работа'),findsOneWidget);
      expect(architectScroll.offset,closeTo(retainedOffset,.1));
      expect(original.settled.value,isTrue);
      expect(session.back(),isTrue);await tester.pumpAndSettle();
      expect(find.text('Карточка ${exact.name}'),findsOneWidget);
      expect(session.sheet.detent,SteriaSheetDetent.full);
      expect(session.back(),isTrue);expect(session.sheet.detent,SteriaSheetDetent.medium);
      await tester.pumpWidget(const SizedBox.shrink());await tester.pump();
    });
  }
  testWidgets('reference compact/medium/full adapt to actual height and large text', (tester)async{
    late SteriaSheetLayout normal,short,large,shortAmbiguous;
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(context){
      normal=mapBuildingSheetLayout(context,available:852,compactBottom:86,partialBottom:8,ambiguous:false);
      short=mapBuildingSheetLayout(context,available:460,compactBottom:86,partialBottom:8,ambiguous:false);
      shortAmbiguous=mapBuildingSheetLayout(context,available:460,compactBottom:86,partialBottom:8,ambiguous:true);
      return MediaQuery(data:MediaQuery.of(context).copyWith(textScaler:const TextScaler.linear(1.5)),child:Builder(builder:(context){
        large=mapBuildingSheetLayout(context,available:852,compactBottom:86,partialBottom:8,ambiguous:true);return const SizedBox.shrink();
      }));
    })));
    expect(normal.visibleHeight(normal.fraction(SteriaSheetDetent.compact)),86);
    // The picture is 3:2 on a phone and is not stretched on a wide screen.
    expect(normal.visibleHeight(normal.fraction(SteriaSheetDetent.medium)),inInclusiveRange(360,852*.75));
    expect(normal.mediumInset,14);expect(normal.partialBottom,14);
    expect(short.positions, [SteriaSheetDetent.closed,SteriaSheetDetent.compact,SteriaSheetDetent.full]);
    expect(large.positions, [SteriaSheetDetent.closed,SteriaSheetDetent.compact,SteriaSheetDetent.medium]);
    expect(large.compactHeight,greaterThan(normal.compactHeight));
    expect(shortAmbiguous.positions,[SteriaSheetDetent.closed,SteriaSheetDetent.compact]);
    expect(shortAmbiguous.compactHeight,180);
  });
}
