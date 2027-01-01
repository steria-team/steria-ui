import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:steriaf/ui/widgets/map_contour_layer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/map/map_filter_model.dart';
import 'package:steriaf/ui/widgets/map_filter_controls.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/city_controls.dart';
import 'package:steriaf/ui/widgets/map_basemap.dart';

import 'launch.dart';
import 'map_tab_test.dart' as fixture;

Map<String, dynamic> _feature(int i, Object? flag, {bool marker = false}) {
  final x = 100.04538 + (i - 3) * .00004;
  final y = 9.46582;
  return {
    'type': 'Feature',
    'id': 'samui-osm-way-${1144600396 + i}',
    'properties': {
      'name': 'Дом $i', 'address': 'Адрес $i', 'source': 'OpenStreetMap',
      'has_info': true, // deliberately not authoritative
      if (flag != null) 'has_meaningful_info': flag,
    },
    'geometry': marker
      ? {'type': 'Point', 'coordinates': [x, y]}
      : {'type': 'Polygon', 'coordinates': [[
        [x-.00001, y-.00001], [x+.00001, y-.00001],
        [x+.00001, y+.00001], [x-.00001, y+.00001], [x-.00001, y-.00001],
      ]]},
  };
}

class _MapCreditLauncher extends UrlLauncherPlatform {
  final urls = <String>[];
  @override LinkDelegate? get linkDelegate => null;
  @override Future<bool> launchUrl(String url, LaunchOptions options) async { urls.add(url); return true; }
}

