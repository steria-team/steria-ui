import 'dart:convert';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:steriaf/api/owner_http.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/map/map_filter_model.dart';
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/ui/widgets/map_building_read.dart';
import 'package:steriaf/ui/widgets/map_home_art.dart';
import 'package:steriaf/ui/widgets/map_home_landmarks.dart';
import 'package:steriaf/ui/widgets/map_home_marker_layer.dart';

const _isaac = 'spb-osm-relation-3229838';
const _center = LatLng(59.934, 30.306);
CityFeature _feature(
  String id, {
  String name = '',
  double x = 0,
  bool? info = true,
  String address = '',
  bool point = false,
}) {
  final lon = _center.longitude + x;
  return CityFeature(
    id: id,
    name: name,
    address: address,
    source: 'osm',
    hasInfo: true,
    hasMeaningfulInfo: info,
    point: point ? _center : null,
    rings: point
        ? const []
        : [
            [
              [
                LatLng(59.9339, lon - .0001),
                LatLng(59.9341, lon - .0001),
                LatLng(59.9341, lon + .0001),
                LatLng(59.9339, lon + .0001),
                LatLng(59.9339, lon - .0001),
              ],
            ],
          ],
  );
}

void main() {
  test('only exact footprints get the bundled art and source', () {
    final place = mapHomeLandmark('spb', _isaac)!;
    expect(place.photo!.asset, endsWith('saint_isaac.jpg'));
    expect(place.photo!.credit, contains('Florstein'));
    expect(mapHomeLandmark('msk', _isaac), isNull);
    expect(mapHomeLandmark('spb', 'spb-osm-relation-3229839'), isNull);
    expect(
      mapHomeLandmark('msk', 'msk-osm-relation-3334755')?.title,
      'Большой театр',
    );
    expect(mapHomeLandmark('nyc', 'nyc-oti-778052')?.art, MapHomeArt.tower);
    expect(
      mapHomeLandmark('bangkok', 'bangkok-osm-way-23482275')?.art,
      MapHomeArt.temple,
    );
  });
  test(
    'pin uses the largest outer box and ignores closing vertex and holes',
    () {
      final point = _feature('p', point: true), poly = _feature('a');
      expect(mapHomeAnchor(point), _center);
      final target = CityFeature(
        id: 'mix',
        name: '',
        source: '',
        hasInfo: false,
        rings: [
          [],
          [
            [_center],
          ],
          [
            poly.rings.first.first,
            [const LatLng(20, 40)],
          ],
          [
            [_center],
          ],
        ],
      );
      expect(
        mapHomeAnchor(target)!.longitude,
        closeTo(_center.longitude, 1e-9),
      );
      expect(mapHomeAnchor(target)!.latitude, closeTo(_center.latitude, 1e-9));
    },
  );

  late CityCubit cities;
  late AppearanceCubit cubit;
  CityFeature? selected;
  setUp(() {
    cities = CityCubit();
    cubit = AppearanceCubit();
    selected = null;
  });
  tearDown(() => cubit.close());
  tearDown(() => cities.close());
  Future<void> draw(
    WidgetTester tester,
    List<CityFeature> features, {
    MapFilterSelection selection = const MapFilterSelection.empty(),
    String? selectedId,
    LatLng? selectedPoint,
    String city = 'spb',
    MapBuildingReadCache? cache,
    MapController? controller,
  }) async {
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: cubit),
          BlocProvider.value(value: cities),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: FlutterMap(
              mapController: controller,
              options: const MapOptions(
                initialCenter: _center,
                initialZoom: 16,
              ),
              children: [
                MapHomeMarkerLayer(
                  cityId: city,
                  features: features,
                  selectedId: selectedId,
                  selectedPoint: selectedPoint,
                  selection: selection,
                  cache: cache,
                  onSelected: (value) => selected = value,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a legacy pin reserves space without guessing a contour ID', (
    tester,
  ) async {
    await draw(tester, [_feature(_isaac)], selectedPoint: _center);
    expect(find.byType(MapHomeDrawing), findsNothing);
    await draw(tester, [_feature(_isaac)]);
    expect(find.byType(MapHomeDrawing), findsOneWidget);
  });
  testWidgets('unmeasured startup viewport lays out no markers', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.shrink(
            child: FlutterMap(
              children: [
                MapHomeMarkerLayer(
                  cityId: 'spb',
                  features: [_feature(_isaac)],
                  selection: const MapFilterSelection.empty(),
                  selectedId: null,
                  onSelected: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byType(MapHomeDrawing), findsNothing);
  });
  testWidgets(
    'only visible polygons, correct category and exact identity on tap',
    (tester) async {
      final winner = _feature(_isaac);
      final others = [
        _feature('minor', name: 'Рядом', info: false),
        _feature('point', name: 'Точка', point: true),
        _feature('no-title', info: null),
        _feature('far', name: 'Далеко', x: .1),
        _feature('named', name: 'Площадь', address: 'Улица, 2', x: .004),
        _feature('duplicate', name: 'Площадь', x: -.004),
        _feature('address', address: 'Подъезд', x: -.004),
        const CityFeature(
          id: 'broken',
          name: 'broken',
          source: '',
          hasInfo: false,
          rings: [[]],
        ),
        winner,
      ];
      await draw(tester, others);
      expect(find.text('Исаакиевский собор'), findsOneWidget);
      expect(find.text('Площадь'), findsNWidgets(2));
      expect(find.text('Рядом'), findsNothing);
      expect(find.text('Далеко'), findsNothing);
      expect(find.text('Точка'), findsNothing);
      await tester.tap(find.text('Исаакиевский собор'));
      await tester.pumpAndSettle();
      expect(identical(selected, winner), isTrue);
      await draw(tester, others, selectedId: _isaac);
      expect(find.text('Исаакиевский собор'), findsNothing);
      await draw(
        tester,
        others,
        selection: MapFilterSelection([MapInfoCategory.outlines]),
      );
      expect(find.text('Рядом'), findsOneWidget);
      expect(find.byType(MapHomeDrawing), findsOneWidget);
      await cubit.setHomeLabels(false);
      await tester.pump();
      expect(find.text('Рядом'), findsNothing);
      expect(find.byType(MapHomeDrawing), findsOneWidget);
      await cubit.setHomeMarkers(MapHomeMarkers.none);
      await tester.pump();
      expect(find.byType(MapHomeDrawing), findsNothing);
      await draw(tester, []);
    },
  );
  testWidgets(
    'dense overlap remains bounded, pan moves anchors and all styles paint',
    (tester) async {
      final map = MapController();
      addTearDown(map.dispose);
      await draw(tester, [
        for (var i = 0; i < 1500; i++) _feature('p$i', name: 'Номер $i'),
      ], controller: map);
      expect(find.byType(MapHomeDrawing), findsOneWidget);
      map.move(const LatLng(59.934, 30.30601), 16);
      await tester.pump();
      map.move(const LatLng(59.934, 30.4), 16);
      await tester.pump();
      expect(find.byType(MapHomeDrawing), findsNothing);
      await tester.pumpWidget(
        MaterialApp(
          home: Wrap(
            children: [
              for (final art in MapHomeArt.values) MapHomeDrawing(art),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'asset only on the exact building, fall back to drawing and filter just markers',
    (tester) async {
      await cubit.setHomeMarkers(MapHomeMarkers.photos);
      await draw(tester, [
        _feature(_isaac),
        _feature('nearby', name: 'Сосед', x: .004),
      ]);
      expect(
        find.byTooltip('Florstein, CC BY-SA 4.0, Викисклад'),
        findsOneWidget,
      );
      expect(find.byType(MapHomeDrawing), findsOneWidget);
      await cubit.setHomePhotosOnly(true);
      await tester.pump();
      expect(find.text('Сосед'), findsNothing);
      expect(find.byType(Image), findsOneWidget);
      await cubit.setHomeMarkers(MapHomeMarkers.illustrations);
      await tester.pump();
      expect(find.byType(MapHomeDrawing), findsOneWidget);
      expect(find.text('Сосед'), findsNothing);
    },
  );
  testWidgets('cap the rendered targets even on a very large dense screen', (
    tester,
  ) async {
    await cubit.setHomeLabels(false);
    final many = List.generate(100, (i) {
      final f = _feature(
        'block$i',
        name: 'Здание $i',
        x: ((i % 10) - 4.5) * .0017,
      );
      final offset = (i ~/ 10 - 4.5) * .00072;
      return CityFeature(
        id: f.id,
        name: f.name,
        hasInfo: true,
        source: 'osm',
        rings: [
          [
            [
              for (final p in f.rings.first.first)
                LatLng(p.latitude + offset, p.longitude),
            ],
          ],
        ],
      );
    });
    await draw(tester, many);
    expect(find.byType(MapHomeDrawing), findsNWidgets(48));
  });
  testWidgets(
    'exact cache, no uncached backend reads, stale media disappears on revoke',
    (tester) async {
      const id = 'msk-osm-way-431';
      final policy = OwnerAccessTransport(
        origin: Uri.parse(HouseRepository.baseUrl),
        currentSession: () => 's',
        onDenied: () {},
      );
      expect(policy.confirmGuest('s'), isTrue);
      final old = OwnerAccessTransport.active;
      OwnerAccessTransport.active = policy;
      addTearDown(() {
        OwnerAccessTransport.active = old;
      });
      final cache = MapBuildingReadCache();
      final hash = sha256
          .convert(utf8.encode('msk/$id'))
          .toString()
          .substring(0, 16);
      final controller = MapBuildingReadController(
        debounce: Duration.zero,
        cache: cache,
        read: (city, id) async => FeatureDetail({
          'city': city,
          'id': id,
          'house': {
            'city_id': city,
            'feature_id': id,
            'photo': {
              'url': '/v1/photo/msk-$hash',
              'author': 'Автор',
              'license': 'CC0',
              'page': 'https://commons.wikimedia.org/wiki/File:Example.jpg',
            },
          },
        }),
      );
      addTearDown(controller.dispose);
      controller.select(
        const HouseData(
          cityId: 'msk',
          featureId: id,
          address: 'Улица',
          name: 'Название',
        ),
      );
      await tester.pump(Duration.zero);
      await tester.pump();
      final photo = cache.cachedPhoto('msk', id)!;
      expect(cache.cachedPhoto('nyc', id), isNull);
      await cubit.setHomeMarkers(MapHomeMarkers.photos);
      final items = [_feature(id, name: 'Название')];
      await draw(tester, items, city: 'msk', cache: cache);
      expect(find.byType(Image), findsNothing);
      final provider = houseImage(photo);
      final key = await provider.obtainKey(ImageConfiguration.empty);
      final recorder = ui.PictureRecorder();
      Canvas(recorder);
      final img = recorder.endRecording().toImageSync(4, 4);
      PaintingBinding.instance.imageCache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: img))),
      );
      await tester.pump();
      await tester.pump();
      await draw(tester, items, city: 'msk', cache: cache);
      expect(find.byType(Image), findsOneWidget);
      final cachedImage = tester.widget<Image>(find.byType(Image));
      cities.storeFeed('msk', [
        HouseData(
          cityId: 'msk',
          featureId: id,
          name: 'Название',
          address: 'Улица',
          photo: photo,
        ),
        HouseData(
          cityId: 'spb',
          featureId: id,
          name: 'Другой город',
          address: 'Улица',
          photo: photo,
        ),
        const HouseData(
          cityId: 'msk',
          name: 'Без идентификатора',
          address: 'Улица',
        ),
      ]);
      await draw(tester, items, city: 'msk');
      expect(find.byType(Image), findsOneWidget);
      policy.revoke();
      await draw(tester, items, city: 'msk', cache: cache);
      expect(find.byType(Image), findsNothing);
      cache.invalidate('msk', id, 'revision');
      expect(cache.cachedPhoto('msk', id), isNull);
      PaintingBinding.instance.imageCache.evict(key);
      // Simulate eviction after building the widget, before Image resolves it.
      await tester.pumpWidget(MaterialApp(home: Center(child: cachedImage)));
      await tester.pumpAndSettle();
      expect(find.byType(MapHomeDrawing), findsOneWidget);
    },
  );
}
