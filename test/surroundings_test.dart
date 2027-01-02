import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_house_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/ui/widgets/house_map.dart';
import 'package:steriaf/ui/widgets/house_surroundings.dart';

import 'launch.dart';

Map<String, dynamic> _json(String name, double lat, double lon) => {
      'r_name': name,
      'r_adress': '190000, г.Санкт-Петербург, Улица, дом 1, литера А',
      'r_architect': null,
      'r_style': null,
      'r_years_string': null,
      'lat': lat,
      'lon': lon,
    };

final _answer = {
  'house': _json('Исаакиевский собор', 59.934087, 30.306124),
  'nearby': [
    for (var i = 1; i <= 4; i++)
      {..._json('Сосед $i', 59.934087 + i * 0.0004, 30.3065), 'distance_m': i * 45},
    // One of the buildings on the home page, which has a photo.
    {..._json('Астория', 59.933044, 30.309121), 'distance_m': 1234},
  ],
};

/// Runs [body] with a backend that answers [status] and no map tiles.
Future<void> _withBackend(
  Future<void> Function(List<Uri> requests) body, {
  int Function()? status,
}) {
  final requests = <Uri>[];
  return http.runWithClient(
    () => body(requests),
    () => MockClient((request) async {
      if (request.url.path != '/v1/house/nearby') return http.Response('', 404);
      requests.add(request.url);
      return http.Response.bytes(
        utf8.encode(json.encode(_answer)),
        status?.call() ?? 200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }),
  );
}

Future<void> _show(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200,
      scrollable: find.byType(Scrollable).last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('house map keeps its tile provider when markers and density change',
      (tester) async {
    const house = HouseData(name: 'Дом', address: '', lat: 59.93, lon: 30.31);
    const neighbor = NearbyHouse(house: house, distance: 10);
    Future<void> draw(List<NearbyHouse> neighbors, double density) async {
      await tester.pumpWidget(MaterialApp(home: MediaQuery(
        data: MediaQueryData(devicePixelRatio: density),
        child: HouseMap(house: house, nearby: neighbors, accent: Colors.blue, onOpen: (_) {}),
      )));
      await tester.pumpAndSettle();
    }
    await draw([], 1);
    final initial = tester.widget<TileLayer>(find.byType(TileLayer));
    await draw([neighbor], 2);
    final updated = tester.widget<TileLayer>(find.byType(TileLayer));
    expect(updated.tileProvider, same(initial.tileProvider));
    expect(updated.resolvedRetinaMode, RetinaMode.simulation);
    expect(find.byType(HouseNumber), findsOneWidget);
    final marker = find.byKey(const ValueKey('nearby-map-marker-0'));
    expect(tester.getRect(marker).width, greaterThanOrEqualTo(44));
    expect(tester.getRect(marker).height, greaterThanOrEqualTo(44));
  });

  testWidgets('A house shows a map and opens its neighbours', (tester) async {
    await _withBackend((requests) async {
      await launch(tester);
      await tester.tap(find.text('Исаакиевский собор'));
      await tester.pumpAndSettle();
      await _show(tester, find.byType(HouseMap));
      expect(requests.single.queryParameters, {
        'address': 'Исаакиевская площадь, 4, Санкт-Петербург',
        'lat': '59.934087',
        'lon': '30.306124',
      });
      final map = tester.getRect(find.byType(HouseMap));
      final numbers =
          find.descendant(of: find.byType(HouseMap), matching: find.byType(HouseNumber));
      expect(numbers, findsNWidgets(5));
      for (final number in numbers.evaluate()) {
        expect(map.contains(tester.getCenter(find.byWidget(number.widget))), isTrue);
      }

      await _show(tester, find.text('Большая Морская улица, 39 · 1,2 км'));
      await tester.tap(find.text('Гостиница «Астория»'));
      await tester.pumpAndSettle();
      expect(find.byType(GlassHousePage), findsOneWidget);
      expect(find.byType(HouseImage), findsOneWidget);
      await _show(tester, find.byType(HouseMap));
      expect(requests, hasLength(2));

      await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
      await tester.pumpAndSettle();
      expect(find.text('Гостиница «Астория»'), findsOneWidget);
    });
  });

  testWidgets('The previous design has the map and the neighbours too',
      (tester) async {
    SharedPreferences.setMockInitialValues({'appearance.design': 'classic'});
    await _withBackend((requests) async {
      await launch(tester, width: 600);
      await tester.tap(find.text('Исаакиевский собор'));
      await tester.pumpAndSettle();
      await _show(tester, find.text('Сосед 1'));
      expect(find.byType(HouseMap), findsOneWidget);
      await tester.tap(find.text('Сосед 1'));
      await tester.pumpAndSettle();
      expect(tester.widget<HousePage>(find.byType(HousePage)).houseData.name,
          'Сосед 1');
    });
  });

  testWidgets('Without an answer the map stays and loading can be repeated',
      (tester) async {
    var status = 500;
    await _withBackend(status: () => status, (requests) async {
      await launch(tester);
      await tester.tap(find.text('Исаакиевский собор'));
      await tester.pumpAndSettle();
      final retry = find.textContaining('Повторить');
      await _show(tester, retry);
      expect(find.byType(HouseMap), findsOneWidget);
      expect(find.text('Сосед 1'), findsNothing);

      status = 200;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(retry, findsNothing);
      await _show(tester, find.text('На карте и рядом'));
      await _show(tester, find.text('Сосед 1'));
      expect(find.text('Сосед 1'), findsOneWidget);
    });
  });

  testWidgets('One finger scrolls the page, two fingers zoom the map',
      (tester) async {
    await _withBackend((requests) async {
      await launch(tester);
      await tester.tap(find.text('Исаакиевский собор'));
      await tester.pumpAndSettle();
      await _show(tester, find.byType(HouseMap));
      double zoom() => tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!
          .camera
          .zoom;
      double top() => tester.getTopLeft(find.byType(HouseMap)).dy;

      final startZoom = zoom(), startTop = top();
      await tester.timedDrag(find.byType(HouseMap), const Offset(0, 80),
          const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(zoom(), startZoom);
      expect(top(), greaterThan(startTop));

      final pinchTop = top();
      final center = tester.getCenter(find.byType(HouseMap));
      final a = await tester.startGesture(center - const Offset(0, 20), pointer: 7);
      final b = await tester.startGesture(center + const Offset(0, 20), pointer: 8);
      for (var i = 0; i < 5; i++) {
        await a.moveBy(const Offset(0, -8));
        await b.moveBy(const Offset(0, 8));
        await tester.pump();
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect(zoom(), greaterThan(startZoom + 0.5));
      expect(top(), pinchTop);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  test('Short addresses', () {
    for (final (address, short) in [
      ('191186, г.Санкт-Петербург, Невский проспект, дом 28, литера А', 'Невский проспект, 28'),
      ('Парашютная улица61 к4', 'Парашютная улица, 61 к4'),
      ('Санкт-Петербургулица Лидии Зверевой3 к1', 'улица Лидии Зверевой, 3 к1'),
      ('Исаакиевская площадь, 4', 'Исаакиевская площадь, 4'),
    ]) {
      expect(HouseData(name: '', address: address).shortAddress, short);
    }
  });

  test('Neighbours without a name are called by their address', () {
    const item = NearbyHouse(
      house: HouseData(name: 'Улица, дом 2', address: 'Улица, дом 2'),
      distance: 12,
    );
    expect(nearbyTitle(item), 'Улица, 2');
    expect(nearbySubtitle(item), '12 м');
  });

  test('Photos come with a building from the backend', () {
    final house = HouseData.fromJson({
      ..._json('Дом', 59.9, 30.3),
      'photo': {
        'url': '/v1/photo/0a1b',
        'page': 'https://commons.wikimedia.org/wiki/File:A.jpg',
        'author': 'Florstein',
        'license': 'CC BY-SA 4.0',
      },
    });
    expect(houseImage(house.photo!),
        const NetworkImage('${HouseRepository.baseUrl}/v1/photo/0a1b'));
    expect(house.photo!.credit, 'Florstein, CC BY-SA 4.0, Викисклад');
    expect(HouseData.fromJson(_json('Дом', 59.9, 30.3)).photo, isNull);
  });

  testWidgets('A card without a photo says so', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HouseImage(photo: null)));
    expect(find.text('Фото пока нет'), findsOneWidget);
  });
}
