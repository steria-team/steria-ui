import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city_identity.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/map/map_filter_model.dart';
import 'package:steriaf/ui/widgets/map_home_art.dart';
import 'package:steriaf/ui/widgets/map_home_landmarks.dart';
import 'package:steriaf/ui/widgets/map_home_marker_layer.dart';
import 'package:steriaf/ui/widgets/map_overview_landmarks.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _Launcher extends UrlLauncherPlatform {
  final urls = <String>[];
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    urls.add(url);
    return true;
  }
}

void main() {
  test(
    'all five places retain sourced identities without inventing buildings',
    () {
      expect(samuiOverviewLandmarks, hasLength(5));
      expect(samuiOverviewLandmarks.map((p) => p.id).toSet(), hasLength(5));
      for (final item in samuiOverviewLandmarks) {
        expect(item.cityId, 'samui');
        expect(CityIdentity.isExactFeature('samui', item.id), isFalse);
        expect(mapHomeLandmark('samui', item.id), isNull);
        expect(Uri.parse(item.source).host, 'www.openstreetmap.org');
        expect(item.point.latitude, inInclusiveRange(9.53, 9.58));
        expect(item.point.longitude, inInclusiveRange(100.03, 100.07));
      }
      expect(samuiOverviewLandmarks[3].art, MapHomeArt.airport);
      expect(samuiOverviewLandmarks[3].additionalSource, contains('VTSM'));
    },
  );

  late AppearanceCubit appearance;
  MapOverviewLandmark? selected;
  setUp(() {
    appearance = AppearanceCubit();
    selected = null;
  });
  tearDown(() => appearance.close());

  Future<void> draw(
    WidgetTester tester, {
    double width = 390,
    double scale = 1,
    Brightness brightness = Brightness.light,
    String city = 'samui',
    List<MapOverviewLandmark> places = samuiOverviewLandmarks,
    List<CityFeature> features = const [],
    LatLng? selectedPoint,
    MapFilterSelection selection = const MapFilterSelection.empty(),
    MapController? controller,
  }) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      BlocProvider.value(
        value: appearance,
        child: MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 844),
              textScaler: TextScaler.linear(scale),
            ),
            child: Scaffold(
              body: FlutterMap(
                mapController: controller,
                options: MapOptions(
                  initialCenter: const LatLng(9.554, 100.05),
                  initialZoom: 13,
                  initialCameraFit: CameraFit.coordinates(
                    coordinates: samuiOverviewLandmarks
                        .map((p) => p.point)
                        .toList(),
                    padding: const EdgeInsets.fromLTRB(70, 170, 70, 300),
                    maxZoom: 14.4,
                  ),
                ),
                children: [
                  MapHomeMarkerLayer(
                    cityId: city,
                    features: features,
                    selection: selection,
                    selectedId: null,
                    selectedPoint: selectedPoint,
                    overviewLandmarks: places,
                    markerPadding: const EdgeInsets.fromLTRB(8, 136, 8, 223),
                    onOverviewSelected: (item) => selected = item,
                    onSelected: (_) =>
                        fail('A site must not select an architectural record'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 1.7]) {
      for (final brightness in Brightness.values) {
        testWidgets(
          '$width / text$scale / $brightness shows five sites with exact pointer targets',
          (tester) async {
            final semantics = tester.ensureSemantics();

            await draw(
              tester,
              width: width,
              scale: scale,
              brightness: brightness,
            );
            for (final site in samuiOverviewLandmarks) {
              expect(find.text(site.title), findsOneWidget);
              final icon = find.byKey(ValueKey('map-overview-icon-${site.id}'));
              final center = tester.getCenter(icon);
              await tester.tapAt(center);
              await tester.pumpAndSettle();
              expect(identical(selected, site), isTrue, reason: site.title);
            }
            expect(tester.takeException(), isNull);
            semantics.dispose();
          },
        );
      }
    }
  }
  testWidgets(
    'overview survives empty buildings and filters, respects display preferences',
    (tester) async {
      await draw(
        tester,
        selection: MapFilterSelection([MapInfoCategory.withInfo]),
      );
      expect(find.byType(MapHomeDrawing), findsNWidgets(5));
      await appearance.setHomeLabels(false);
      await tester.pumpAndSettle();
      expect(find.text('Ват Пхра Яй'), findsNothing);
      expect(find.byType(MapHomeDrawing), findsNWidgets(5));
      await appearance.setHomeMarkers(MapHomeMarkers.photos);
      await tester.pumpAndSettle();
      expect(find.byType(MapHomeDrawing), findsNWidgets(5));
      await appearance.setHomePhotosOnly(true);
      await tester.pumpAndSettle();
      expect(find.byType(MapHomeDrawing), findsNothing);
      await appearance.setHomePhotosOnly(false);
      await appearance.setHomeMarkers(MapHomeMarkers.none);
      await tester.pumpAndSettle();
      expect(find.byType(MapHomeDrawing), findsNothing);
    },
  );
  testWidgets('city isolation, duplicate identity and invisible sites', (
    tester,
  ) async {
    await draw(tester, city: 'spb');
    expect(find.byType(MapHomeDrawing), findsNothing);
    await draw(
      tester,
      places: [...samuiOverviewLandmarks, samuiOverviewLandmarks.first],
    );
    expect(find.byType(MapHomeDrawing), findsNWidgets(5));
    final map = MapController();
    addTearDown(map.dispose);
    await tester.pumpWidget(const SizedBox());
    await draw(tester, controller: map);
    map.move(const LatLng(9.3, 100), 13);
    await tester.pumpAndSettle();
    expect(find.byType(MapHomeDrawing), findsNothing);
  });
  testWidgets(
    'site sheet opens no source without a tap and returns zoom only explicitly',
    (tester) async {
      final launcher = _Launcher(), old = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = old);
      var zooms = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                child: const Text('Open'),
                onPressed: () => showOverviewLandmark(
                  context,
                  samuiOverviewLandmarks[3],
                  onZoom: () => zooms++,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Аэропорт Самуи'), findsOneWidget);
      expect(find.textContaining('Метка места.'), findsOneWidget);
      expect(launcher.urls, isEmpty);
      expect(zooms, 0);
      await tester.tap(find.text('OpenStreetMap'));
      await tester.pumpAndSettle();
      expect(launcher.urls, [samuiOverviewLandmarks[3].source]);
      await tester.tap(find.text('Авиационные данные Таиланда'));
      await tester.pumpAndSettle();
      expect(launcher.urls.last, samuiOverviewLandmarks[3].additionalSource);
      await tester.tap(find.text('Приблизить на карте'));
      await tester.pumpAndSettle();
      expect(zooms, 1);
      expect(find.text('Аэропорт Самуи'), findsNothing);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(zooms, 1);
      expect(find.text('Аэропорт Самуи'), findsNothing);
    },
  );
  testWidgets(
    'place list exposes named targets and returns the exact place by keyboard',
    (tester) async {
      final semantics = tester.ensureSemantics();
      MapOverviewLandmark? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                child: const Text('Places'),
                onPressed: () async {
                  result = await showOverviewLandmarkList(
                    context,
                    samuiOverviewLandmarks,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Places'));
      await tester.pumpAndSettle();
      for (final item in samuiOverviewLandmarks) {
        final tile = find.byKey(ValueKey('overview-place-list-${item.id}'));
        expect(tester.getSize(tile).height, greaterThanOrEqualTo(44));
        expect(tester.getSemantics(tile).label, contains(item.title));
        expect(tester.getSemantics(tile).label, contains('место на карте'));
      }
      final firstFocus = Focus.of(
        tester.element(find.text(samuiOverviewLandmarks.first.title)),
      );
      for (var i = 0; i < 8 && !firstFocus.hasFocus; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(firstFocus.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(identical(result, samuiOverviewLandmarks.first), isTrue);
      expect(find.text('Места на карте'), findsNothing);
      await tester.tap(find.text('Places'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(samuiOverviewLandmarks.last.title));
      await tester.pumpAndSettle();
      expect(identical(result, samuiOverviewLandmarks.last), isTrue);
      semantics.dispose();
    },
  );
  testWidgets('an empty place list is honest and Escape returns no place', (
    tester,
  ) async {
    MapOverviewLandmark? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              child: const Text('Places'),
              onPressed: () async {
                result = await showOverviewLandmarkList(context, const []);
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Places'));
    await tester.pumpAndSettle();
    expect(find.text('В этой подборке пока нет мест.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('Места на карте'), findsNothing);
  });
}
