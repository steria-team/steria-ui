import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/widgets/map_basemap.dart';
import 'package:steriaf/ui/widgets/house_map.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/map_style_settings.dart';
import 'package:steriaf/ui/widgets/map_style_visuals.dart';
import 'package:steriaf/ui/widgets/rounded_map_geometry.dart';

vt.Style _style([vt.VectorTileProvider? provider]) => vt.Style(
  theme: const vt.ThemeReader().read({'version': 8, 'layers': []}),
  providers: vt.TileProviders(provider == null ? {} : {'o': provider}),
);
class _Provider extends vt.VectorTileProvider {
  vt.TileResponse result = const vt.TileResponseNotFound();
  int disposed = 0;
  @override int get maximumZoom => 14;
  @override int get minimumZoom => 0;
  @override String get cacheKey => 'fixture';
  @override bool get cacheBytesToDisk => false;
  @override Future<vt.TileResponse> load(vt.TileKey tile, {vt.CancellationToken? cancellation}) async => result;
  @override void dispose() { disposed++; }
}
void main() {
  test('style storage defaults to OSM and survives all four choices', () async {
    SharedPreferences.setMockInitialValues({'appearance.mapStyle':'unknown'});
    final prefs=await SharedPreferences.getInstance();
    final c=AppearanceCubit(prefs);
    expect(c.state.mapStyle,SteriaMapStyle.osm);
    for(final style in SteriaMapStyle.values) {
      await c.setMapStyle(style);
      expect(c.state.mapStyle,style);
      final restored=AppearanceCubit(prefs);
      expect(restored.state.mapStyle,style);
      expect(restored.state.copyWith(themeMode:ThemeMode.dark).mapStyle,style);
      await restored.close();
    }
    await c.setMapStyle(SteriaMapStyle.osm);
    c.setDesign(AppDesign.classic);
    c.setThemeMode(ThemeMode.dark);
    await c.setAnimations(false);
    c.setGlassTint(.8);
    c.saveGlassTint();
    await Future<void>.delayed(Duration.zero);
    final loaded=await AppearanceCubit.load();
    expect(loaded.state.mapStyle,SteriaMapStyle.osm);
    expect(loaded.state.design,AppDesign.classic);
    expect(loaded.state.themeMode,ThemeMode.dark);
    expect(loaded.state.animations,isFalse);
    expect(loaded.state.glassTint,.8);
    await loaded.close();
    await c.close();
    final memory=AppearanceCubit();
    expect(memory.state.mapStyle,SteriaMapStyle.osm);
    await memory.setMapStyle(SteriaMapStyle.paper);
    expect(memory.state.mapStyle,SteriaMapStyle.paper);
    await memory.close();
  });
  test('all swatches and category colors exist; paper and legacy keep precise values', () {
    for(final style in SteriaMapStyle.values) {
      for(final dark in [false,true]) {
        expect(mapSwatch(style,dark).road, isA<Color>());
        for(final info in [true,false,null]) {
          final p=mapCategoryStyle(style,info,dark);
          expect(p.fill,inInclusiveRange(.1,.55));
          expect(p.stroke,greaterThan(0));
        }
      }
    }
    expect(mapCategoryStyle(SteriaMapStyle.paper,true,false).color,const Color(0xffb4512f));
    expect(mapCategoryStyle(SteriaMapStyle.osm,true,false).stroke,2.6);
    expect(mapStyleAsset(SteriaMapStyle.paper,true),'asset://lib/data/map_styles/paper-dark.json');
    expect(mapStyleAsset(SteriaMapStyle.plan,false),'asset://lib/data/map_styles/plan-light.json');
  });
  test('rounding is closed, immutable, preserves short edges and caches holes', () {
    const a=LatLng(55,37), b=LatLng(55,37.00001), c=LatLng(55.00001,37.00001), d=LatLng(55.00001,37);
    final ring=[a,b,c,d,a];
    final result=roundedMapRing(ring);
    expect(result.length,21);
    expect(result.first,result.last);
    expect(result, isNot(contains(b)));
    expect(ring,[a,b,c,d,a]);
    expect(()=>result.add(a),throwsUnsupportedError);
    expect(roundedMapRing([a,b]),[a,b]);
    final withDuplicate=[a,a,b,c,d,a];
    expect(roundedMapRing(withDuplicate),contains(a));
    final straight=[a,const LatLng(55,37.000005),b,c,d,a];
    expect(roundedMapRing(straight),contains(straight[1]));
    final hole=[const LatLng(55.000002,37.000002),const LatLng(55.000002,37.000004),const LatLng(55.000004,37.000004),const LatLng(55.000002,37.000002)];
    final parts=[[ring,hole]], cache=RoundedMapGeometry();
    final once=cache.forDisplay(parts);
    expect(once.single.length,2);
    expect(once.single[1].first,once.single[1].last);
    expect(identical(cache.forDisplay(parts),once),isTrue);
    expect(identical(cache.forDisplay([[ring,hole]]),once),isFalse);
  });
  test('tile fallback triggers only on error, wrapper does not dispose delegate', () async {
    final p=_Provider();var errors=0;
    final observed=FallbackTileProvider(p,()=>errors++);
    expect(observed.maximumZoom,14);
    expect(observed.minimumZoom,0);
    expect(observed.cacheKey,'fixture');
    expect(observed.cacheBytesToDisk,isFalse);
    for(final r in [const vt.TileResponseNotFound(),const vt.TileResponseCancelled(),vt.TileResponseData(Uint8List.fromList([1]))]) {
      p.result=r;
      expect(await observed.load(const vt.TileKey(0,0,0)),same(r));
    }
    expect(errors,0);
    p.result=vt.TileResponseError(StateError('network'));
    await observed.load(const vt.TileKey(0,0,0));
    expect(errors,1);
    observed.dispose();
    expect(p.disposed,0);
  });
  testWidgets('offline style selection UI at 320 and large text', (tester) async {
    tester.view.physicalSize=const Size(320,700);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final c=AppearanceCubit();addTearDown(c.close);
    await tester.pumpWidget(BlocProvider.value(value:c,child:MaterialApp(builder:(context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(textScaler:TextScaler.linear(1.5)),child:child!),home:const Scaffold(body:SingleChildScrollView(child:MapStyleSettings())))));
    await tester.tap(find.byKey(const ValueKey('map-style-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('map-style-paper')));
    await tester.pumpAndSettle();
    expect(c.state.mapStyle,SteriaMapStyle.paper);
    expect(tester.takeException(),isNull);
  });
  testWidgets('actual VectorTileLayer constructed with in-memory tiles, never network', (tester) async {
    final snapshots=<BasemapSnapshot>[];
    final p=vt.MemoryVectorTileProvider(tiles:{});
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:FlutterMap(
      options:const MapOptions(initialCenter:LatLng(55,37),initialZoom:14),
      children:[MapBasemap(style:SteriaMapStyle.paper,dark:false,legacyDark:false,onSnapshot:snapshots.add,
        loader:(_) async=>_style(p),legacyBuilder:()=>const Text('old'))],
    ))));
    await tester.pump();await tester.pump(const Duration(milliseconds:200));await tester.pump();
    expect(find.byType(vt.VectorTileLayer),findsOneWidget);
    expect(tester.widget<vt.VectorTileLayer>(find.byType(vt.VectorTileLayer)).labelMode, vt.LabelMode.tile);
    expect(snapshots.last.ready,isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
  testWidgets('nearby card uses current vector theme, retains marker identity and camera on fallback', (tester) async {
    final c=AppearanceCubit();await c.setMapStyle(SteriaMapStyle.paper);addTearDown(c.close);
    final assets=<String>[];
    const house=HouseData(name:'Main',address:'Main address',cityId:'nyc',lat:40.75,lon:-73.98);
    const near=HouseData(name:'Next',address:'Next address',cityId:'nyc',lat:40.7502,lon:-73.9802);
    HouseData? opened;
    Future<vt.Style> loader(String asset) async {
      assets.add(asset);
      if(asset.contains('plan')) throw StateError('mock offline');
      return _style(vt.MemoryVectorTileProvider(tiles:{}));
    }
    final oldScope=MapBasemapSources(loader:loader,child:const SizedBox());
    expect(MapBasemapSources(loader:loader,child:const SizedBox()).updateShouldNotify(oldScope),isFalse);
    expect(MapBasemapSources(loader:(_)async=>_style(),child:const SizedBox()).updateShouldNotify(oldScope),isTrue);
    await tester.pumpWidget(BlocProvider.value(value:c,child:MaterialApp(theme:ThemeData.dark(),home:Scaffold(body:MapBasemapSources(
      loader:loader,child:HouseMap(house:house,nearby:const [NearbyHouse(house:near,distance:25)],
        accent:Colors.green,onOpen:(h)=>opened=h))))));
    await tester.pump();await tester.pump(const Duration(milliseconds:200));await tester.pump();
    expect(assets.single,contains('paper-dark'));
    expect(find.byType(vt.VectorTileLayer),findsOneWidget);
    expect(tester.widget<vt.VectorTileLayer>(find.byType(vt.VectorTileLayer)).labelMode, vt.LabelMode.tile);
    expect(find.text('OpenFreeMap'),findsOneWidget);
    expect(find.text('© OpenMapTiles'),findsOneWidget);
    final controller=tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
    final center=controller.camera.center,zoom=controller.camera.zoom;
    await tester.tap(find.byKey(const ValueKey('nearby-map-marker-0')));
    expect(opened,same(near));
    await c.setMapStyle(SteriaMapStyle.plan);
    for (var i=0;i<5;i++) await tester.pump(const Duration(milliseconds:100));
    expect(assets.last,contains('plan-dark'));
    expect(find.text(mapStyleUnavailable),findsOneWidget);
    expect(find.byType(vt.VectorTileLayer),findsNothing);
    expect(find.byType(TileLayer),findsOneWidget);
    expect(controller.camera.center,center);expect(controller.camera.zoom,zoom);
    expect(c.state.mapStyle,SteriaMapStyle.plan);
    await tester.pumpWidget(const SizedBox());await tester.pump();
  });
  testWidgets('missing source and failed load fallback, saved choice unchanged', (tester) async {
    final snapshots=<BasemapSnapshot>[];
    Widget host(Future<vt.Style> Function(String) load) => MaterialApp(home:Scaffold(body:MapBasemap(style:SteriaMapStyle.paper,dark:false,legacyDark:false,onSnapshot:snapshots.add,loader:load,legacyBuilder:()=>const Text('old map'))));
    await tester.pumpWidget(host((_) async=>_style()));
    await tester.pump(); await tester.pump();
    expect(find.text('old map'),findsOneWidget);
    expect(basemapFailed(snapshots.last,SteriaMapStyle.paper,false),isTrue);
    expect(basemapFailed(snapshots.last,SteriaMapStyle.plan,false),isFalse);
    expect(basemapReady(null,SteriaMapStyle.paper,false),isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(host((_) async=>throw StateError('offline')));
    await tester.pump(); await tester.pump();
    expect(find.text('old map'),findsOneWidget);
    expect(snapshots.last.failed,isTrue);
  });
  testWidgets('style reused, switched with stale completion disposed, timeout fallback', (tester) async {
    final snapshots=<BasemapSnapshot>[]; final a=Completer<vt.Style>();
    final first=_Provider(), second=_Provider(), delayed=_Provider();
    var loads=0;
    Future<vt.Style> loader(String asset) {
      loads++;
      if(asset.contains('calm'))return a.future;
      return Future.value(_style(asset.contains('paper')?first:second));
    }
    Widget host(SteriaMapStyle style,{bool dark=false})=>MaterialApp(home:Scaffold(body:MapBasemap(style:style,dark:dark,legacyDark:dark,onSnapshot:snapshots.add,loader:loader,legacyBuilder:()=>const Text('old'),vectorBuilder:(_,__)=>const Text('new'))));
    await tester.pumpWidget(host(SteriaMapStyle.paper));await tester.pump();await tester.pump();
    expect(find.text('new'),findsOneWidget);
    expect(basemapReady(snapshots.last,SteriaMapStyle.paper,false),isTrue);
    await tester.pumpWidget(host(SteriaMapStyle.paper));expect(loads,1);
    await tester.pumpWidget(host(SteriaMapStyle.calm));await tester.pump();
    expect(first.disposed,1);
    await tester.pumpWidget(host(SteriaMapStyle.plan,dark:true));await tester.pump();await tester.pump();
    expect(find.text('new'),findsOneWidget);
    a.complete(_style(delayed));await tester.pump();
    expect(delayed.disposed,1);
    await tester.pumpWidget(host(SteriaMapStyle.osm,dark:true));await tester.pump();
    expect(second.disposed,1);
    expect(find.text('old'),findsOneWidget);
    final pending=Completer<vt.Style>();
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:MapBasemap(style:SteriaMapStyle.paper,dark:false,legacyDark:false,onSnapshot:snapshots.add,loader:(_)=>pending.future,legacyBuilder:()=>const Text('old')))));
    await tester.pump(const Duration(seconds:13));await tester.pump();
    expect(find.text('old'),findsOneWidget);
    final late=_Provider();
    pending.complete(_style(late));await tester.pump();
    expect(late.disposed,1);
  });
}
