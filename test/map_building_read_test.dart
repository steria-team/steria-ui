import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/widgets/map_building_read.dart';

HouseData seed(int i, {String city='msk'}) => HouseData(
  cityId:city,featureId:'$city-osm-way-$i',name:'Контур $i',address:'Улица $i',
);
FeatureDetail result(HouseData seed, {String year='1903'}) => FeatureDetail({
  'city':seed.cityId,'id':seed.featureId,'status':'known',
  'name':seed.name,'address':seed.address,
  'house':{'city_id':seed.cityId,'feature_id':seed.featureId,
    'r_name':seed.name,'r_adress':seed.address,'r_years_string':year},
});
void main(){
  testWidgets('ten rapid selections dispatch only last exact GET, seed immediate', (tester) async {
    final reads=<String>[];
    final read=Completer<FeatureDetail>();
    final controller=MapBuildingReadController(read:(city,id){
      reads.add('$city/$id'); return read.future;
    });
    addTearDown(controller.dispose);
    for(var i=1;i<=10;i++){
      controller.select(seed(i));
      expect(controller.snapshot.house?.name,'Контур $i');
      expect(controller.snapshot.waiting,isTrue);
      await tester.pump(const Duration(milliseconds:10));
    }
    expect(reads,isEmpty);
    await tester.pump(const Duration(milliseconds:140));
    expect(reads,['msk/msk-osm-way-10']);
    expect(controller.snapshot.status,MapBuildingReadStatus.loading);
    read.complete(result(seed(10)));
    await tester.pump();
    expect(controller.snapshot.house?.year,'1903');
    expect(controller.snapshot.status,MapBuildingReadStatus.ready);
    expect(controller.snapshot.waiting,isFalse);
    controller.select(seed(10));
    await tester.pump(const Duration(milliseconds:200));
    expect(reads,hasLength(1));
  });

  testWidgets('late response never replaces newly selected exact building; cache invalidation', (tester) async {
    final reads=<String,List<Completer<FeatureDetail>>>{};
    final controller=MapBuildingReadController(read:(city,id){
      final completer=Completer<FeatureDetail>();
      reads.putIfAbsent(id,()=>[]).add(completer); return completer.future;
    });
    addTearDown(controller.dispose);
    final a=seed(1), b=seed(2);
    controller.select(a); await tester.pump(const Duration(milliseconds:150));
    controller.select(b); await tester.pump(const Duration(milliseconds:150));
    reads[b.featureId]!.single.complete(result(b,year:'1920')); await tester.pump();
    reads[a.featureId]!.single.complete(result(a,year:'1701')); await tester.pump();
    expect(controller.snapshot.house?.name,b.name);
    expect(controller.snapshot.house?.year,'1920');
    controller.select(a);expect(controller.snapshot.house?.year,'1701');
    expect(reads[a.featureId],hasLength(1));

    controller.clear(); expect(controller.snapshot.house,isNull);
    controller.select(b); expect(controller.snapshot.house?.year,'1920');
    await tester.pump(const Duration(milliseconds:150));
    expect(reads[b.featureId],hasLength(1));
    controller.invalidate('msk',b.featureId!,'r1');
    expect(controller.snapshot.waiting,isTrue);
    await tester.pump(const Duration(milliseconds:150));
    expect(reads[b.featureId],hasLength(2));
    // Invalidation while an earlier lookup is pending rejects its answer.
    controller.invalidate('msk',b.featureId!,'r2');
    await tester.pump(const Duration(milliseconds:150));
    reads[b.featureId]![1].complete(result(b,year:'1950'));
    await tester.pump(); expect(controller.snapshot.waiting,isTrue);
    reads[b.featureId]![2].complete(result(b,year:'2000'));
    await tester.pump(); expect(controller.snapshot.house?.year,'2000');
    controller.invalidate('msk',b.featureId!,'r2');
    controller.invalidate('msk',b.featureId!,'');
    controller.invalidate('msk',a.featureId!,'r1');
    await tester.pump(const Duration(milliseconds:150));
    expect(reads[b.featureId],hasLength(3));
  });

  testWidgets('same exact in-flight read reused, invalid identity and mismatch fail closed', (tester) async {
    final reads=<String,List<Completer<FeatureDetail>>>{};
    final controller=MapBuildingReadController(read:(city,id){
      final completer=Completer<FeatureDetail>();
      reads.putIfAbsent(id,()=>[]).add(completer); return completer.future;
    });
    addTearDown(controller.dispose);
    final a=seed(1), b=seed(2);
    controller.select(a); await tester.pump(const Duration(milliseconds:150));
    controller.select(b);
    controller.select(a); await tester.pump(const Duration(milliseconds:150));
    expect(reads[a.featureId],hasLength(1));
    expect(reads[b.featureId],isNull);
    reads[a.featureId]!.single.complete(result(b)); await tester.pump();
    expect(controller.snapshot.status,MapBuildingReadStatus.failed);
    expect(controller.snapshot.house?.name,a.name);
    controller.retry(); await tester.pump(const Duration(milliseconds:150));
    reads[a.featureId]![1].completeError(StateError('offline')); await tester.pump();
    expect(controller.snapshot.status,MapBuildingReadStatus.failed);
    controller.retry(); await tester.pump(const Duration(milliseconds:150));
    reads[a.featureId]![2].complete(result(a)); await tester.pump();
    expect(controller.snapshot.house?.year,'1903');
    controller.retry(); await tester.pump(const Duration(milliseconds:150));
    expect(reads[a.featureId],hasLength(3));

    controller.select(const HouseData(cityId:'nyc',featureId:'nyc-osm-way-22',
      name:'Неверный объект',address:''));
    await tester.pump(const Duration(milliseconds:150));
    expect(controller.snapshot.status,MapBuildingReadStatus.failed);
    expect(reads.length,1);
  });

  testWidgets('unchanged session cache survives over 32 distinct buildings; disposal and SPb exact legacy', (tester) async {
    final reads=<String>[];
    final pending=Completer<FeatureDetail>();
    final controller=MapBuildingReadController(read:(city,id)async {
      reads.add(id);
      if(id.endsWith('-999'))return pending.future;
      final selected=HouseData(cityId:city,featureId:id,name:id,address:'Улица');
      return result(selected);
    });
    for(var i=1;i<=40;i++){controller.select(seed(i));await tester.pump(const Duration(milliseconds:150));}
    controller.select(seed(1)); await tester.pump(const Duration(milliseconds:150));
    expect(reads,hasLength(40));
    controller.select(seed(999)); await tester.pump(const Duration(milliseconds:150));
    controller.dispose();
    pending.complete(result(seed(999))); await tester.pump();
    controller.clear(); controller.select(seed(8)); controller.invalidate('msk','msk-osm-way-8','r');
    await tester.pump(const Duration(milliseconds:150));
    expect(reads,hasLength(41));

    final spb=seed(1,city:'spb');
    final legacy=MapBuildingReadSnapshot(seed:spb,detail:FeatureDetail({
      'city':'spb','id':spb.featureId,
      'house':{'r_name':'Исторический дом','r_adress':'Точный адрес',
        'r_years_string':'1890','lat':59.9,'lon':30.3},
    }),status:MapBuildingReadStatus.ready);
    expect(legacy.house?.year,'1890');
    expect(legacy.house?.name,'Исторический дом');
  });
  testWidgets('owner scope reset rejects a previous late result and clears completed cache', (tester)async{
    final reads=<Completer<FeatureDetail>>[];
    final a=seed(1);
    final controller=MapBuildingReadController(read:(city,id){final c=Completer<FeatureDetail>();reads.add(c);return c.future;});
    addTearDown(controller.dispose);
    controller.select(a);await tester.pump(const Duration(milliseconds:150));
    controller.resetScope();controller.select(a);await tester.pump(const Duration(milliseconds:150));
    expect(reads,hasLength(2));
    reads.first.complete(result(a,year:'1701'));await tester.pump();
    expect(controller.snapshot.waiting,isTrue);
    reads.last.complete(result(a,year:'2001'));await tester.pump();
    expect(controller.snapshot.house?.year,'2001');
    controller.resetScope();controller.select(a);await tester.pump(const Duration(milliseconds:150));
    expect(reads,hasLength(3));
    reads.last.complete(result(a,year:'1903'));await tester.pump();
    expect(controller.snapshot.house?.year,'1903');
  });

  testWidgets('exact session cache survives controller remount and invalidates while map is absent', (tester)async{
    final cache=MapBuildingReadCache(),a=seed(1);var reads=0;
    MapBuildingReadController open()=>MapBuildingReadController(cache:cache,read:(city,id)async{
      reads++;return result(a,year:reads==1?'1903':'2001');});
    final first=open();first.select(a);await tester.pump(const Duration(milliseconds:150));
    expect(first.snapshot.house?.year,'1903');first.dispose();
    final second=open();second.select(a);expect(second.snapshot.house?.year,'1903');expect(reads,1);second.dispose();
    cache.invalidate('msk',a.featureId!,'new-facts');
    final third=open();third.select(a);await tester.pump(const Duration(milliseconds:150));
    expect(reads,2);expect(third.snapshot.house?.year,'2001');third.dispose();
    cache.reset();final fourth=open();fourth.select(a);await tester.pump(const Duration(milliseconds:150));
    expect(reads,3);fourth.dispose();
  });

}
