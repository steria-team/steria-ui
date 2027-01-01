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

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_http.dart' as access;
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/theme/theme_data.dart' as classic;
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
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
    }.contains(mode))
      throw StateError('Unknown fixture mode');
  }

  final String mode;
  bool get guest => mode.startsWith('guest-');
  bool get cached => mode.endsWith('-cached');
  bool get blocked => mode.endsWith('-blocked');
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
      home: const _FixturePage(),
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

// Existing synthetic building-sheet-fixture-drawing.png, never a building photo.
final Uint8List _drawing = base64Decode(_drawingBase64);
const _drawingBase64 =
    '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';
