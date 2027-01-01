import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:steriaf/ui/widgets/map_contour_layer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';

const _city = City(
  id: 'samui',
  name: 'Samui',
  lat: 9.5,
  lon: 100,
  zoom: 16,
  bounds: [99.8, 9.3, 100.2, 9.7],
  footprints: true,
);

List<List<double>> _ring(double x, double y, double radius, int sides) => [
  for (var i = 0; i <= sides; i++)
    [
      x + radius * math.cos((i % sides) * 2 * math.pi / sides),
      y + radius * math.sin((i % sides) * 2 * math.pi / sides),
    ],
];

Map<String, dynamic> _feature(int i) {
  final x = _city.lon + (i % 25 - 12) * .00032;
  final y = _city.lat + (i ~/ 25 - 10) * .00032;
  return {
    'type': 'Feature',
    'id': 'building-$i',
    'properties': {
      'name': 'Building $i', 'has_info': i.isEven,
      'has_meaningful_info': i.isEven,
    },
    'geometry': i % 5 == 0
        ? {
            'type': 'Point',
            'coordinates': [x, y],
          }
        : {
            'type': 'Polygon',
            'coordinates': [
              _ring(x, y, .00014, 32),
              if (i.isEven) _ring(x, y, .00005, 8).reversed.toList(),
            ],
          },
  };
}

http.Response _page(Iterable<int> indices) => http.Response(
  jsonEncode({'features': indices.map(_feature).toList()}),
  200,
);

