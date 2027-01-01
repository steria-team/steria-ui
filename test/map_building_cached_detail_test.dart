import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/widgets/building_card_loader.dart';
import 'launch.dart';
import 'metropolises_test.dart' as fixture;

void main(){
  for(final city in ['samui','msk']){
    testWidgets('full $city loader reuses verified partial detail, rejects mismatch', (tester)async{
      final id=fixture.id(city);
      SharedPreferences.setMockInitialValues({
        'appearance.design':'classic','appearance.animations':false,
        'location.city':city,'location.cities':jsonEncode(fixture.catalog()),
      });
      final seed=HouseData(name:'Контур',address:'Улица',cityId:city,featureId:id);
      final valid=FeatureDetail({
        'city':city,'id':id,'status':'known','house':fixture.house(city),
      });
      final calls=<http.Request>[];
      await http.runWithClient(()async{
        await launch(tester,loadCities:true);
        Future<void> open(FeatureDetail initial)async{
          final context=tester.element(find.byType(Scaffold).first);
          Navigator.of(context).push(MaterialPageRoute(builder:(_)=>Scaffold(
            body:BuildingCardLoader(house:seed,allowEntry:false,
              initialFeatureDetail:initial,builder:(_,card)=>Text(card.house.year??'Год неизвестен')),
          )));
          await tester.pumpAndSettle();
        }
        await open(valid);
        expect(find.text('1920'),findsOneWidget);
        expect(calls.where((r)=>r.url.path=='/v1/feature/$id'),isEmpty);
        Navigator.of(tester.element(find.byType(BuildingCardLoader))).pop();
        await tester.pumpAndSettle();
        await open(FeatureDetail({'city':'bangkok','id':id,'status':'known',
          'house':fixture.house(city)}));
        expect(find.text('1920'),findsOneWidget);
        expect(calls.where((r)=>r.url.path=='/v1/feature/$id'),hasLength(1));
        expect(calls.every((r)=>r.method=='GET'),isTrue);
        expect(tester.takeException(),isNull);
        Navigator.of(tester.element(find.byType(BuildingCardLoader))).pop();
        await tester.pumpAndSettle();
      },()=>MockClient((r)async{
        calls.add(r);
        if(r.url.path=='/v1/cities')return fixture.jsonResponse(fixture.catalog());
        if(r.url.path=='/v1/city/houses')return fixture.jsonResponse({'houses':[],'total':0});
        if(r.url.path=='/v1/feature/$id')return fixture.jsonResponse(valid.json);
        return http.Response('',404);
      }));
    });
  }
}
