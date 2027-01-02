// Local-only browser fixture for the production HousePicture and drawing sheet.
// flutter build web --release --no-web-resources-cdn --no-wasm-dry-run \
//   --dart-define=STERIA_API_URL=https://steria-fixture.invalid \
//   --target=tool/perf/mytishchi_drawings_browser.dart \
//   --output=build/mytishchi-drawings-qa
// python3 -m http.server 8874 --bind 127.0.0.1 \
//   --directory build/mytishchi-drawings-qa
// Query: mode=owner-unknown|owner-idle|owner-cached|guest-cached|guest-running|
// owner-blocked; design=glass|classic; theme=light|dark; motion=on|off.
// Every application request ends in MockClient. No provider or real session.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'samui_banner_browser.dart' as banner;

import '../../test/fixtures/samui_operator_site.dart';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_http.dart' as access;
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/theme/theme_data.dart' as classic;
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_house_detail_row.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/building_search_result.dart';
import 'package:steriaf/ui/widgets/classic_house_detail_row.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/ui/widgets/sheet_fact_group.dart';
import 'package:steriaf/ui/widgets/motion_settings.dart';
import 'package:steriaf/ui/widgets/press_feedback.dart';

const _origin = 'https://steria-fixture.invalid';
const _city = 'msk';
const _feature = 'msk-osm-way-42';
const _address = 'Мытищи, улица Борисовка, 28';
const _session = 'local-mytishchi-fixture-session';
final _imageId =
    '$_city-${sha256.convert(utf8.encode('$_city/$_feature')).toString().substring(0, 16)}';
final _basePath = '/v1/illustration/$_imageId';
final _paths = {_basePath, '$_basePath/beta', '$_basePath/approximate'};
late final _FixtureServer _server;

Future<void> main() async {
  if (Uri.base.queryParameters['mode'] == 'samui-banner') return banner.main();
  if (HouseRepository.baseUrl != _origin ||
      !const {'localhost', '127.0.0.1', '::1'}.contains(Uri.base.host)) {
    throw StateError(
      'This fixture requires loopback and STERIA_API_URL=$_origin',
    );
  }
  await http.runWithClient(() async {
    WidgetsFlutterBinding.ensureInitialized();
    WidgetsBinding.instance.ensureSemantics();
    final query = Uri.base.queryParameters;
    _server = _FixtureServer(query['mode'] ?? 'owner-unknown');
    // In-memory preferences never read or persist a user's actual credentials.
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      'account.session': _session,
      'account.provider': 'yandex',
      'appearance.design': query['design'] == 'classic' ? 'classic' : 'glass',
      'appearance.themeMode': query['theme'] == 'dark' ? 'dark' : 'light',
      'appearance.animations': query['motion'] == 'on',
    });
    final account = await AccountCubit.load();
    final appearance = await AppearanceCubit.load();
    final policy = access.OwnerAccessTransport(
      origin: Uri.parse(_origin),
      currentSession: () => account.state.session,
      onDenied: () => throw StateError('Fixture unexpectedly lost access'),
    );
    access.OwnerAccessTransport.active = policy;
    final verified = jsonDecode(
      (await access.get(
        Uri.parse('$_origin/v1/auth/owner'),
        headers: {'Authorization': 'Bearer $_session'},
      )).body,
    ) as Map;
    if (verified['owner'] == true) {
      policy.confirmVerifiedOwner(_session);
    } else if (verified['guest_access'] == true) {
      policy.confirmGuest(_session);
    } else {
      throw StateError('Fixture identity was not confirmed');
    }
    runApp(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: account),
          BlocProvider.value(value: appearance),
        ],
        child: const _FixtureApp(),
      ),
    );
  }, () => MockClient((request) => _server.reply(request)));
}

class _FixtureServer extends ChangeNotifier {
  _FixtureServer(this.mode) {
    if (!const {
      'owner-idle',
      'owner-unknown',
      'owner-cached',
      'guest-cached',
      'guest-running',
      'owner-blocked',
      'owner-reviewed',
      'guest-reviewed',
      'owner-cityyear',
      'guest-cityyear',
      'owner-photosupp',
      'guest-photosupp',
      'owner-samuioperator',
      'guest-samuioperator',
    }.contains(mode))
      throw StateError('Unknown fixture mode');
  }