void main() {
  test('multi-category model migrations, count/unknown and toggling remain purely local',(){
    const empty=MapFilterSelection.empty();
    final rows=[CityFeature.fromJson(_feature(0,true)),CityFeature.fromJson(_feature(1,false)),
      CityFeature.fromJson(_feature(2,null))];
    final counts=MapFilterCounts.of(rows);
    expect(counts.total,3);expect(counts.available,MapInfoCategory.values);
    expect(counts.visible(empty),3);expect(empty.storage,'all');
    expect(MapFilterSelection.fromStorage('all'),empty);
    expect(MapFilterSelection.fromStorage(''),empty);
    expect(MapFilterSelection.fromStorage('invalid'),empty);
    expect(MapFilterSelection.fromStorage('withInfo').categories,{MapInfoCategory.withInfo});
    expect(MapFilterSelection.fromStorage('outlines').categories,{MapInfoCategory.outlines});
    final multi=empty.toggle(MapInfoCategory.withInfo).toggle(MapInfoCategory.unknown);
    expect(multi.storage,'withInfo,unknown');
    expect(multi,MapFilterSelection.fromStorage(multi.storage));
    expect(multi.hashCode,MapFilterSelection.fromStorage(multi.storage).hashCode);
    expect(rows.where(multi.includes),[rows[0],rows[2]]);
    expect(counts.visible(multi),2);
    expect(multi.withoutUnknown(),empty.toggle(MapInfoCategory.withInfo));
    expect(empty.withoutUnknown(),same(empty));
    expect(multi.toggle(MapInfoCategory.withInfo).toggle(MapInfoCategory.unknown),empty);
    expect(MapFilterCounts.of(rows.take(2)).available,[MapInfoCategory.withInfo,MapInfoCategory.outlines]);
    for(final item in MapInfoCategory.values){
      expect(MapInfoCategory.fromFlag(item.flag),item);
      expect(item.label,isNotEmpty);expect(item.explanation,isNotEmpty);
      expect(counts.count(item),1);
    }
    expect(counts,MapFilterCounts.of(rows));expect(counts.hashCode,MapFilterCounts.of(rows).hashCode);
  });
  test('new canonical info flag is strictly typed; old flag never classifies', () {
    expect(CityFeature.fromJson(_feature(0, true)).hasMeaningfulInfo, isTrue);
    expect(CityFeature.fromJson(_feature(0, false)).hasMeaningfulInfo, isFalse);
    expect(CityFeature.fromJson(_feature(0, null)).hasMeaningfulInfo, isNull);
    expect(CityFeature.fromJson(_feature(0, 'true')).hasMeaningfulInfo, isNull);
  });

  testWidgets('320 enlarged text filter row and panel stay reachable, swatches and selection agree', (tester) async {
    tester.view.physicalSize=const Size(320,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.reset);
    for(final theme in [glassThemeData(Brightness.light),ThemeData.dark()]){
      final counts=const MapFilterCounts(withInfo:4,outlines:3,unknown:2);
      MapFilterSnapshot snapshot(MapFilterSelection selection)=>MapFilterSnapshot(selection:selection,counts:counts,
        style:SteriaMapStyle.paper,dark:theme.brightness==Brightness.dark,truncated:true,canList:true);
      late final MapFilterSheetSession session;
      var shows=0,lists=0;
      session=MapFilterSheetSession(snapshot(const MapFilterSelection.empty()),cityId:'samui',
        onToggle:(item)=>session.value=snapshot(session.value.selection.toggle(item)),
        onReset:()=>session.value=snapshot(const MapFilterSelection.empty()),
        onShow:()=>shows++,onList:()=>lists++,onClosed:(){});
      final scroll=ScrollController();
      expect(session.value.hashCode,snapshot(const MapFilterSelection.empty()).hashCode);
      await tester.pumpWidget(MaterialApp(theme:theme,builder:(context,child)=>MediaQuery(
        data:MediaQuery.of(context).copyWith(textScaler:TextScaler.linear(1.5)),child:child!),
        home:Scaffold(body:ValueListenableBuilder<MapFilterSnapshot>(valueListenable:session,builder:(context,data,_)=>Column(children:[
          MapFilterBar(snapshot:data,onOpen:(){},onToggle:session.onToggle),
          Expanded(child:MapFilterSheetPanel(session:session,scroll:scroll)),
        ])))));
      final switcher=find.byKey(const ValueKey('map-filter-switch-unknown'));
      await tester.ensureVisible(switcher);await tester.pumpAndSettle();
      await tester.tap(switcher);await tester.pumpAndSettle();
      expect(find.text('Показать: 2'),findsOneWidget);
      final chip=find.byKey(const ValueKey('map-information-filter-unknown'));
      await tester.ensureVisible(chip);await tester.pumpAndSettle();
      expect(tester.getSize(chip).height,greaterThanOrEqualTo(44));
      expect((tester.widget<Container>(find.byKey(const ValueKey('map-information-filter-unknown-appearance'))).decoration as BoxDecoration).border!.dimensions.resolve(TextDirection.ltr).left,2);
      final swatch=tester.widget<MapCategorySwatch>(find.descendant(of:chip,matching:find.byType(MapCategorySwatch)));
      expect(swatch.category,MapInfoCategory.unknown);
      final reset=find.byKey(const ValueKey('map-filter-reset'));
      await tester.ensureVisible(reset);await tester.pumpAndSettle();await tester.tap(reset);await tester.pumpAndSettle();
      expect(find.text('Показать: 9'),findsOneWidget);
      expect(find.text('Загружены не все здания, приблизьте карту'),findsOneWidget);
      final show=find.byKey(const ValueKey('map-filter-show'));
      await tester.ensureVisible(show);await tester.pumpAndSettle();await tester.tap(show);await tester.pumpAndSettle();
      final list=find.byKey(const ValueKey('map-loaded-objects'));
      await tester.ensureVisible(list);await tester.pumpAndSettle();await tester.tap(list);await tester.pumpAndSettle();
      expect(shows,1);expect(lists,1);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());scroll.dispose();session.dispose();
    }
  });

  testWidgets('standalone map uses the same local filter, retained errors and list without a provider call', (tester) async {
    SharedPreferences.setMockInitialValues({'appearance.design':'glass','appearance.animations':false,
      'location.cities':json.encode(fixture.catalog),'location.city':'samui'});
    final cityCubit=await CityCubit.load();final appearance=AppearanceCubit();
    addTearDown(cityCubit.close);addTearDown(appearance.close);
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;addTearDown(tester.view.reset);
    final requests=<http.Request>[];var fails=true,truncated=true,unknown=true;
    final city=City.fromJson({...fixture.samui,'zoom':18});
    Widget host(City value)=>MultiBlocProvider(providers:[BlocProvider.value(value:cityCubit),BlocProvider.value(value:appearance)],
      child:MaterialApp(theme:glassThemeData(Brightness.light),home:CityMapPage(city:value,onOpen:(_)=>fail('no full entry'))));
    await http.runWithClient(() async {
      await tester.pumpWidget(host(city));
      final map=find.byType(FlutterMap);
      final controller=tester.widget<FlutterMap>(map).mapController!;
      controller.move(const LatLng(9.46582,100.04538),18);
      await tester.pump(const Duration(milliseconds:350));await tester.pumpAndSettle();
      expect(find.text('Не удалось загрузить объекты.'),findsOneWidget);
      fails=false;
      await tester.tap(find.text('Повторить'));await tester.pumpAndSettle();
      final filter=find.byKey(const ValueKey('map-information-filter'));
      final outlines=find.byKey(const ValueKey('map-information-filter-outlines'));
      await tester.ensureVisible(outlines);await tester.pumpAndSettle();await tester.tap(outlines);await tester.pumpAndSettle();
      expect(find.text('В загруженной части нет совпадений. Приблизьте карту.'),findsOneWidget);
      final reads=requests.where((r)=>r.url.path=='/v1/map/features').length;
      await tester.ensureVisible(filter);await tester.pumpAndSettle();await tester.tap(filter);await tester.pumpAndSettle();
      final reset=find.byKey(const ValueKey('map-filter-reset'));
      await tester.tap(reset);await tester.pumpAndSettle();
      expect(find.text('Показать: 2'),findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('map-filter-show')));await tester.pumpAndSettle();
      await tester.tap(filter);await tester.pumpAndSettle();
      final list=find.byKey(const ValueKey('map-loaded-objects'));
      await tester.ensureVisible(list);await tester.pumpAndSettle();await tester.tap(list);await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('map-loaded-objects-list')),findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);await tester.pumpAndSettle();
      expect(requests.where((r)=>r.url.path=='/v1/map/features'),hasLength(reads));
      // A new successful viewport with no unknown removes an otherwise
      // invisible selected unknown category. Failed refresh keeps old data.
      final unknownChip=find.byKey(const ValueKey('map-information-filter-unknown'));
      await tester.ensureVisible(unknownChip);await tester.pumpAndSettle();await tester.tap(unknownChip);await tester.pumpAndSettle();
      fails=true;controller.move(const LatLng(9.48,100.06),18);await tester.pump(const Duration(milliseconds:350));await tester.pumpAndSettle();
      expect(find.text('Не удалось загрузить объекты. Последние данные сохранены.'),findsOneWidget);
      expect(unknownChip,findsOneWidget);
      fails=false;truncated=false;unknown=false;
      await tester.tap(find.text('Повторить'));await tester.pumpAndSettle();
      expect(unknownChip,findsNothing);
      expect(tester.widget<MapFilterBar>(find.byType(MapFilterBar)).snapshot.selection.isEmpty,isTrue);
      await tester.ensureVisible(outlines);await tester.pumpAndSettle();await tester.tap(outlines);await tester.pumpAndSettle();
      expect(find.text('Нет совпадений в загруженной области. Смените фильтры или район.'),findsOneWidget);
      // Same route widget receives a new city: filter state is not copied.
      await tester.pumpWidget(host(City.spb));await tester.pumpAndSettle();
      expect(tester.widget<MapFilterBar>(find.byType(MapFilterBar)).snapshot.selection.isEmpty,isTrue);
      expect(requests.where((r)=>r.method=='POST'),isEmpty);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());
    },()=>MockClient((r)async{
      requests.add(r);
      if(r.url.path=='/v1/map/features')return fails?http.Response('',503):
        fixture.jsonResponse({'truncated':truncated,'features':[_feature(0,true),if(unknown)_feature(1,null)]});
      return http.Response('',404);
    }));
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('$design NYC 320 vector credits never cover coverage or zoom controls', (tester) async {
      final catalog = {'cities': [City.spb.toJson(), {
        'id': 'nyc', 'name': 'Нью-Йорк', 'lat': 40.75, 'lon': -73.98,
        'zoom': 16, 'bounds': [-74.1, 40.6, -73.8, 40.9],
        'footprints': true, 'snapshot': '2026-12-29T00:00:00Z',
        'building_count': 100,
      }]};
      SharedPreferences.setMockInitialValues({
        'appearance.design': design, 'appearance.animations': false,
        'appearance.mapStyle': 'paper', 'location.cities': json.encode(catalog),
        'location.city': 'nyc',
      });
      await http.runWithClient(() async {
        await launch(tester, width: 320, loadCities: true, wrap: (child) =>
          MapBasemapSources(loader: (_) async => vt.Style(
            theme: const vt.ThemeReader().read({'version':8,'layers':[]}),
            providers: vt.TileProviders({'o':vt.MemoryVectorTileProvider(tiles:{})}),
          ), child: child));
        final bar = design == 'glass' ? find.byType(GlassTabBar) : find.byType(BottomNavigationBar);
        await tester.tap(find.descendant(of: bar, matching: find.text('Карта')));
        await tester.pump();
        for (var i = 0; i < 12; i++) await tester.pump(const Duration(milliseconds: 250));
        expect(tester.widget<CityMapPage>(find.byType(CityMapPage)).city.id, 'nyc');
        expect(find.byType(vt.VectorTileLayer), findsOneWidget);
        final controls = ['map-city-coverage', 'map-zoom-in', 'map-zoom-out'];
        final credits = ['map-credits'];
        for (final c in controls) {
          final target = find.byKey(ValueKey(c));
          expect(target.hitTestable(), findsOneWidget);
          expect(tester.getSize(target).height, greaterThanOrEqualTo(44), reason: c);
          expect(tester.getSize(target).width, greaterThanOrEqualTo(44), reason: c);
          for (final a in credits) {
            final credit = find.byKey(ValueKey(a));
            expect(credit.hitTestable(), findsOneWidget);
            expect(tester.getSize(credit).height, greaterThanOrEqualTo(44), reason: a);
            expect(tester.getSize(credit).width, greaterThanOrEqualTo(44), reason: a);
            expect(tester.getRect(target).overlaps(tester.getRect(credit)), isFalse,
              reason: '$c must stay above $a');
          }
        }
        // One short line over the map; the whole list of sources is one tap away.
        expect(tester.getSize(find.byKey(const ValueKey('map-credits'))).width, lessThan(240));
        expect(find.textContaining('OpenStreetMap'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('map-credits')));
        await tester.pumpAndSettle();
        for (final source in ['nyc', 'openfreemap', 'openmaptiles', 'osm']) {
          final row = find.byKey(ValueKey('map-credit-$source'));
          expect(row.hitTestable(), findsOneWidget, reason: source);
          expect(tester.getSize(row).height, greaterThanOrEqualTo(44), reason: source);
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('map-city-coverage')));
        await tester.pumpAndSettle();
        expect(find.byType(CityAdditionalInformation), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.drag(find.byKey(const ValueKey('map-city-coverage-scroll')), const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(find.text('Условия использования').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => MockClient((r) async {
        if (r.url.path == '/v1/cities') return fixture.jsonResponse(catalog);
        if (r.url.path == '/v1/city/houses') return fixture.jsonResponse({'houses':[], 'total':0});
        if (r.url.path == '/v1/map/features') return fixture.jsonResponse({'features':[]});
        return http.Response('', 404);
      }));
    });
  }

  for (final (design, width, dark) in [
    ('glass', 320.0, true), ('glass', 390.0, false),
    ('classic', 320.0, false), ('classic', 390.0, true),
  ]) {
    testWidgets('$design $width dark=$dark map filter local, both geometry types, keyboard labels, exact selection and city reset', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design, 'appearance.animations': false,
        'appearance.themeMode': dark ? 'dark' : 'light',
        'location.cities': json.encode(fixture.catalog), 'location.city': 'samui',
      });
      final calls = <http.Request>[];
      Completer<http.Response>? pendingRefresh;
      var canonicalChanged = false;
      http.Response viewport(String? city) => fixture.jsonResponse({
        'features': city == 'samui' ? [
          _feature(0,true), _feature(1,canonicalChanged), _feature(2,null),
          _feature(3,true,marker:true), _feature(4,false,marker:true),
          _feature(5,null,marker:true),
        ] : [],
      });
      await http.runWithClient(() async {
        await launch(tester, width: width, loadCities: true, wrap: (child) =>
          MapBasemapSources(loader: (asset) async {
            if(asset.contains('plan')) throw StateError('mock source unavailable');
            return vt.Style(
              theme: const vt.ThemeReader().read({'version':8,'layers':[]}),
              providers: vt.TileProviders({'o':vt.MemoryVectorTileProvider(tiles:{})}),
            );
          }, child: child));
        final bar = design == 'glass' ? find.byType(GlassTabBar) : find.byType(BottomNavigationBar);
        await tester.tap(find.descendant(of: bar, matching: find.text('Карта')));
        await tester.pumpAndSettle();
        final map = find.byType(FlutterMap);
        final controller = tester.widget<FlutterMap>(map).mapController!;
        controller.move(const LatLng(9.46582, 100.04538), 18);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        final originalZoom = controller.camera.zoom;
        final originalCenter = controller.camera.center;
        List<Polygon<String>> polygons() => tester.widget<MapContourLayer>(
          find.byType(MapContourLayer)).polygons;
        List<Marker> markers() => tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers;
        final rows = find.byKey(const ValueKey('map-loaded-objects-list'));
        final filter = find.byKey(const ValueKey('map-information-filter'));
        Future<void> toggle(String choice) async {
          final chip=find.byKey(ValueKey('map-information-filter-$choice'));
          await tester.ensureVisible(chip);
          await tester.pumpAndSettle();
          expect(chip.hitTestable(),findsOneWidget);
          await tester.tap(chip);
          await tester.pumpAndSettle();
        }
        Future<void> openFilters() async {
          await tester.ensureVisible(filter);await tester.pumpAndSettle();
          await tester.tap(filter);await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('map-filter-sheet-host')),findsOneWidget);
        }
        Future<void> apply(String choice) async {
          final selected=tester.widget<MapFilterBar>(find.byType(MapFilterBar)).snapshot.selection.categories;
          for(final item in selected.toList()) {
            if(item.name!=choice)await toggle(item.name);
          }
          if(choice!='all'&&!selected.any((item)=>item.name==choice))await toggle(choice);
        }
        final requestCount = calls.where((r) => r.url.path == '/v1/map/features').length;
        expect(polygons().length, 3);
        expect(markers().length, 3);
        expect(polygons().map((p) => p.borderColor).toSet(), hasLength(3));
        expect(polygons().map((p) => p.borderStrokeWidth).toSet(), hasLength(3));
        expect(find.text('Неизвестно'), findsOneWidget);
        expect(find.text('Без сведений'), findsOneWidget);
        await apply('withInfo');
        if(width==320) {
          final row=tester.getRect(find.byKey(const ValueKey('map-filter-row')));
          final peek=tester.getRect(find.byKey(const ValueKey('map-information-filter-outlines-appearance')));
          expect(peek.left,lessThan(row.right-5));
          expect(peek.right,greaterThan(row.right));
        }
        expect(polygons().single.hitValue, 'samui-osm-way-1144600396');
        expect(markers(), hasLength(1));
        expect(find.byKey(const ValueKey('feature-samui-osm-way-1144600399')), findsOneWidget);
        await toggle('outlines');
        expect(polygons().length,2);
        expect(markers(),hasLength(2));
        await openFilters();
        expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('map-filter-switch-withInfo'))).value,isTrue);
        expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('map-filter-switch-outlines'))).value,isTrue);
        expect(find.text('Показать: 4'),findsOneWidget);
        await tester.drag(find.byKey(const ValueKey('steria-sheet-detent')).hitTestable().first,const Offset(0,350));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('map-filter-sheet-host')),findsNothing);
        expect(polygons(),hasLength(2));expect(markers(),hasLength(2));
        await openFilters();
        expect(find.text('Показать: 4'),findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('map-filter-reset')));
        await tester.pumpAndSettle();
        expect(find.text('Показать: 6'),findsOneWidget);
        expect(polygons(),hasLength(3));
        await tester.tap(find.byKey(const ValueKey('map-filter-show')));
        await tester.pumpAndSettle();
        await apply('outlines');
        expect(polygons().single.hitValue, 'samui-osm-way-1144600397');
        expect(find.byKey(const ValueKey('feature-samui-osm-way-1144600400')), findsOneWidget);
        expect(find.byKey(const ValueKey('feature-samui-osm-way-1144600401')), findsNothing);
        expect(calls.where((r) => r.url.path == '/v1/map/features'), hasLength(requestCount));
        await openFilters();
        await tester.scrollUntilVisible(find.byKey(const ValueKey('map-loaded-objects')),80,
          scrollable:find.descendant(of:find.byKey(const ValueKey('map-filter-sheet-body')),matching:find.byType(Scrollable)));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('map-loaded-objects')));
        await tester.pumpAndSettle();
        expect(rows, findsOneWidget);
        expect(find.byKey(const ValueKey('map-list-samui-osm-way-1144600397')), findsOneWidget);
        expect(find.byKey(const ValueKey('map-list-samui-osm-way-1144600400')), findsOneWidget);
        expect(find.byKey(const ValueKey('map-list-samui-osm-way-1144600396')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('map-list-samui-osm-way-1144600397')));
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(find.byKey(const ValueKey('map-building-title'))).data, 'Дом 1');
        expect(find.byKey(const ValueKey('map-preview-details')), findsOneWidget);
        final selectedCenter = controller.camera.center;
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(controller.camera.zoom, originalZoom);
        expect(controller.camera.center, selectedCenter);
        final afterSelectionReads = calls.where((r) => r.url.path == '/v1/map/features').length;
        expect(afterSelectionReads, inInclusiveRange(requestCount, requestCount + (selectedCenter == originalCenter ? 0 : 1)));
        await apply('all');
        expect(polygons(), hasLength(3));
        expect(markers(), hasLength(3));
        expect(calls.where((r) => r.url.path == '/v1/map/features'), hasLength(afterSelectionReads));
        expect(calls.where((r) => r.method != 'GET'), isEmpty);
        if (design == 'classic' && width == 320) {
          final city = tester.element(find.byType(CityMapPage)).read<CityCubit>();
          int mapReads() => calls.where((r) => r.url.path == '/v1/map/features').length;
          final before = mapReads();
          city.notifyFeedChanged(); // ordinary return is not a new fact
          city.notifyCommittedBuildingFacts('samui','samui-osm-way-99999999','unrelated');
          await tester.pump(const Duration(milliseconds: 350));
          expect(mapReads(), before);
          pendingRefresh = Completer<http.Response>();
          city.notifyCommittedBuildingFacts('samui','samui-osm-way-1144600397','r1');
          city.notifyCommittedBuildingFacts('samui','samui-osm-way-1144600397','r1');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(mapReads(), before + 1);
          expect(polygons(), hasLength(3)); // prior viewport retained
          expect(find.text('Загружаем объекты…'), findsOneWidget);
          city.notifyCommittedBuildingFacts('samui','samui-osm-way-1144600397','r2');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(mapReads(), before + 1); // no overlapping fact refresh
          pendingRefresh!.complete(viewport('samui'));
          pendingRefresh = null;
          canonicalChanged = true;
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
          expect(mapReads(), before + 2);
          await apply('withInfo');
          expect(polygons().map((it)=>it.hitValue), contains('samui-osm-way-1144600397'));
          expect(polygons(), hasLength(2));
          expect(controller.camera.zoom, originalZoom);
          expect(controller.camera.center, selectedCenter);
          expect(calls.where((r) => r.method != 'GET'), isEmpty);
        }
        if (design == 'glass' && width == 390) {
          // The precise original corner must still be tappable even when
          // its visual contour is rounded. Tiles are all mocked below.
          await apply('outlines');
          final beforeStyleReads = calls.where((r) => r.url.path == '/v1/map/features').length;
          final beforeStyleCenter = controller.camera.center;
          final beforeStyleZoom = controller.camera.zoom;
          final originalRing = List<LatLng>.of(polygons().single.points);
          final appearance = tester.element(find.byType(CityMapPage)).read<AppearanceCubit>();
          await appearance.setMapStyle(SteriaMapStyle.paper);
          await tester.pump();
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 250));
          }
          expect(find.byType(vt.VectorTileLayer), findsOneWidget);
          expect(polygons().single.hitValue, 'samui-osm-way-1144600397');
          expect(polygons().single.points.length, greaterThan(originalRing.length));
          expect(polygons().single.borderColor, const Color(0xff7d6a52));
          expect(controller.camera.center, beforeStyleCenter);
          expect(controller.camera.zoom, beforeStyleZoom);
          expect(calls.where((r) => r.url.path == '/v1/map/features'), hasLength(beforeStyleReads));
          final oldLauncher=UrlLauncherPlatform.instance;
          final launcher=_MapCreditLauncher();
          UrlLauncherPlatform.instance=launcher;
          addTearDown(()=>UrlLauncherPlatform.instance=oldLauncher);
          await tester.tap(find.byKey(const ValueKey('map-credits')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('map-credit-openfreemap')));
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('map-credit-openmaptiles')));
          await tester.pump();
          expect(launcher.urls,['https://openfreemap.org/','https://www.openmaptiles.org/']);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          final originalCorner = originalRing.first;
          final point = LatLng(originalCorner.latitude + .0000001, originalCorner.longitude + .0000001);
          // The new medium sheet is taller; prior selection may have
          // moved the camera. Put the original unrounded corner in an
          // exposed map strip rather than accidentally tapping the status UI.
          final rect=tester.getRect(map);
          final current=controller.camera.latLngToScreenOffset(point);
          final desired=Offset(rect.width*.72,rect.height*.37);
          controller.move(controller.camera.screenOffsetToLatLng(rect.size.center(Offset.zero)+current-desired),controller.camera.zoom);
          await tester.pump(const Duration(milliseconds:350));await tester.pumpAndSettle();
          final global = tester.getTopLeft(map) + controller.camera.latLngToScreenOffset(point);
          await tester.tapAt(global);
          await tester.pumpAndSettle();
          expect(tester.widget<Text>(find.byKey(const ValueKey('map-building-title'))).data, 'Дом 1');
          expect(find.byKey(const ValueKey('map-preview-details')), findsOneWidget);
          final selectedPosition = controller.camera.center;
          await appearance.setMapStyle(SteriaMapStyle.osm);
          await tester.pumpAndSettle();
          expect(tester.widget<Text>(find.byKey(const ValueKey('map-building-title'))).data, 'Дом 1');
          expect(polygons().single.points, originalRing);
          expect(controller.camera.center, selectedPosition);
          // Adding a category keeps this exact selected contour. Removing
          // its last matching category dismisses the existing building sheet.
          await toggle('withInfo');expect(find.text('Дом 1'),findsOneWidget);
          await toggle('outlines');await tester.pumpAndSettle();
          expect(find.text('Дом 1'),findsNothing);
          await apply('outlines');
          final beforeFailureCenter=controller.camera.center;
          await appearance.setMapStyle(SteriaMapStyle.plan);
          for(var i=0;i<5;i++)await tester.pump(const Duration(milliseconds:100));
          expect(find.text(mapStyleUnavailable),findsOneWidget);
          expect(find.byType(TileLayer),findsOneWidget);
          expect(appearance.state.mapStyle,SteriaMapStyle.plan);
          expect(polygons().single.points,originalRing);
          expect(controller.camera.center,beforeFailureCenter);
          await appearance.setMapStyle(SteriaMapStyle.osm);
          await tester.pumpAndSettle();
          expect(calls.where((r) => r.method == 'POST'), isEmpty);
          expect(calls.where((r) => r.url.host == 'tiles.openfreemap.org'), isEmpty);
        }
        await apply('withInfo');
        await tester.tap(find.byKey(const ValueKey('city-selector')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Санкт-Петербург').last);
        await tester.pumpAndSettle();
        expect(tester.widget<CityMapPage>(find.byType(CityMapPage)).city.id, 'spb');
        expect(tester.widget<MapFilterBar>(find.byType(MapFilterBar)).snapshot.selection.isEmpty,isTrue);
        expect(find.byKey(const ValueKey('map-information-filter-unknown')),findsNothing);
        expect(tester.takeException(), isNull);
      }, () => MockClient((r) async {
        calls.add(r);
        if (r.url.path == '/v1/cities') return fixture.jsonResponse(fixture.catalog);
        if (r.url.path == '/v1/city/houses') return fixture.jsonResponse({'houses':[], 'total':0});
        if (r.url.path == '/v1/map/features') {
          if (pendingRefresh != null) return pendingRefresh!.future;
          return viewport(r.url.queryParameters['city']);
        }
        return http.Response('', 404);
      }));
    });
  }
}
