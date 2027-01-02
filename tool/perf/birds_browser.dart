// Local-only real Web host. Synthetic catalogues/places/media; no providers.
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoTextField;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/main.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';
import 'package:steriaf/ui/widgets/bird_panels.dart';
import 'package:web/web.dart' as web;

const origin = 'https://steria-fixture.invalid';
final catalog = {
  'cities': [
    City.spb.toJson(),
    {
      'id': 'samui',
      'name': 'Самуи',
      'lat': 9.512,
      'lon': 100.03,
      'zoom': 12,
      'bounds': [99.89, 9.4, 100.13, 9.62],
      'footprints': true,
    },
    {
      'id': 'bangkok',
      'name': 'Бангкок',
      'lat': 13.75,
      'lon': 100.52,
      'zoom': 14,
      'bounds': [100.3, 13.5, 100.8, 14.0],
      'footprints': true,
    },
  ],
};
final at = DateTime.now().toUtc().toIso8601String();
final old = DateTime.now()
    .toUtc()
    .subtract(const Duration(days: 40))
    .toIso8601String();
final _media = {
  'url': 'https://media-fixture.invalid/photo.png',
  'thumbnail_url': 'https://media-fixture.invalid/photo.png',
  'author': 'QA (синтетический образец)',
  'license': 'CC0',
  'source': 'fixture',
  'source_url': 'https://media-fixture.invalid/source',
  'license_url': 'https://creativecommons.org/publicdomain/zero/1.0/',
};
final king = {
  'code': 'king',
  'name': 'Обыкновенный зимородок',
  'english': 'Common Kingfisher',
  'scientific': 'Alcedo atthis',
  'name_source': 'ru',
  'family': 'Зимородковые',
  'frequency': 2,
  'last_seen': at,
  'location': 'Озеро Чавенг',
  'has_audio': true,
  'photos': [_media],
  'recordings': [
    {
      ..._media,
      'url': 'https://media-fixture.invalid/audio.wav',
      'thumbnail_url': '',
      'type': 'song',
      'source': 'fixture audio',
      'duration': 19,
    },
  ],
};
final egret = {
  'code': 'egret',
  'name': 'Малая белая цапля',
  'scientific': 'Egretta garzetta',
  'english': 'Little Egret',
  'name_source': 'ru',
  'family': 'Цаплевые',
  'last_seen': at,
};
final far = {
  'code': 'far',
  'name': 'Other Kingfisher',
  'scientific': 'Test species',
  'english': 'Other Kingfisher',
  'name_source': 'en',
  'last_seen': old,
};
final lake = {
  'id': 'L1',
  'name': 'Озеро Чавенг',
  'lat': 9.512,
  'lng': 100.055,
  'species_count': 86,
  'distance_km': .65,
  'top_species': 'king',
  'last_seen': at,
};
final park = {
  'id': 'L2',
  'name': 'Парк',
  'lat': 9.53,
  'lng': 100.024,
  'species_count': 29,
  'distance_km': 7,
  'top_species': 'egret',
  'last_seen': at,
};
final observations = [
  {
    'code': 'king',
    'lat': 9.512,
    'lng': 100.055,
    'location': 'Озеро Чавенг',
    'location_id': 'L1',
    'observed_at': at,
    'notable': true,
    'valid': true,
    'count': 2,
  },
  {
    'code': 'egret',
    'lat': 9.53,
    'lng': 100.024,
    'location': 'Парк',
    'location_id': 'L2',
    'observed_at': at,
    'valid': true,
    'count': 3,
  },
];
final reads = <String>[], bad = <String>[], errors = <String>[];
http.Response reply(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
Map<String, Object> data({
  List<Object> species = const [],
  List<Object> places = const [],
  List<Object> seen = const [],
}) => {
  'species': species,
  'hotspots': places,
  'observations': seen,
  'updated_at': at,
};
Future<http.Response> serve(http.Request r) async {
  final u = r.url;
  if (u.host == 'tile.openstreetmap.org') {
    // The same bounded synthetic tile used by the Samui regression. Browser
    // image requests separately use the fixture map in Playwright.
    return http.Response.bytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a9RsAAAAASUVORK5CYII=',
      ),
      200,
      headers: {'content-type': 'image/png'},
    );
  }
  if (u.host == 'media-fixture.invalid') {
    // Real image/audio network requests are routed by Playwright, not copied
    // from any provider or private user material.
    return http.Response('', 404);
  }
  if (u.origin != origin || r.method != 'GET') {
    bad.add('${r.method} ${u.host}${u.path}');
    return http.Response('', 403);
  }
  reads.add('${u.path}${u.hasQuery ? '?' + u.query : ''}');
  switch (u.path) {
    case '/v1/auth':
      return reply({
        'providers': ['yandex'],
        'guest_read_only': true,
      });
    case '/v1/auth/owner':
      return reply({'owner': true});
    case '/v1/cities':
      return reply(catalog);
    case '/v1/city/houses':
      return reply({'houses': [], 'total': 0});
    case '/v1/map/features':
      return reply({'features': []});
    case '/v1/version':
      return reply({'version': '0.52.0'});
    case '/v1/birds/settings':
      return reply({'available': true, 'enabled': true, 'audio': true});
    case '/v1/birds/regions':
      return reply({
        'regions': [
          {'code': 'TH', 'name': 'Таиланд'},
          {'code': 'TH-84', 'name': 'Сураттани'},
          {'code': 'TH-10', 'name': 'Бангкок'},
          {'code': 'TH-81', 'name': 'Краби'},
        ],
      });
    case '/v1/birds/species':
      return reply(data(species: [king, egret, far]));
    case '/v1/birds/hotspots':
      return reply(data(places: [lake, park]));
    case '/v1/birds/observations':
      return reply(
        data(
          seen: u.queryParameters['notable'] == 'true'
              ? [observations.first]
              : observations,
        ),
      );
    case '/v1/birds/species/king':
      return reply(
        data(species: [king], places: [lake], seen: [observations.first]),
      );
    case '/v1/birds/species/egret':
      return reply(
        data(species: [egret], places: [park], seen: [observations.last]),
      );
    case '/v1/birds/species/far':
      return reply(data(species: [far]));
    case '/v1/birds/hotspots/L1':
      return reply(
        data(species: [king, egret], places: [lake], seen: observations),
      );
    case '/v1/birds/hotspots/L2':
      return reply(
        data(species: [egret], places: [park], seen: [observations.last]),
      );
    default:
      return http.Response('', 404);
  }
}