  final String mode;
  bool get guest => mode.startsWith('guest-');
  bool get cached => mode.endsWith('-cached');
  bool get blocked => mode.endsWith('-blocked');
  bool get cityYears => mode.endsWith('-cityyear');
  bool get photoSupplement => mode.endsWith('-photosupp');
  bool get samuiOperator => mode.endsWith('-samuioperator');
  bool get reviewed => mode.endsWith('-reviewed') || cityYears || photoSupplement || samuiOperator;
  int gets = 0, posts = 0, denied = 0;
  final calls = <String>[];
  final admitted = <String>{};
  bool complete = false;

  void record(http.Request request) {
    if (request.method == 'GET') gets++;
    if (request.method == 'POST') posts++;
    calls.add('${request.method} ${request.url.path}');
    debugPrint('MYTISHCHI_DRAWINGS_QA ${calls.last}');
    scheduleMicrotask(notifyListeners);
  }

  Never reject(String reason) {
    denied++;
    calls.add('BLOCKED $reason');
    scheduleMicrotask(notifyListeners);
    throw StateError(reason);
  }

  Future<http.Response> reply(http.Request request) async {
    record(request);
    final uri = request.url;
    if (uri.origin != _origin || uri.userInfo.isNotEmpty || uri.hasFragment) {
      reject('External HTTP is disabled');
    }
    if (request.headers['authorization'] != 'Bearer $_session') {
      reject('Only the synthetic session is allowed');
    }
    if (request.method == 'GET' && uri.path == '/v1/auth/owner') {
      return _json({'owner': !guest, 'guest_access': guest});
    }
    if (photoSupplement && request.method == 'GET' &&
        _supplementPhotoPaths.contains(uri.path) && uri.queryParameters.isEmpty) {
      // Only a synthetic image through the reviewed building's exact proxy.
      return http.Response.bytes(_drawing, 200, headers: {'content-type': 'image/png'});
    }
    if (reviewed) reject('Reviewed evidence fixture is read-only; only synthetic auth or exact synthetic media is allowed');
    final story = uri.path.endsWith('/story');
    final path = story ? uri.path.substring(0, uri.path.length - 6) : uri.path;
    if (!_paths.contains(path) ||
        uri.queryParameters['city'] != _city ||
        uri.queryParameters['feature_id'] != _feature ||
        uri.queryParameters.keys.any(
          (key) => !const {'city', 'feature_id', 'v'}.contains(key),
        )) {
      reject('Unexpected building identity or route');
    }
    if (request.method == 'POST') {
      if (guest ||
          blocked ||
          story ||
          request.headers['x-steria-intent'] != 'explicit-search') {
        reject('Unexpected mutation');
      }
      final key = path.endsWith('/beta') ? _basePath : path;
      if (!admitted.add(key)) reject('Duplicate drawing admission');
      if (mode == 'owner-unknown') {
        throw http.ClientException('Synthetic lost POST response');
      }
      return _json({'status': 'drawing', 'stage': 'painting'}, 202);
    }
    if (request.method != 'GET') reject('Unsupported HTTP method');
    if (story) {
      return _json({
        'prompt': 'Локальный синтетический пример для проверки интерфейса.',
        'photos': 0,
        'approximate': path.endsWith('/approximate'),
        'sources': <String>[],
      });
    }
    if (cached || complete) {
      return http.Response.bytes(
        _drawing,
        200,
        headers: {'content-type': 'image/png'},
      );
    }
    if (mode == 'guest-running' ||
        mode == 'owner-idle' &&
            admitted.contains(path.endsWith('/beta') ? _basePath : path)) {
      return _json({'status': 'drawing', 'stage': 'painting'}, 202);
    }
    return http.Response('', 204);
  }

  void finish() {
    complete = true;
    notifyListeners();
  }
}