void main() {
  testWidgets(
    'map keeps identical geometry across request states and replaces a new page',
    (tester) async {
      const benchmark = bool.fromEnvironment('MAP_BENCH');
      BuiltInMapCachingProvider.getOrCreateInstance(
        cacheDirectory: '.dart_tool/map_geometry_tiles',
        readOnly: true,
      );
      final boundary = GlobalKey();
      SharedPreferences.setMockInitialValues({
        'location.cities': json.encode({'cities':[City.spb.toJson(),_city.toJson()]}),
        'location.city':'samui',
      });
      final cities = await CityCubit.load();
      expect(cities.state.id, 'samui');
      addTearDown(cities.close);
      // Transparent tiles keep asynchronous decoding out of raster comparisons.
      final tile = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=',
      );
      var requests = 0;
      var replacing = false;
      var pending = Completer<http.Response>();
      final client = MockClient((request) async {
        if (request.method != 'GET') throw StateError('Unexpected write');
        if (request.url.host == 'tile.openstreetmap.org') {
          return http.Response.bytes(tile, 200);
        }
        if (request.url.path != '/v1/map/features') {
          throw StateError('Unexpected URL: ${request.url}');
        }
        requests++;
        if (!replacing) return _page(Iterable.generate(500));
        return pending.future;
      });
      List<Polygon<String>> polygons() => tester
          .widget<MapContourLayer>(find.byType(MapContourLayer))
          .polygons;
      List<Marker> markers() =>
          tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers;
      VoidCallback retry() => tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Повторить'))
          .onPressed!;

      Future<String> pixels() async => (await tester.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await render.toImage(pixelRatio: 1);
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          return sha256
              .convert(
                data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
              )
              .toString();
        } finally {
          image.dispose();
        }
      }))!;

      Future<void> show([ThemeData? theme]) => tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: BlocProvider.value(
            value: cities,
            child: MaterialApp(
              theme: theme,
              themeAnimationDuration: Duration.zero,
              home: CityMapPage(city: _city, onOpen: (_) {}),
            ),
          ),
        ),
      );
      await http.runWithClient(() async {
        await show();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        final original = polygons();
        final pins = markers();
        expect(original.length, 400);
        expect(pins.length, 100);
        // The same squares serve the next zoom: nothing is asked for again.
        final squares = requests;
        await tester.tap(find.byKey(const ValueKey('map-zoom-in')));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 350));
        expect(requests, squares);
        expect(polygons(), same(original));
        replacing = true;
        cities.notifyCommittedBuildingFacts('samui', 'building-312', 'next');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
        expect(find.text('Загружаем объекты…'), findsOneWidget);
        if (benchmark) {
          debugPrintSynchronously('MAP pixels loading=${await pixels()}');
          await tester.pump(const Duration(milliseconds: 120));
          debugPrintSynchronously('MAP pixels loading120=${await pixels()}');
          await tester.pump(const Duration(milliseconds: 240));
          debugPrintSynchronously('MAP pixels loading360=${await pixels()}');
        }
        pending.complete(http.Response('', 503));
        await tester.pump();
        await tester.pump();
        expect(
          find.textContaining('Последние данные сохранены.'),
          findsOneWidget,
        );
        if (benchmark)
          debugPrintSynchronously('MAP pixels failed=${await pixels()}');

        final times = <int>[];
        var newPolygons = 0, newMarkers = 0;
        var previousPolygons = polygons();
        var previousMarkers = markers();
        void countReplacements() {
          final nextPolygons = polygons();
          final nextMarkers = markers();
          for (var i = 0; i < nextPolygons.length; i++) {
            if (!identical(previousPolygons[i], nextPolygons[i])) newPolygons++;
          }
          for (var i = 0; i < nextMarkers.length; i++) {
            if (!identical(previousMarkers[i], nextMarkers[i])) newMarkers++;
          }
          previousPolygons = nextPolygons;
          previousMarkers = nextMarkers;
        }

        // Time complete UI pumps, excluding finders, comparisons and raster capture.
        final warmup = benchmark ? 8 : 0;
        final samples = benchmark ? 40 : 1;
        for (var i = -warmup; i < samples; i++) {
          pending = Completer<http.Response>();
          final start = retry();
          final response = http.Response('', 503);
          final watch = Stopwatch()..start();
          start();
          await tester.pump();
          watch.stop();
          if (i >= 0) countReplacements();
          watch.start();
          pending.complete(response);
          await tester.pump();
          await tester.pump();
          watch.stop();
          if (i >= 0) {
            countReplacements();
            times.add(watch.elapsedMicroseconds);
          }
        }
        final perRound = (requests - squares) ~/ (1 + warmup + samples);
        expect(perRound, greaterThan(0));
        expect(requests, squares + perRound * (1 + warmup + samples));
        expect(polygons(), orderedEquals(original));
        for (var i = 0; i < pins.length; i++) {
          final pin = markers()[i], before = pins[i];
          final button = pin.child as IconButton,
              oldButton = before.child as IconButton;
          expect(
            [
              pin.point,
              pin.width,
              pin.height,
              button.key,
              button.tooltip,
              (button.icon as Icon).icon,
              (button.icon as Icon).color,
            ],
            [
              before.point,
              before.width,
              before.height,
              oldButton.key,
              oldButton.tooltip,
              (oldButton.icon as Icon).icon,
              (oldButton.icon as Icon).color,
            ],
          );
        }
        if (benchmark) {
          times.sort();
          debugPrintSynchronously(
            'MAP samples=$samples newPolygons=$newPolygons newMarkers=$newMarkers '
            'median_us=${(times[19] + times[20]) / 2} p90_us=${times[35]}',
          );
        } else {
          expect(newPolygons, 0);
          expect(newMarkers, 0);
          expect(polygons(), same(original));
          expect(markers(), same(pins));
        }

        pending = Completer<http.Response>();
        await tester.tap(find.text('Повторить'));
        await tester.pump();
        pending.complete(_page([312, 315]));
        await tester.pumpAndSettle();
        expect(find.text('Повторить'), findsNothing);
        final building = polygons().single;
        final expected = original.singleWhere(
          (p) => p.hitValue == 'building-312',
        );
        expect(building.points, expected.points);
        expect(building.holePointsList, expected.holePointsList);
        expect(
          [
            building.hitValue,
            building.color,
            building.borderColor,
            building.borderStrokeWidth,
          ],
          [
            expected.hitValue,
            expected.color,
            expected.borderColor,
            expected.borderStrokeWidth,
          ],
        );
        expect(
          (markers().single.child as IconButton).key,
          const ValueKey('feature-building-315'),
        );
        expect(find.byTooltip('Building 315 · Контур без сведений'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        if (benchmark)
          debugPrintSynchronously('MAP pixels replaced=${await pixels()}');
        final dark = ThemeData.dark();
        await show(dark);
        await tester.pumpAndSettle();
        expect(polygons().single.borderColor, const Color(0xff5ee5c4));
        expect(
          polygons().single.color,
          const Color(0xff5ee5c4).withValues(alpha: .55),
        );
        expect(
          ((markers().single.child as IconButton).icon as Icon).color,
          const Color(0xffb4bfcc),
        );
        if (benchmark)
          debugPrintSynchronously('MAP pixels dark=${await pixels()}');

        final map = find.byType(FlutterMap);
        Future<void> tapPoint(LatLng point) async {
          final camera = tester.widget<FlutterMap>(map).mapController!.camera;
          await tester.tapAt(
            tester.getTopLeft(map) + camera.latLngToScreenOffset(point),
          );
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
        }

        await tapPoint(const LatLng(9.50064, 100)); // centre of the hole
        expect(find.text('Подробнее'), findsNothing);
        await tapPoint(const LatLng(9.50064, 100.00010)); // inside the outline
        expect(find.text('Building 312'), findsOneWidget);
        await tester.fling(find.byKey(const ValueKey('steria-sheet-detent')), const Offset(0, 300), 1200);
        await tester.pumpAndSettle();
        expect(find.text('Подробнее'), findsNothing);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Building 315 · Контур без сведений'));
        await tester.pumpAndSettle();
        expect(find.text('Подробнее'), findsOneWidget);
        expect(find.text('Building 315'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }, () => client);
    },
  );
}