Future<void> main() async {
  if (HouseRepository.baseUrl != origin ||
      !const {'127.0.0.1', 'localhost'}.contains(Uri.base.host)) {
    throw StateError('Local synthetic browser fixture required');
  }
  await http.runWithClient(() async {
    WidgetsFlutterBinding.ensureInitialized();
    WidgetsBinding.instance.ensureSemantics();
    final onError = FlutterError.onError;
    FlutterError.onError = (details) {
      errors.add(details.exceptionAsString());
      onError?.call(details);
    };
    final q = Uri.base.queryParameters;
    final scale = double.tryParse(q['scale'] ?? '1') ?? 1;
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      'account.session': 'synthetic-fixture-owner',
      'account.provider': 'yandex',
      'appearance.design': q['design'] == 'classic' ? 'classic' : 'glass',
      'appearance.themeMode': q['theme'] == 'dark' ? 'dark' : 'light',
      'appearance.animations': false,
      'appearance.mapHome': true,
      'appearance.mapStyle': 'osm',
      'onboarding.seen': true,
      'release.seenVersion': '99.99.99',
      'location.city': 'samui',
      'location.cities': jsonEncode(catalog),
      'location.enabled': true,
    });
    final app = await prepareSteriaApp(Uri.base);
    runApp(
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            padding: const EdgeInsets.only(top: 48, bottom: 19),
            viewPadding: const EdgeInsets.only(top: 48, bottom: 19),
          ),
          child: app,
        ),
      ),
    );
    Timer.periodic(const Duration(milliseconds: 160), (_) => measure());
  }, () => MockClient(serve));
}