http.Response _json(Object value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

HouseData _house() => HouseData.fromJson({
  'city_id': _city,
  'feature_id': _feature,
  'district_id': 'mytishchi',
  'r_name': 'Тестовое здание · Мытищи',
  'r_adress': _address,
  'lat': 55.91,
  'lon': 37.72,
  if (!_server.blocked) ...{
    'illustration': '$_basePath?city=$_city&feature_id=$_feature&v=2',
    'illustration_beta': '$_basePath/beta?city=$_city&feature_id=$_feature&v=1',
    'illustration_approximate':
        '$_basePath/approximate?city=$_city&feature_id=$_feature&v=1',
    'illustration_approximate_available': true,
  } else ...{
    'illustration_approximate_available': false,
    'illustration_approximate_reason': 'mode_disabled',
  },
}, cityId: _city);

class _FixtureApp extends StatelessWidget {
  const _FixtureApp();

  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<AppearanceCubit>().state;
    final glass = appearance.design == AppDesign.glass;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: glass
          ? glassThemeData(Brightness.light)
          : withClassicResponse(classic.ThemeBlack().themeData),
      darkTheme: glass
          ? glassThemeData(Brightness.dark)
          : withClassicResponse(classic.classicDarkThemeData()),
      themeMode: appearance.themeMode,
      builder: (context, child) => MotionScope(child: child!),
      home: _server.reviewed ? const _ReviewedPage() : const _FixturePage(),
    );
  }
}

class _FixturePage extends StatefulWidget {
  const _FixturePage();
  @override
  State<_FixturePage> createState() => _FixturePageState();
}

