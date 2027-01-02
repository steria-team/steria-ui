import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/house_map.dart';
import 'package:steriaf/ui/widgets/map_basemap.dart';

vt.Style style([vt.VectorTileProvider? provider]) => vt.Style(
  theme: const vt.ThemeReader().read({'version': 8, 'layers': []}),
  providers: vt.TileProviders({
    'o': provider ?? vt.MemoryVectorTileProvider(tiles: {}),
  }),
);

class _TrackedProvider extends vt.VectorTileProvider {
  int disposed = 0;
  @override
  int get maximumZoom => 14;
  @override
  int get minimumZoom => 0;
  @override
  String get cacheKey => 'retry-fixture';
  @override
  bool get cacheBytesToDisk => false;
  @override
  Future<vt.TileResponse> load(
    vt.TileKey tile, {
    vt.CancellationToken? cancellation,
  }) async => const vt.TileResponseNotFound();
  @override
  void dispose() => disposed++;
}

class _HeldClient extends http.BaseClient {
  final pending = Completer<http.StreamedResponse>();
  final requests = <http.BaseRequest>[];
  int closed = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requests.add(request);
    if (closed > 0) return Future.error(http.ClientException('closed'));
    return pending.future;
  }

  @override
  void close() {
    closed++;
    if (requests.isNotEmpty && !pending.isCompleted) {
      pending.completeError(http.ClientException('closed'));
    }
  }
}

class _ReadyClient extends http.BaseClient {
  int closed = 0;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path == '/planet') {
      return http.StreamedResponse(
        Stream.value(
          utf8.encode(
            jsonEncode({
              'tiles': ['https://map-fixture.invalid/{z}/{x}/{y}.pbf'],
              'minzoom': 0,
              'maxzoom': 14,
            }),
          ),
        ),
        200,
      );
    }
    return http.StreamedResponse(const Stream.empty(), 404);
  }

  @override
  void close() => closed++;
}