List<double>? rect(Element e) {
  final r = e.findRenderObject();
  if (r is! RenderBox || !r.attached || !r.hasSize) return null;
  final box = r.localToGlobal(Offset.zero) & r.size;
  return [box.left, box.top, box.right, box.bottom];
}

void measure() {
  final boxes = <String, List<double>>{};
  final texts = <String>[];
  final creditClips = <String>[];
  final state = <String, Object?>{};
  void walk(Element e, bool painted, bool actionable) {
    final w = e.widget;
    final k = w.key;
    painted =
        painted &&
        !(w is Offstage && w.offstage) &&
        !(w is FadeTransition && w.opacity.value <= .001);
    actionable = actionable && painted && !(w is IgnorePointer && w.ignoring);
    if (actionable &&
        k is ValueKey<String> &&
        (k.value.startsWith('bird-') ||
            k.value.startsWith('building-mode') ||
            k.value.startsWith('steria-sheet-') ||
            k.value.startsWith('map-home-') ||
            k.value == 'map-credits' ||
            k.value == 'map-zoom-in' ||
            k.value == 'map-zoom-out' ||
            k.value == 'geo-locate')) {
      final b = rect(e);
      if (b != null) boxes[k.value] = b;
    }
    if (painted && w is Text) {
      if (w.data != null) texts.add(w.data!);
      final text = w.data ?? w.textSpan?.toPlainText();
      if (text == '© OpenStreetMap' || text == 'Данные: eBird.org') {
        final paragraph = e.findRenderObject();
        if (paragraph is RenderParagraph && paragraph.didExceedMaxLines)
          creditClips.add(text!);
      }
    }
    if (actionable &&
        w is CupertinoTextField &&
        k is ValueKey<String> &&
        k.value == 'bird-search-input') {
      state['searchText'] = w.controller?.text;
      state['searchFocused'] = w.focusNode?.hasFocus;
    }
    if (w is BirdPanels) {
      state['query'] = w.data.query;
      state['region'] = w.data.region;
      state['panel'] = w.panel.name;
      state['expanded'] = w.flow.expanded;
    }
    if (w is FlutterMap) {
      final c = w.mapController?.camera;
      if (c != null)
        state['camera'] = [c.center.latitude, c.center.longitude, c.zoom];
      state['scale'] = MediaQuery.textScalerOf(e).scale(16) / 16;
      final pad = MediaQuery.paddingOf(e);
      state['safe'] = [pad.top, pad.bottom];
    }
    if (w is SteriaSheetHost &&
        k is ValueKey<String> &&
        k.value == 'bird-panel' &&
        w.layout != null) {
      state['panelSettled'] =
          (w.controller.heightFraction -
                  w.layout!.fraction(w.controller.detent))
              .abs() <
          .002;
    }
    if (w is SteriaSheetHost &&
        k is ValueKey<String> &&
        k.value == 'bird-detail') {
      state['detent'] = w.controller.detent.name;
      if (w.layout case final layout?) {
        state['collapseTravel'] = layout.mediumEdge - layout.compactEdge;
        state['settled'] =
            (w.controller.heightFraction - layout.fraction(w.controller.detent))
                .abs() <
            .002;
      }
    }
    e.visitChildElements((child) => walk(child, painted, actionable));
  }

  try {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return;
    walk(root, true, true);
    web.window.setProperty(
      'birdsReport'.toJS,
      jsonEncode({
        'boxes': boxes,
        'texts': texts,
        'creditClips': creditClips,
        'state': state,
        'reads': reads,
        'bad': bad,
        'errors': errors,
      }).toJS,
    );
  } catch (_) {
    /* initial map camera may not yet exist */
  }
}
