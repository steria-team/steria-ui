import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_http.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/city_sheet_shell.dart';
import 'package:steriaf/ui/widgets/map_basemap.dart';
import 'package:steriaf/ui/widgets/map_home_art.dart';
import 'package:steriaf/ui/widgets/map_overview_landmarks.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';

import 'launch.dart';
import 'map_tab_test.dart' show samui, jsonResponse;

const _buildingId = 'samui-osm-way-90001';
const _buildingName = 'Точное здание у храма';
final _place = samuiOverviewLandmarks.first;
final _buildingPoint = LatLng(
  _place.point.latitude - .001,
  _place.point.longitude + .0009,
);
final _catalog = {
  'cities': [City.spb.toJson(), samui],
};
Finder _map() => find.descendant(
  of: find.byType(CityMapPage),
  matching: find.byType(FlutterMap),
);
Finder _key(String key) => find.byKey(ValueKey(key));
MapController _controller(WidgetTester tester) =>
    tester.widget<FlutterMap>(_map()).mapController!;
CityCubit _cities(WidgetTester tester) =>
    tester.element(_map()).read<CityCubit>();

class _Scenario {
  final requests = <http.Request>[];
  bool buildings = false;

  Future<void> run(
    WidgetTester tester,
    Future<void> Function() check, {
    String design = 'glass',
    double width = 390,
    String theme = 'light',
    double scale = 1,
    String style = 'osm',
    Widget Function(Widget)? wrap,
  }) async {
    BuiltInMapCachingProvider.getOrCreateInstance(
      cacheDirectory: '.dart_tool/samui_review_tiles',
      readOnly: true,
    );
    SharedPreferences.setMockInitialValues({
      'location.cities': jsonEncode(_catalog),
      'location.city': 'samui',
      'appearance.design': design,
      'appearance.mapHome': true,
      'appearance.mapStyle': style,
      'appearance.themeMode': theme,
      'appearance.animations': false,
    });
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(() {
      OwnerAccessTransport.active?.revoke();
      OwnerAccessTransport.active = null;
    });
    await http.runWithClient(
      () async {
        await launch(tester, width: width, loadCities: true, wrap: wrap);
        await check();
        expect(requests.where((r) => r.method != 'GET'), isEmpty);
        expect(
          requests.where((r) => r.url.path.contains('samui-place-')),
          isEmpty,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
      () => MockClient((r) async {
        requests.add(r);
        switch (r.url.path) {
          case '/v1/cities':
            return jsonResponse(_catalog);
          case '/v1/map/features':
            final x = _buildingPoint.longitude, y = _buildingPoint.latitude;
            return jsonResponse({
              'features': [
                if (buildings)
                  {
                    'type': 'Feature',
                    'id': _buildingId,
                    'properties': {
                      'name': _buildingName,
                      'source': 'fixture',
                      'has_meaningful_info': true,
                    },
                    'geometry': {
                      'type': 'Polygon',
                      'coordinates': [
                        [
                          [x - .00012, y - .00012],
                          [x + .00012, y - .00012],
                          [x + .00012, y + .00012],
                          [x - .00012, y + .00012],
                          [x - .00012, y - .00012],
                        ],
                      ],
                    },
                  },
              ],
            });
          case '/v1/feature/$_buildingId':
            return jsonResponse({
              'city': 'samui',
              'id': _buildingId,
              'name': _buildingName,
              'address': 'Точный адрес, 1',
              'lat': _buildingPoint.latitude,
              'lon': _buildingPoint.longitude,
              'sources': [],
            });
          default:
            return http.Response('', 404);
        }
      }),
    );
  }
}

Future<void> _openPlace(
  WidgetTester tester, [
  MapOverviewLandmark? item,
]) async {
  final target = item ?? _place;
  final drawing = find.descendant(
    of: _key('map-overview-marker-${target.id}'),
    matching: find.byType(MapHomeDrawing),
  );
  expect(drawing, findsOneWidget);
  await tester.tapAt(tester.getCenter(drawing));
  await tester.pumpAndSettle();
  expect(
    find.text(
      'Метка места. Чтобы посмотреть отдельное здание, приблизьте карту и выберите его контур.',
    ),
    findsOneWidget,
  );
  expect(find.text('OpenStreetMap'), findsOneWidget);
}

void main() {
  for (final config in [
    for (final design in ['glass', 'classic'])
      for (final width in [320.0, 390.0])
        for (final theme in ['light', 'dark'])
          for (final scale in [1.0, 1.7])
            (design: design, width: width, theme: theme, scale: scale),
  ]) {
    testWidgets(
      '${config.design} ${config.width} ${config.theme} ${config.scale} fallback banner clears all five icons and labels',
      (tester) async {
        final s = _Scenario();
        await s.run(
          tester,
          () async {
            final status = tester.getRect(_key('map-status-pane'));
            expect(_key('map-basemap-retry'), findsOneWidget);
            final retry = tester.getRect(_key('map-basemap-retry'));
            final message = tester.getRect(find.text(mapStyleUnavailable));
            final screen = Rect.fromLTWH(0, 0, config.width, 844);
            expect(screen.contains(status.topLeft), isTrue);
            expect(status.bottom, lessThan(screen.bottom));
            expect(message.width, greaterThan(150));
            expect(retry.height, greaterThanOrEqualTo(44));
            expect(_key('map-basemap-retry').hitTestable(), findsOneWidget);
            if (config.width == 320 || config.scale == 1.7) {
              expect(retry.top, greaterThanOrEqualTo(message.bottom));
            }
            for (final key in ['map-home-search', 'geo-nearby', 'geo-locate', 'map-credits']) {
              final control = _key(key);
              expect(control, findsWidgets);
              expect(tester.getRect(control.first).overlaps(status), isFalse, reason: key);
              expect(control.first.hitTestable(), findsOneWidget, reason: key);
            }
            final placed = <Rect>[];
            for (final place in samuiOverviewLandmarks) {
              final marker = _key('map-overview-marker-${place.id}');
              expect(marker, findsOneWidget, reason: '${place.title}; status=$status, '
                'anchor=${_controller(tester).camera.latLngToScreenOffset(place.point)}, '
                'screen=$screen');
              final icon = _key('map-overview-icon-${place.id}');
              final label = find.descendant(
                of: marker,
                matching: find.text(place.title),
              );
              expect(label, findsOneWidget);
              expect(
                tester.getRect(icon).overlaps(status),
                isFalse,
                reason: '${place.title} icon overlaps $status',
              );
              expect(
                tester.getRect(label).overlaps(status),
                isFalse,
                reason: '${place.title} label overlaps $status',
              );
              final pair = [tester.getRect(icon), tester.getRect(label)];
              for (final rect in pair) {
                expect(placed.any(rect.overlaps), isFalse, reason: '${place.title} overlaps another place');
                expect(rect.left, greaterThanOrEqualTo(0), reason: place.title);
                expect(rect.top, greaterThanOrEqualTo(0), reason: place.title);
                expect(rect.right, lessThanOrEqualTo(config.width), reason: place.title);
                expect(rect.bottom, lessThanOrEqualTo(844), reason: place.title);
              }
              placed.addAll(pair);
            }
          },
          design: config.design,
          width: config.width,
          theme: config.theme,
          scale: config.scale,
          style: 'calm',
          wrap: (child) => MapBasemapSources(
            loader: (_) => Future.error(StateError('fixture outage')),
            child: child,
          ),
        );
      },
    );
  }

  testWidgets(
    'keyboard reaches Places from map filters and opens exact source sheet',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final s = _Scenario();
      await s.run(tester, () async {
        Future<void> activate(Finder target) async {
          bool focused() {
            final node = FocusManager.instance.primaryFocus?.context;
            if (node == null) return false;
            final element = tester.element(target);
            var match = identical(node, element);
            node.visitAncestorElements((parent) {
              match = identical(parent, element);
              return !match;
            });
            return match;
          }

          for (var n = 0; n < 30 && !focused(); n++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pumpAndSettle();
          }
          expect(focused(), isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
        }

        await activate(_key('map-home-filters'));
        final places = _key('map-filter-places');
        await tester.ensureVisible(places);
        await tester.pumpAndSettle();
        expect(tester.getSemantics(places).label, contains('Места на карте'));
        await activate(places);
        expect(find.text('Места на карте'), findsOneWidget);
        for (final place in samuiOverviewLandmarks) {
          expect(_key('overview-place-list-${place.id}'), findsOneWidget);
        }
        await activate(_key('overview-place-list-${_place.id}'));
        expect(find.text('Места на карте'), findsNothing);
        expect(find.text(_place.title), findsWidgets);
        expect(find.text('OpenStreetMap'), findsOneWidget);
        expect(find.text('Приблизить на карте'), findsOneWidget);
        expect(
          s.requests.where((r) => r.url.path.startsWith('/v1/feature/')),
          isEmpty,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Приблизить на карте'), findsNothing);
      });
      semantics.dispose();
    },
  );
  for (final config in [
    (design: 'glass', width: 390.0, theme: 'light', scale: 1.0),
    (design: 'classic', width: 320.0, theme: 'dark', scale: 1.5),
  ]) {
    testWidgets(
      '${config.design} ${config.width} ${config.theme} overview keeps five places below detail threshold',
      (tester) async {
        final s = _Scenario();
        await s.run(
          tester,
          () async {
            final map = _controller(tester);
            expect(map.camera.zoom, lessThan(15));
            expect(_key('samui-overview'), findsNothing);
            expect(_key('samui-overview-places'), findsNothing);
            for (final district in ['Ламай', 'Чавенг', 'Банграк', 'Остров']) {
              expect(_key('samui-area-$district'), findsNothing);
            }
            final gap = tester.getTopLeft(_key('geo-locate')).dy -
                tester.getBottomLeft(_key('map-zoom-out')).dy;
            expect(gap, inInclusiveRange(0, 30));
            expect(
              s.requests.where((r) => r.url.path == '/v1/map/features'),
              isEmpty,
            );
            for (final place in samuiOverviewLandmarks) {
              expect(
                _key('map-overview-marker-${place.id}'),
                findsOneWidget,
                reason: place.title,
              );
              expect(map.camera.visibleBounds.contains(place.point), isTrue);
            }
            // Tap the visible icon, not the broad marker container or its label.
            await _openPlace(tester);
            expect(
              s.requests.where((r) => r.url.path.startsWith('/v1/feature/')),
              isEmpty,
            );
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
            expect(find.text('Приблизить на карте'), findsNothing);
            await _openPlace(tester, samuiOverviewLandmarks[1]);
            expect(find.text(samuiOverviewLandmarks[1].title), findsWidgets);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
          },
          design: config.design,
          width: config.width,
          theme: config.theme,
          scale: config.scale,
        );
      },
    );
  }

  testWidgets(
    'saved Samui camera survives design remount and zoom returns to overview',
    (tester) async {
      final s = _Scenario();
      await s.run(tester, () async {
        const center = LatLng(9.46582, 100.04539);
        _controller(tester).move(center, 16.8);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        final appearance = tester.element(_map()).read<AppearanceCubit>();
        appearance.setDesign(AppDesign.classic);
        await tester.pumpAndSettle();
        expect(_controller(tester).camera.center, center);
        expect(_controller(tester).camera.zoom, 16.8);
        for (var i = 0; i < 2; i++) {
          await tester.tap(_key('map-zoom-out'));
          await tester.pumpAndSettle();
        }
        await tester.pump(const Duration(milliseconds: 350));
        expect(_controller(tester).camera.zoom, lessThan(15));
        expect(_cities(tester).mapPosition('samui')!.zoom, lessThan(15));
      });
    },
  );

  testWidgets(
    'explicit place zoom exposes exact contour; next place retires medium building',
    (tester) async {
      final s = _Scenario()..buildings = true;
      await s.run(tester, () async {
        await _openPlace(tester);
        await tester.tap(find.text('Приблизить на карте'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(_controller(tester).camera.zoom, 16.8);
        expect(
          s.requests.where((r) => r.url.path == '/v1/map/features'),
          isNotEmpty,
        );
        final origin = tester.getTopLeft(_map());
        final point = _controller(tester).camera
            .latLngToScreenOffset(_buildingPoint);
        await tester.tapAt(origin + point);
        await tester.pump(const Duration(milliseconds: 151));
        await tester.pumpAndSettle();
        final session = CitySheetScope.maybeOf(tester.element(_map()))!
            .coordinator
            .building!;
        expect(session.active, isTrue);
        expect(session.current!.seed.featureId, _buildingId);
        expect(session.sheet.detent, SteriaSheetDetent.medium);
        expect(
          s.requests.where((r) => r.url.path == '/v1/feature/$_buildingId'),
          hasLength(1),
        );
        await _openPlace(tester);
        expect(
          session.active,
          isFalse,
          reason:
              'The place sheet must not stack over an active building sheet',
        );
        expect(find.text('Приблизить на карте'), findsOneWidget);
      });
    },
  );

  for (final change in ['city', 'access']) {
    testWidgets('$change change retires stale place zoom action', (
      tester,
    ) async {
      final s = _Scenario();
      await s.run(tester, () async {
        if (change == 'access') {
          final policy = OwnerAccessTransport(
            origin: Uri.parse('https://fixture.invalid'),
            currentSession: () => 'owner',
            onDenied: () {},
          );
          policy.confirmVerifiedOwner('owner');
          OwnerAccessTransport.active = policy;
        }
        await _openPlace(tester);
        final before = _controller(tester).camera;
        if (change == 'city') {
          await _cities(tester).choose(City.spb);
          await tester.pumpAndSettle();
        } else {
          OwnerAccessTransport.active!.revoke();
        }
        final zoom = find.text('Приблизить на карте');
        if (zoom.evaluate().isNotEmpty) {
          await tester.tap(zoom);
          await tester.pumpAndSettle();
        }
        expect(_cities(tester).state.id, change == 'city' ? 'spb' : 'samui');
        if (change == 'access') {
          expect(_controller(tester).camera.center, before.center);
          expect(_controller(tester).camera.zoom, before.zoom);
        } else {
          expect(_controller(tester).camera.center.latitude, greaterThan(50));
        }
      });
    });
  }

  testWidgets('fallback retry preserves a selected exact building and filter', (tester) async {
    final s = _Scenario()..buildings = true;
    final recovery = Completer<vt.Style>();
    var loads = 0;
    await s.run(tester, () async {
      await _openPlace(tester);
      await tester.tap(find.text('Приблизить на карте'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(_key('map-home-filters'));
      await tester.pumpAndSettle();
      final filter = _key('map-filter-switch-withInfo');
      await tester.ensureVisible(filter);
      await tester.tap(filter);
      await tester.pumpAndSettle();
      await tester.ensureVisible(_key('map-filter-show'));
      await tester.tap(_key('map-filter-show'));
      await tester.pumpAndSettle();
      final beforeFilter = _cities(tester).mapFilter('samui');
      expect(beforeFilter, isNot('all'));
      final map = _controller(tester);
      await tester.tapAt(tester.getTopLeft(_map()) + map.camera.latLngToScreenOffset(_buildingPoint));
      await tester.pump(const Duration(milliseconds: 151));
      await tester.pumpAndSettle();
      final session = CitySheetScope.maybeOf(tester.element(_map()))!.coordinator.building!;
      expect(session.current!.seed.featureId, _buildingId);
      final before = map.camera;
      final retry = _key('map-basemap-retry');
      expect(retry.hitTestable(), findsOneWidget);
      await tester.tap(retry);
      await tester.pump();
      expect(tester.widget<TextButton>(retry).onPressed, isNull);
      expect(loads, 2);
      expect(find.byType(TileLayer), findsOneWidget);
      recovery.complete(vt.Style(theme: const vt.ThemeReader().read({'version': 8, 'layers': []}),
          providers: vt.TileProviders({'o': vt.MemoryVectorTileProvider(tiles: {})})));
      await tester.pumpAndSettle();
      expect(retry, findsNothing);
      expect(map.camera.center, before.center);
      expect(map.camera.zoom, before.zoom);
      expect(_cities(tester).mapFilter('samui'), beforeFilter);
      expect(session.current!.seed.featureId, _buildingId);
      expect(session.active, isTrue);
      expect(tester.element(_map()).read<AppearanceCubit>().state.mapStyle, SteriaMapStyle.calm);
      expect(s.requests.where((r) => r.url.path == '/v1/feature/$_buildingId'), hasLength(1));
    }, style: 'calm', wrap: (child) => MapBasemapSources(
      loader: (_) {loads++; return loads == 1 ? Future.error(StateError('fixture outage')) : recovery.future;},
      child: child,
    ));
  });

  testWidgets(
    'root basemap retry retains overview camera and loading is single-flight',
    (tester) async {
      final s = _Scenario(), recovery = Completer<vt.Style>();
      var loads = 0;
      await s.run(
        tester,
        () async {
          final map = _controller(tester), before = map.camera;
          final retry = _key('map-basemap-retry');
          expect(retry, findsOneWidget);
          await tester.tap(retry);
          await tester.pump();
          expect(find.text('Восстанавливаем стиль карты…'), findsOneWidget);
          expect(tester.widget<TextButton>(retry).onPressed, isNull);
          expect(find.byType(TileLayer), findsOneWidget);
          expect(loads, 2);
          recovery.complete(
            vt.Style(
              theme: const vt.ThemeReader().read({'version': 8, 'layers': []}),
              providers: vt.TileProviders({
                'o': vt.MemoryVectorTileProvider(tiles: {}),
              }),
            ),
          );
          await tester.pump();
          await tester.pump();
          expect(retry, findsNothing);
          expect(map.camera.center, before.center);
          expect(map.camera.zoom, before.zoom);
          expect(
            tester.element(_map()).read<AppearanceCubit>().state.mapStyle,
            SteriaMapStyle.calm,
          );
          for (final place in samuiOverviewLandmarks) {
            expect(_key('map-overview-marker-${place.id}'), findsOneWidget);
          }
        },
        style: 'calm',
        wrap: (child) => MapBasemapSources(
          loader: (_) {
            loads++;
            return loads == 1
                ? Future.error(StateError('fixture outage'))
                : recovery.future;
          },
          child: child,
        ),
      );
    },
  );
}