class _FixturePageState extends State<_FixturePage> {
  int generation = 0;
  bool cardOpen = true;

  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<AppearanceCubit>();
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Локальная QA-проверка · Мытищи',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Режим: ${_server.mode}. Синтетическая иллюстрация; HTTP только в MockClient.',
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final design in AppDesign.values)
                              ChoiceChip(
                                label: Text(
                                  design.name == 'glass' ? 'Glass' : 'Classic',
                                ),
                                selected: appearance.state.design == design,
                                onSelected: (_) => appearance.setDesign(design),
                              ),
                            for (final theme in [
                              ThemeMode.light,
                              ThemeMode.dark,
                            ])
                              ChoiceChip(
                                label: Text(
                                  theme == ThemeMode.light
                                      ? 'Светлая'
                                      : 'Тёмная',
                                ),
                                selected: appearance.state.themeMode == theme,
                                onSelected: (_) =>
                                    appearance.setThemeMode(theme),
                              ),
                            FilterChip(
                              label: const Text('Анимации'),
                              selected: appearance.state.animations,
                              onSelected: appearance.setAnimations,
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              onPressed: () => setState(() {
                                cardOpen = !cardOpen;
                                generation++;
                              }),
                              child: Text(
                                cardOpen
                                    ? 'Закрыть карточку'
                                    : 'Открыть карточку',
                              ),
                            ),
                            TextButton(
                              onPressed: () => setState(() => generation++),
                              child: const Text('Переоткрыть карточку'),
                            ),
                            if (!_server.guest && !_server.blocked)
                              TextButton(
                                onPressed: _server.finish,
                                child: const Text('QA: сохранить рисунки'),
                              ),
                          ],
                        ),
                        ListenableBuilder(
                          listenable: _server,
                          builder: (context, _) => Semantics(
                            liveRegion: true,
                            child: Text(
                              'GET: ${_server.gets} · POST: ${_server.posts} · blocked: ${_server.denied}'
                              '${_server.complete ? ' · сервер: ready' : ''}',
                              key: const ValueKey('fixture-counters'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (cardOpen) ...[
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        _address,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    HousePicture(
                      key: ValueKey(generation),
                      house: _house(),
                      height: 360,
                      emptyHeight: 280,
                      drawingFirst: true,
                    ),
                  ],
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: ListenableBuilder(
                      listenable: _server,
                      builder: (context, _) => SelectableText(
                        'Запросы (новые снизу):\n${_server.calls.join('\n')}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}


// Production card rows and evidence sheet with an intentionally isolated
// fixture for the three approved street records. Nothing here grants paid
// admission, and no live server or Commons asset may be fetched.
Map<String, dynamic> _reviewedClaim(
  String value,
  String match,
  String url,
  String title,
) => {
  'value': value,
  'confidence': 'source_reported',
  'verified': false,
  'precision': 'source_year_candidate',
  'evidence': 'mytishchi_reviewed_year',
  'source': {'url': url, 'title': title, 'match': match},
};

HouseData _reviewedHouse(int number) {
  final feature = switch (number) {
    37 => 'msk-osm-way-643163581',
    12 => 'msk-osm-way-371905930',
    _ => 'msk-osm-way-92220073',
  };
  final address = 'Мытищи, улица Веры Волошиной, $number';
  final photoId =
      'msk-${sha256.convert(utf8.encode('msk/$feature')).toString().substring(0, 16)}';
  final List<Map<String, dynamic>> candidates = switch (number) {
    12 => [
      _reviewedClaim('2014', 'mytishchi_review_conflict',
          'https://fortexgroup.ru/bc/razumihin/', 'Fortex'),
      _reviewedClaim('2015', 'mytishchi_review_conflict',
          'https://ipg-estate.ru/msk/ofisnaia-nedvizhimost/biznes-centr-razumihin',
          'IPG Estate'),
    ],
    68 => [
      _reviewedClaim('1997', 'mytishchi_review_floor_mismatch',
          'https://prawdom.ru/dom.php?hm=very-voloshinoj-234600046_68', 'Правдом'),
    ],
    _ => [],
  };
  return HouseData.fromJson({
    'city_id': 'msk',
    'feature_id': feature,
    'district_id': 'mytishchi',
    'r_name': address,
    'r_adress': address,
    'building_facts': {
      'name': {'value': address, 'confidence': 'unknown'},
      'address': {'value': address, 'confidence': 'unknown'},
      'years': number == 37
          ? {
              'value': '2017',
              'confidence': 'source_reported',
              'sources': [
                _reviewedClaim('2017', 'building_footprint',
                    'https://tochno.st/datasets/gisgkh', 'ГИС ЖКХ'),
              ],
            }
          : {'confidence': 'unknown'},
      if (candidates.isNotEmpty)
        'year_candidate': {
          if (candidates.length == 1) 'value': candidates.single['value'],
          'confidence': candidates.length == 1 ? 'source_reported' : 'conflict',
          if (candidates.length > 1) 'conflict': true,
          'sources': candidates,
        },
    },
    if (number == 37)
      'photo': {
        'url': '/v1/photo/$photoId',
        'page': 'https://commons.wikimedia.org/wiki/File:Mytishchi,_Very_Voloshinoy_Street_37_(31603388942).jpg',
        'author': 'Gennady Grachev',
        'license': 'CC BY 2.0',
        'license_url': 'https://creativecommons.org/licenses/by/2.0/',
        'capture_date': '2016-10-12',
        'current_appearance_verified': false,
        'visual_scope': 'Историческое фото: здание в процессе строительства в 2016 году. Это не современный фасад. Уменьшенная копия без кадрирования.',
      },
  }, cityId: 'msk');
}

// Reviewed citywide examples preserve exactly the registry construction year
// and the differently scoped OSM start_date literal. No real requests.
HouseData _citywideHouse(bool knownYear) {
  final id = knownYear ? 'msk-osm-relation-12511483' : 'msk-osm-relation-17368964';
  final address = knownYear ? 'Мытищи, улица Мира, 37' : 'Мытищи, Тенистый бульвар, 3';
  final year = knownYear ? '2020' : '2022';
  final date = knownYear ? '2020-01-15' : '2023-01-10';
  final registry = <String, dynamic>{
    'value': year,
    'confidence': 'source_reported',
    'verified': false,
    'precision': knownYear ? 'source_building_year' : 'source_year_candidate',
    'evidence': 'mytishchi_city_year_review',
    'source': {
      'url': 'https://tochno.st/datasets/gisgkh',
      'title': knownYear
          ? 'Минстрой, ГИС ЖКХ; обработка «Если быть точным»'
          : 'Минстрой, ГИС ЖКХ; обработка «Если быть точным» (ввод в эксплуатацию 2023; точка рядом с контуром)',
      'match': knownYear ? 'exact_address_geometry' : 'mytishchi_register_near',
      'license': 'CC BY 4.0',
      'license_url': 'https://creativecommons.org/licenses/by/4.0/',
    },
  };
  final osm = <String, dynamic>{
    'value': date,
    'confidence': 'source_reported',
    'verified': false,
    'precision': 'source_osm_start_date_literal',
    'evidence': 'mytishchi_city_year_review',
    'source': {
      'url': 'https://www.openstreetmap.org/relation/${id.split('-').last}',
      'title': 'OpenStreetMap: дата start_date, не год постройки',
      'match': 'exact building footprint',
      'license': 'ODbL',
      'license_url': 'https://opendatacommons.org/licenses/odbl/1-0/',
    },
  };
  return HouseData.fromJson({
    'city_id': 'msk', 'feature_id': id, 'district_id': 'mytishchi',
    'building_facts': {
      'address': {'value': address, 'confidence': 'map_derived'},
      'years': knownYear
          ? {'value': year, 'confidence': 'source_reported', 'sources': [registry]}
          : {'confidence': 'unknown'},
      if (!knownYear)
        'year_candidate': {'value': year, 'confidence': 'source_reported', 'sources': [registry]},
      'osm_start_date_milestone': {'value': date, 'confidence': 'source_reported', 'sources': [osm]},
    },
  }, cityId: 'msk');
}

// Exact reviewed photo-wave examples. These are source/identity fixtures;
// the image response is deliberately synthetic and never an upstream photo.
const _supplementIds = {
  68: 'msk-osm-way-1424757398',
  61: 'msk-osm-way-143812937',
  62: 'msk-osm-way-995878022',
  63: 'msk-osm-way-1555328948',
  64: 'msk-osm-way-395004956',
  65: 'msk-osm-way-127293015',
  67: 'msk-osm-way-37516938',
};
const _supplementLabels = {
  68: 'Юбилейная, 18', 61: 'Дом Стеженского', 62: 'Дача Репневых',
  63: 'Матросова, 3', 64: 'Водонапорная башня', 65: 'Дом Советов', 67: 'Новомытищинский, 86 к4',
};
String _supplementMedia(String id) =>
    'msk-${sha256.convert(utf8.encode('msk/$id')).toString().substring(0, 16)}';
final _supplementPhotoPaths = {
  for (final id in _supplementIds.values) '/v1/photo/${_supplementMedia(id)}',
};

HouseData _supplementHouse(int number) {
  final id = _supplementIds[number]!;
  final address = switch (number) {
    68 => 'Мытищи, Юбилейная улица, 18',
    61 => 'Мытищи, Ульяновская улица, 79',
    62 => 'Мытищи, Железнодорожная улица, 55',
    65 => 'Мытищи, улица Абрамова, 1/15',
    67 => 'Мытищи, Новомытищинский проспект, 86 к4',
    _ => '',
  };
  final recovered = switch (number) {
    63 => 'Мытищи, 1-й проезд Матросова, 3',
    64 => 'Мытищи, улица Колонцова, строение 4/95',
    65 => 'Мытищи, улица Колонцова, 15',
    _ => '',
  };
  final year = switch (number) {
    61 => 'конец XIX – начало XX вв.',
    62 => '1910-е годы',
    63 => '1949',
    64 => '1896–1898',
    67 => '1996',
    _ => '',
  };
  final precision = switch (number) {
    61 || 62 => 'source_construction_period_current_building',
    63 || 67 => 'source_building_year',
    64 => 'construction_year_range',
    _ => '',
  };
  final url = switch (number) {
    61 => 'https://mosreg.ru/download/document/1361144',
    62 => 'https://mosreg.ru/download/document/1361771',
    63 || 67 => 'https://tochno.st/datasets/gisgkh',
    64 => 'https://mosreg.ru/download/document/1133269',
    65 => 'https://mitishy--mo.sudrf.ru/modules.php?name=info_court&rid=1',
    _ => '',
  };
  final sourceTitle = switch (number) {
    61 => 'ГУКН Московской области, 06РВ-431: название — конец XIX – начало XX вв.; приложение 1 — конец XIX в.; план с. 7, фото с. 15–16',
    62 => 'ГУКН Московской области, 06РВ-457: дача Репневых, 1910-е; план с. 7, фото с. 15–16',
    63 => 'Минстрой, ГИС ЖКХ; обработка «Если быть точным»; точка реестра внутри контура, дом подтверждён фотографией',
    67 => 'Минстрой, ГИС ЖКХ; обработка «Если быть точным»',
    64 => 'ГУКН Московской области, 34РВ-163: водонапорная башня; период 1896–1898; план с. 4',
    65 => 'Мытищинский городской суд: почтовый адрес; физический контур подтверждён фото и точкой OSM 5144632570',
    _ => '',
  };
  final supplementalSource = <int, Map<String, dynamic>>{
    61: {"url": "https://mosreg.ru/download/document/1361144", "title": "ГУКН Московской области, 06РВ-431: название — конец XIX – начало XX вв.; приложение 1 — конец XIX в.; план с. 7, фото с. 15–16", "source_id": "06РВ-431/2026-06-03/pp.4,7,8,11,15,16", "snapshot": "2026-06-03", "match": "reviewed_exact_subject"},
    62: {"url": "https://mosreg.ru/download/document/1361771", "title": "ГУКН Московской области, 06РВ-457: дача Репневых, 1910-е; план с. 7, фото с. 15–16", "source_id": "06РВ-457/2026-06-10/pp.4,7,8,11,15,16", "snapshot": "2026-06-10", "match": "reviewed_exact_subject"},
    63: {"url": "https://tochno.st/datasets/gisgkh", "title": "Минстрой, ГИС ЖКХ; обработка «Если быть точным»; точка реестра внутри контура, дом подтверждён фотографией", "source_id": "082f14eb-ebab-40cc-a581-5ac7085c8344", "snapshot": "2026-08", "match": "reviewed_exact_subject", "license": "CC BY 4.0", "license_url": "https://creativecommons.org/licenses/by/4.0/"},
    64: {"url": "https://mosreg.ru/download/document/1133269", "title": "ГУКН Московской области, 34РВ-163: водонапорная башня; период 1896–1898; план с. 4", "source_id": "34РВ-163/2021/pp.1,3,4", "snapshot": "2021", "match": "reviewed_exact_subject"},
    65: {"url": "https://mitishy--mo.sudrf.ru/modules.php?name=info_court&rid=1", "title": "Мытищинский городской суд: почтовый адрес; физический контур подтверждён фото и точкой OSM 5144632570", "source_id": "court-postal-address", "snapshot": "2027-01-02", "match": "reviewed_exact_subject"},
  }[number];
  Map<String,dynamic> fact(String value, String precision) => {
    'value': value, 'confidence': 'source_reported',
    'sources': [{
      'value': value, 'confidence': 'source_reported', 'verified': false,
      'precision': precision, 'evidence': number == 67 ? 'mytishchi_city_year_review' : 'mytishchi_supplemental_review',
      'source': supplementalSource ?? {'url': url, 'title': sourceTitle, 'match': 'exact_address_geometry'},
    }],
  };
  final metadata = <int, Map<String, dynamic>>{
    68: {"page": "https://domophoto.ru/photo/329236/", "author": "scriper", "license": "CC BY-SA 4.0", "license_url": "https://creativecommons.org/licenses/by-sa/4.0/", "capture_date": "25 декабря 2024 г.", "visual_scope": "Историческое фото: здание в процессе строительства. Это не современный фасад. Искомый корпус — центральная красная башня. Дата по источнику (может быть датой загрузки). Уменьшенная копия без кадрирования.", "current_appearance_verified": false},
    61: {"page": "https://commons.wikimedia.org/wiki/File:%D0%94%D0%BE%D0%BC_%D0%A1%D1%82%D0%B5%D0%B6%D0%B5%D0%BD%D1%81%D0%BA%D0%BE%D0%B3%D0%BE_2021-10-23_%D1%844.jpg", "author": "Александр Сигачёв", "license": "CC BY-SA 4.0", "license_url": "https://creativecommons.org/licenses/by-sa/4.0", "capture_date": "2021-10-23 09:56:31", "visual_scope": "Датированный внешний вид здания. Современное состояние фасада не подтверждено. Дата по источнику (может быть датой загрузки). Уменьшенная копия без кадрирования.", "current_appearance_verified": false},
    62: {"page": "https://commons.wikimedia.org/wiki/File:%D0%94%D0%BE%D0%BC_%D0%A0%D0%B5%D0%BF%D0%BD%D0%B5%D0%B2%D1%8B%D1%85_-_2021-10-23_-_%D1%842.jpg", "author": "Александр Сигачёв", "license": "CC BY-SA 4.0", "license_url": "https://creativecommons.org/licenses/by-sa/4.0", "capture_date": "2021-10-23 09:54:39", "visual_scope": "Датированный внешний вид здания. Современное состояние фасада не подтверждено. Дата по источнику (может быть датой загрузки). Уменьшенная копия без кадрирования.", "current_appearance_verified": false},
    63: {"page": "https://commons.wikimedia.org/wiki/File:1-%D0%B9_%D0%BF%D1%80-%D0%B4_%D0%9C%D0%B0%D1%82%D1%80%D0%BE%D1%81%D0%BE%D0%B2%D0%B0_3,_%D0%B6%D0%B8%D0%BB%D0%BE%D0%B9_%D0%B4%D0%BE%D0%BC,_1949%D0%B3_-_panoramio.jpg", "author": "salech hcelas", "license": "CC BY 3.0", "license_url": "https://creativecommons.org/licenses/by/3.0", "visual_scope": "Двухэтажный жилой дом; адрес из источника хранится отдельно, в OSM отсутствует. Современное состояние фасада не подтверждено. Дата по источнику: 18 марта 2012 (дата первоначальной загрузки файла на вики); дата съёмки неизвестна. Уменьшенная копия без кадрирования.", "current_appearance_verified": false},
    64: {"page": "https://commons.wikimedia.org/wiki/File:%D0%92%D0%BE%D0%B4%D0%BE%D0%BD%D0%B0%D0%BF%D0%BE%D1%80%D0%BD%D0%B0%D1%8F_%D0%B1%D0%B0%D1%88%D0%BD%D1%8F_%D0%9C%D0%9C%D0%97.jpg", "author": "Grishinia", "license": "CC BY-SA 4.0", "license_url": "https://creativecommons.org/licenses/by-sa/4.0", "capture_date": "2017-11-05 12:43:54", "visual_scope": "Водонапорная башня; адрес из источника хранится отдельно, в OSM отсутствует. Современное состояние фасада не подтверждено. Дата по источнику (может быть датой загрузки). Уменьшенная копия без кадрирования.", "current_appearance_verified": false},
    65: {"page": "https://commons.wikimedia.org/wiki/File:15_Kolontsova_Street,_Mytishchi_(1).jpg", "author": "Artem Svetlov (Артём Светлов)", "license": "CC BY-SA 3.0", "license_url": "https://creativecommons.org/licenses/by-sa/3.0", "capture_date": "2011-10-16 15:28:32", "visual_scope": "Здание суда («Дом Советов»), именно этот физический контур. Адрес из источника хранится отдельно. Современное состояние фасада не подтверждено. Дата по источнику (может быть датой загрузки). Уменьшенная копия без кадрирования.", "current_appearance_verified": false},
    67: {"page": "https://xn--d1aqfbaa1ao.xn--p1ai/photo/340594/", "author": "scriper", "license": "CC BY-SA 4.0", "license_url": "https://creativecommons.org/licenses/by-sa/4.0/", "capture_date": "18 марта 2026 г.", "visual_scope": "Датированный внешний вид здания. Современное состояние фасада не подтверждено. Дата по источнику (может быть датой загрузки). Уменьшенная копия без кадрирования.", "current_appearance_verified": false},
  }[number]!;
  return HouseData.fromJson({
    'city_id': 'msk', 'feature_id': id, 'district_id': 'mytishchi',
    'building_facts': {
      'address': address.isEmpty ? {'confidence': 'unknown'} : {'value': address, 'confidence': 'map_derived'},
      'years': year.isEmpty ? {'confidence': 'unknown'} : fact(year, precision),
      if (recovered.isNotEmpty) 'address_candidate': fact(recovered, 'source_building_address_candidate'),
    },
    'photo': {
      'url': '/v1/photo/${_supplementMedia(id)}', ...metadata,
    },
  }, cityId: 'msk');
}

class _ReviewedPage extends StatefulWidget {
  const _ReviewedPage();

  @override
  State<_ReviewedPage> createState() => _ReviewedPageState();
}

class _ReviewedPageState extends State<_ReviewedPage> {
  int number = 68;
  final _loadedPhotos = <String>{};
  late ResearchAccuracy accuracy = ResearchAccuracy.values.asNameMap()[
      Uri.base.queryParameters['accuracy']] ?? ResearchAccuracy.balanced;

  @override
  Widget build(BuildContext context) {
    final glass = context.watch<AppearanceCubit>().state.design == AppDesign.glass;
    final operatorIndex = switch (number) {37 => 1, 12 => 2, _ => 0};
    final raw = _server.samuiOperator ? HouseData.fromJson(operatorHouseJson(operatorIndex, owner: !_server.guest), cityId: 'samui')
        : _server.photoSupplement ? _supplementHouse(number)
        : _server.cityYears ? _citywideHouse(number == 37) : _reviewedHouse(number);
    final strict = accuracy == ResearchAccuracy.strict;
    final balanced = accuracy == ResearchAccuracy.balanced;
    final filtered = filteredResearchFields(raw, raw.buildingFacts,
        strict: strict, balanced: balanced);
    final house = applyBuildingResearch(raw, null, raw.buildingFacts,
        strict: strict, balanced: balanced);
    final rows = buildingCardFacts(house, null);
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(_server.samuiOperator ? 'Локальная QA-проверка · Самуи, источники' : 'Локальная QA-проверка · Мытищи, источники'),
                Text(_server.guest ? 'Гость' : 'Владелец'),
                ListenableBuilder(listenable: _server, builder: (_, _) =>
                  Text('GET: ${_server.gets} · POST: ${_server.posts} · blocked: ${_server.denied}')),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final n in _server.photoSupplement ? _supplementIds.keys : _server.cityYears ? [68, 37] : [68, 37, 12])
                      ChoiceChip(
                        selected: number == n,
                        label: Text(_server.samuiOperator ? ['Chaweng Bliss', 'First Bungalow', 'Crystal Bay'][switch (n) {37 => 1, 12 => 2, _ => 0}] : _server.photoSupplement ? _supplementLabels[n]! : _server.cityYears ? (n == 37 ? 'Улица Мира, 37' : 'Тенистый бульвар, 3') : 'Дом № $n'),
                        onSelected: (_) => setState(() => number = n),
                      ),
                    for (final mode in ResearchAccuracy.values)
                      ChoiceChip(
                        selected: mode == accuracy,
                        label: Text(mode.title),
                        onSelected: (_) => setState(() => accuracy = mode),
                      ),
                  ],
                ),
                Text(_server.samuiOperator || _server.photoSupplement ? raw.name : _server.cityYears ? raw.address : 'Мытищи, улица Веры Волошиной, $number',
                    style: Theme.of(context).textTheme.titleMedium),
                if (_server.photoSupplement && house.photo != null) ...[
                  const Text('Синтетическое изображение для проверки точного прокси'),
                  HouseImage(photo: house.photo, height: 92, onReady: () {
                    final id = house.featureId!;
                    if (mounted && _loadedPhotos.add(id)) setState(() {});
                  }),
                  if (_loadedPhotos.contains(house.featureId)) const Text('Прокси фото загружен'),
                ],
                BuildingCardFacts(
                  key: ValueKey((number, accuracy)),
                  house: house,
                  facts: rows,
                  centeredSheetYear: _server.photoSupplement,
                  mode: accuracy,
                  filteredFields: filtered,
                  row: (_, fact) {
                    if (_server.photoSupplement || _server.samuiOperator) return SheetFactRow(fact: fact);
                    final value = fact.field == 'years' ? primaryYearText(fact) : fact.value;
                    return glass
                        ? GlassHouseDetailRow(
                            icon: Icons.info_outline, title: fact.title, value: value,
                            provenance: fact.provenance, accuracy: fact.accuracy,
                            showAccuracyBadge: false,
                          )
                        : ClassicHouseDetailRow(
                            title: '${fact.title}:', value: value,
                            stacked: fact.field == 'years' || fact.field == 'address',
                            provenance: fact.provenance, accuracy: fact.accuracy,
                            showAccuracyBadge: false,
                          );
                  },
                  searchResult: (_, facts, filtered) {
                    final missing = SearchMissingFacts(facts, filtered);
                    final outcome = searchOutcome(
                      answer: BuildingResearchAnswer(
                          status: BuildingResearchStatus.notTried, stage: '',
                          available: !_server.guest, owner: !_server.guest),
                      missing: missing, mode: accuracy, now: DateTime.utc(2027, 1, 2),
                      canStart: !_server.guest && missing.yearUnknown,
                      mytishchi: !_server.samuiOperator, hasPhoto: house.photo != null,
                    );
                    return BuildingSearchResult(missing: missing, outcome: outcome);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Existing synthetic building-sheet-fixture-drawing.png, never a building photo.
final Uint8List _drawing = base64Decode(_drawingBase64);
const _drawingBase64 =
    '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';