void main() {
  testWidgets(
    'retry is explicit, single-flight and retains the raster until ready',
    (tester) async {
      final snapshots = <BasemapSnapshot>[];
      final recovery = Completer<vt.Style>();
      var loads = 0;
      Future<vt.Style> loader(String _) {
        loads++;
        if (loads == 1) return Future.error(StateError('offline'));
        return recovery.future;
      }

      Widget host(int retry) => MaterialApp(
        home: MapBasemap(
          style: SteriaMapStyle.calm,
          dark: false,
          legacyDark: false,
          retryGeneration: retry,
          onSnapshot: snapshots.add,
          loader: loader,
          legacyBuilder: () => const Text('raster'),
          vectorBuilder: (_, __) => const Text('vector'),
        ),
      );
      await tester.pumpWidget(host(0));
      await tester.pump();
      await tester.pump();
      expect(snapshots.last.failed, isTrue);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpWidget(host(0));
      expect(loads, 1, reason: 'No automatic retry after fallback or rebuild');
      await tester.pumpWidget(host(1));
      await tester.pump();
      expect(loads, 2);
      expect(find.text('raster'), findsOneWidget);
      expect(snapshots.last, (
        style: SteriaMapStyle.calm,
        dark: false,
        ready: false,
        failed: false,
      ));
      await tester.pumpWidget(host(2));
      expect(
        loads,
        2,
        reason: 'Extra retry signals cannot overlap the active attempt',
      );
      recovery.complete(style());
      await tester.pump();
      await tester.pump();
      expect(find.text('vector'), findsOneWidget);
      expect(snapshots.last.ready, isTrue);
      await tester.pumpWidget(host(3));
      expect(loads, 2, reason: 'A healthy map does not refetch its style');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'default style HTTP is closed on timeout and late failure cannot change fallback',
    (tester) async {
      final client = _HeldClient();
      final snapshots = <BasemapSnapshot>[];
      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: MapBasemap(
              style: SteriaMapStyle.calm,
              dark: false,
              legacyDark: false,
              onSnapshot: snapshots.add,
              legacyBuilder: () => const Text('raster'),
            ),
          ),
        );
        // The bundled asset and optional native cache are real async IO;
        // let the TileJSON reach the held client before advancing time.
        for (var i = 0; i < 20 && client.requests.isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(client.requests, hasLength(1));
        expect(
          client.requests.single.url.toString(),
          'https://tiles.openfreemap.org/planet',
        );
        expect(client.requests.single.headers['authorization'], isNull);
        await tester.pump(const Duration(seconds: 13));
        await tester.pump();
        expect(client.closed, 1);
        expect(find.text('raster'), findsOneWidget);
        expect(snapshots.last.failed, isTrue);
        await tester.pumpWidget(const SizedBox());
        expect(
          client.closed,
          1,
          reason: 'Timeout releases and forgets the owned HTTP client',
        );
      }, () => client);
    },
  );

  testWidgets(
    'failed and timed-out retries stay bounded; a late success is discarded',
    (tester) async {
      final snapshots = <BasemapSnapshot>[];
      final pending = Completer<vt.Style>();
      var loads = 0;
      Widget host(int retry) => MaterialApp(
        home: MapBasemap(
          style: SteriaMapStyle.calm,
          dark: false,
          legacyDark: false,
          retryGeneration: retry,
          onSnapshot: snapshots.add,
          loader: (_) {
            loads++;
            return loads < 3
                ? Future.error(StateError('offline'))
                : pending.future;
          },
          legacyBuilder: () => const Text('raster'),
          vectorBuilder: (_, __) => const Text('vector'),
        ),
      );
      await tester.pumpWidget(host(0));
      await tester.pump();
      await tester.pump();
      await tester.pumpWidget(host(1));
      await tester.pump();
      await tester.pump();
      expect(loads, 2);
      expect(snapshots.last.failed, isTrue);
      await tester.pumpWidget(host(2));
      await tester.pump(const Duration(seconds: 13));
      await tester.pump();
      expect(find.text('raster'), findsOneWidget);
      expect(snapshots.last.failed, isTrue);
      final late = _TrackedProvider();
      pending.complete(style(late));
      await tester.pump();
      await tester.pump();
      expect(late.disposed, 1);
      expect(find.text('vector'), findsNothing);
      await tester.pump(const Duration(minutes: 1));
      expect(loads, 3);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final change in ['theme', 'style', 'dispose']) {
    testWidgets(
      'a $change change retires the recovering source and its late result',
      (tester) async {
        final pending = Completer<vt.Style>();
        final late = _TrackedProvider();
        var loads = 0;
        Widget host(
          int retry, {
          bool dark = false,
          SteriaMapStyle value = SteriaMapStyle.calm,
        }) => MaterialApp(
          home: MapBasemap(
            style: value,
            dark: dark,
            legacyDark: dark,
            retryGeneration: retry,
            onSnapshot: (_) {},
            loader: (_) {
              loads++;
              if (loads == 1) return Future.error(StateError('offline'));
              if (loads == 2) return pending.future;
              return Future.value(style());
            },
            legacyBuilder: () => const Text('raster'),
            vectorBuilder: (_, __) => const Text('vector'),
          ),
        );
        await tester.pumpWidget(host(0));
        await tester.pump();
        await tester.pump();
        await tester.pumpWidget(host(1));
        await tester.pumpWidget(
          change == 'dispose'
              ? const SizedBox()
              : host(
                  1,
                  dark: change == 'theme',
                  value: change == 'style'
                      ? SteriaMapStyle.osm
                      : SteriaMapStyle.calm,
                ),
        );
        await tester.pump();
        await tester.pump();
        pending.complete(style(late));
        await tester.pump();
        await tester.pump();
        expect(late.disposed, 1);
        expect(
          find.text('vector'),
          change == 'theme' ? findsOneWidget : findsNothing,
        );
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final stop in ['style', 'dispose']) {
    testWidgets(
      'default style HTTP is closed when $stop retires the pending load',
      (tester) async {
        final client = _HeldClient();
        await http.runWithClient(() async {
          Widget host(SteriaMapStyle value) => MaterialApp(
            home: MapBasemap(
              style: value,
              dark: false,
              legacyDark: false,
              onSnapshot: (_) {},
              legacyBuilder: () => const Text('raster'),
            ),
          );
          await tester.pumpWidget(host(SteriaMapStyle.calm));
          await tester.pumpWidget(
            stop == 'style' ? host(SteriaMapStyle.osm) : const SizedBox(),
          );
          await tester.pump();
          expect(client.closed, 1);
          await tester.pumpWidget(const SizedBox());
        }, () => client);
      },
    );
  }

  testWidgets(
    'ready public source keeps its client for glyphs and releases it with the style',
    (tester) async {
      final clients = <_ReadyClient>[];
      final snapshots = <BasemapSnapshot>[];
      await http.runWithClient(
        () async {
          Widget host(SteriaMapStyle value) => MaterialApp(
            home: MapBasemap(
              style: value,
              dark: false,
              legacyDark: false,
              onSnapshot: snapshots.add,
              legacyBuilder: () => const Text('raster'),
              vectorBuilder: (_, __) => const Text('vector'),
            ),
          );
          await tester.pumpWidget(host(SteriaMapStyle.calm));
          for (var i = 0; i < 30 && snapshots.every((s) => !s.ready); i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          expect(find.text('vector'), findsOneWidget);
          expect(clients.first.closed, 0);
          await tester.pumpWidget(host(SteriaMapStyle.osm));
          await tester.pump();
          expect(clients.every((c) => c.closed == 1), isTrue);
          await tester.pumpWidget(const SizedBox());
        },
        () {
          final client = _ReadyClient();
          clients.add(client);
          return client;
        },
      );
    },
  );

  testWidgets(
    'nearby retry keeps camera, selection and preference; loading disables the control',
    (tester) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final appearance = AppearanceCubit();
      await appearance.setMapStyle(SteriaMapStyle.calm);
      addTearDown(appearance.close);
      final recovery = Completer<vt.Style>();
      var loads = 0;
      const house = HouseData(
        name: 'Exact',
        address: '1',
        cityId: 'samui',
        lat: 9.56,
        lon: 100.05,
      );
      await tester.pumpWidget(
        BlocProvider.value(
          value: appearance,
          child: MaterialApp(
            theme: ThemeData.dark(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(1.5)),
              child: child!,
            ),
            home: Scaffold(
              body: MapBasemapSources(
                loader: (_) {
                  loads++;
                  return loads == 1
                      ? Future.error(StateError('offline'))
                      : recovery.future;
                },
                child: HouseMap(
                  house: house,
                  nearby: const [],
                  accent: Colors.blue,
                  onOpen: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      final map = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!;
      final center = map.camera.center, zoom = map.camera.zoom;
      final retry = find.byKey(const ValueKey('nearby-map-style-retry'));
      await tester.tap(retry);
      await tester.pump();
      expect(find.text('Восстанавливаем стиль карты…'), findsOneWidget);
      expect(tester.widget<TextButton>(retry).onPressed, isNull);
      expect(
        tester.getRect(retry).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(FlutterMap)).bottom),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(TileLayer), findsOneWidget);
      expect(map.camera.center, center);
      expect(map.camera.zoom, zoom);
      recovery.complete(style());
      await tester.pump();
      await tester.pump();
      expect(find.byType(vt.VectorTileLayer), findsOneWidget);
      expect(retry, findsNothing);
      expect(map.camera.center, center);
      expect(map.camera.zoom, zoom);
      expect(appearance.state.mapStyle, SteriaMapStyle.calm);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
