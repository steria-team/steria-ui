// Local-only compiled Web fixture using the real production app bootstrap,
// real controls/labels and deterministic style failure/recovery. No providers.
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/main.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/map_basemap.dart';
import 'package:steriaf/ui/widgets/map_home_marker_layer.dart';
import 'package:steriaf/ui/widgets/map_overview_landmarks.dart';
import 'package:web/web.dart' as web;

const _origin = 'https://steria-fixture.invalid';
final _catalog = {'cities': [City.spb.toJson(), {
  'id': 'samui', 'name': 'Самуи', 'lat': 9.512, 'lon': 100.005, 'zoom': 12,
  'bounds': [99.89, 9.4, 100.13, 9.62], 'footprints': true,
}]};
final _recovery = Completer<vt.Style>();
var _loads = 0;
final _bad = <String>[], _errors = <String>[], _reads = <String>[];

http.Response _json(Object value) => http.Response.bytes(
  utf8.encode(jsonEncode(value)), 200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
final _tile = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a9RsAAAAASUVORK5CYII=');

Future<http.Response> _reply(http.Request request) async {
  final uri = request.url;
  if (request.method != 'GET') {
    _bad.add('${request.method} ${uri.path}');
    return http.Response('', 403);
  }
  if (uri.host == 'tile.openstreetmap.org') {
    return http.Response.bytes(_tile, 200, headers: {'content-type': 'image/png'});
  }
  if (uri.origin != _origin) {
    _bad.add('Unexpected source ${uri.origin}');
    return http.Response('', 403);
  }
  _reads.add(uri.path);
  switch (uri.path) {
    case '/v1/auth': return _json({'providers': ['yandex'], 'guest_read_only': true});
    case '/v1/auth/owner': return _json({'owner': true});
    case '/v1/cities': return _json(_catalog);
    case '/v1/city/houses': return _json({'houses': [], 'total': 0});
    case '/v1/map/features': return _json({'features': []});
    case '/v1/version': return _json({'version': '0.52.1'});
    case '/v1/birds/settings': return _json({'available': true, 'enabled': false, 'audio': true});
    default: return http.Response('', 404);
  }
}

Future<void> main() async {
  if (HouseRepository.baseUrl != _origin || !const {'127.0.0.1', 'localhost'}.contains(Uri.base.host)) {
    throw StateError('Loopback and synthetic backend origin required');
  }
  await http.runWithClient(() async {
    WidgetsFlutterBinding.ensureInitialized();
    WidgetsBinding.instance.ensureSemantics();
    final originalError = FlutterError.onError;
    FlutterError.onError = (details) {
      _errors.add(details.exceptionAsString());
      originalError?.call(details);
    };
    final query = Uri.base.queryParameters;
    final scale = double.tryParse(query['scale'] ?? '1') ?? 1;
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      'account.session': 'synthetic-fixture-owner',
      'account.provider': 'yandex',
      'appearance.design': query['design'] == 'classic' ? 'classic' : 'glass',
      'appearance.themeMode': query['theme'] == 'dark' ? 'dark' : 'light',
      'appearance.animations': false, 'appearance.mapHome': true,
      'appearance.mapStyle': 'calm',
      'onboarding.seen': true, 'release.seenVersion': '99.99.99',
      'location.city': 'samui', 'location.cities': jsonEncode(_catalog),
    });
    web.window.setProperty('completeSamuiStyle'.toJS, (() {
      if (!_recovery.isCompleted) _recovery.complete(vt.Style(
        theme: const vt.ThemeReader().read({'version': 8, 'layers': []}),
        providers: vt.TileProviders({'o': vt.MemoryVectorTileProvider(tiles: {})}),
      ));
    }).toJS);
    final app = await prepareSteriaApp(Uri.base);
    runApp(Builder(builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: MapBasemapSources(
        loader: (_) {
          _loads++;
          return _loads == 1 ? Future.error(StateError('fixture outage')) : _recovery.future;
        },
        child: app,
      ),
    )));
    // Test-only geometry telemetry from actual production render objects. No
    // test hooks in the map implementation or mock clipping measurements.
    Timer.periodic(const Duration(milliseconds: 200), (_) => _measure());
  }, () => MockClient(_reply));
}

List<double>? _rect(Element element) {
  final render = element.findRenderObject();
  if (render is! RenderBox || !render.attached || !render.hasSize) return null;
  final r = render.localToGlobal(Offset.zero) & render.size;
  return [r.left, r.top, r.right, r.bottom];
}

void _measure() {
  final boxes = <String, List<double>>{};
  final clipped = <String>[];
  final states = <String, Object?>{};
  final titles = {for (final site in samuiOverviewLandmarks) site.title: site.id};
  final keys = <String>{
    'map-status-pane', 'map-basemap-retry', 'map-home-search', 'geo-nearby',
    'geo-locate', 'map-credits', 'map-home-filters', 'map-filter-places', 'map-filter-sheet-body',
    for (final site in samuiOverviewLandmarks) 'overview-place-list-${site.id}',
    for (final site in samuiOverviewLandmarks) 'map-overview-icon-${site.id}',
  };
  void visit(Element element) {
    final widget = element.widget;
    final key = widget.key;
    if (key is ValueKey<String> && keys.contains(key.value)) {
      final rect = _rect(element);
      if (rect != null) boxes[key.value] = rect;
      if (key.value == 'map-basemap-retry' && widget is TextButton) {
        states['retryEnabled'] = widget.onPressed != null;
      }
    }
    if (widget is Text && titles.containsKey(widget.data)) {
      final rect = _rect(element);
      if (rect != null) boxes['label-${titles[widget.data]}'] = rect;
      final paragraph = element.findRenderObject();
      if (paragraph is RenderParagraph && paragraph.didExceedMaxLines) clipped.add(widget.data!);
    }
    if (widget is Text && (widget.data == mapStyleUnavailable || widget.data == 'Восстанавливаем стиль карты…')) {
      final rect = _rect(element);
      if (rect != null) boxes['message'] = rect;
      states['message'] = widget.data;
    }
    if (widget is CityMapPage) {
      states['scale'] = MediaQuery.textScalerOf(element).scale(16) / 16;
    }
    if (widget is FlutterMap) {
      final camera = widget.mapController?.camera;
      if (camera != null) states['camera'] = [camera.center.latitude, camera.center.longitude, camera.zoom];
    }
    if (widget is MapHomeMarkerLayer) {
      states['markerPaddingTop'] = widget.markerPadding.top;
      states['selection'] = widget.selection.storage;
      states['selectedId'] = widget.selectedId;
    }
    element.visitChildElements(visit);
  }
  final root = WidgetsBinding.instance.rootElement;
  if (root == null) return;
  try {
    visit(root);
    web.window.setProperty('samuiBannerReport'.toJS, jsonEncode({
      'boxes': boxes, 'states': states, 'loads': _loads, 'clippedLabels': clipped,
      'bad': _bad, 'errors': _errors, 'reads': _reads,
    }).toJS);
  } catch (_) {
    // A map may not yet have its camera during boot. The next sample observes
    // the settled render tree and the browser waits for the decisive state.
  }
}
