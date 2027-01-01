import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_http.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/house/house_data.dart' show legacyBuildingId;
import 'package:steriaf/bloc/onboarding/onboarding_cubit.dart';
import 'package:steriaf/bloc/release/release_cubit.dart';
import 'package:steriaf/bloc/theme/theme.dart';
import 'package:steriaf/main.dart';
import 'package:steriaf/main.dart' as production;
import 'package:steriaf/ui/account/owner_access_gate.dart';
import 'package:steriaf/ui/widgets/building_reliability.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/ui/widgets/initial_city_catalogue_loading.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';

import 'metropolises_test.dart' as fixture;

final publicSite = Uri.parse('https://steria-team.github.io/steria-ui/');
final exact = publicSite.replace(queryParameters: {
  'city': 'msk', 'building': fixture.id('msk'),
});

Future<(AccountCubit, OwnerAccessTransport)> mount(
  WidgetTester tester, {
  required Uri address,
  required String design,
  List<Uri>? left,
  List<Uri>? rewritten,
  double? width,
}) async {
  tester.view.physicalSize = Size(width ?? (design == 'classic' ? 320 : 390), 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final appearance = await AppearanceCubit.load();
  final account = AccountCubit(
    prefs: await SharedPreferences.getInstance(),
    leave: (left ?? <Uri>[]).add,
    replaceAddress: (rewritten ?? <Uri>[]).add,
  );
  final policy = OwnerAccessTransport(
    origin: Uri.parse(HouseRepository.baseUrl),
    currentSession: () => account.state.session,
    onDenied: () {
      if (account.state.signedIn) { unawaited(account.expired()); }
      else { account.invalidatePublicAccess(); }
    },
  );
  OwnerAccessTransport.active = policy;
  await tester.pumpWidget(MultiBlocProvider(
    providers: [
      BlocProvider.value(value: appearance),
      BlocProvider.value(value: account),
      BlocProvider(create: (_) => ThemeBloc()),
      BlocProvider.value(value: OnboardingCubit(null, showOnLaunch: false)),
      BlocProvider.value(value: ReleaseCubit(null)),
    ],
    child: OwnerAccessGate(
      key: UniqueKey(),
      address: address, transport: policy,
      app: (shared) => SteriaApp(shared: shared),
    ),
  ));
  return (account, policy);
}

Future<void> settlePrivate(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  final app = find.byType(SteriaApp);
  if (app.evaluate().isNotEmpty) {
    final context = tester.element(app);
    await tester.runAsync(() async {
      for (final house in featuredHouses) {
        await precacheImage(houseImage(house.photo!), context);
      }
    });
  }
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() {
    OwnerAccessTransport.active?.revoke();
    OwnerAccessTransport.active = null;
  });
  for (final design in ['glass', 'classic']) {
    for (final status in [null, 401, 403, 503]) {
      testWidgets('$design $status: guest, invalid, visitor and unavailable never mount private UI', (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'location.city': 'msk',
          'location.cities': json.encode(fixture.catalog()),
          if (status != null) 'account.session': 'unverified-test',
        });
        final requests = <http.Request>[];
        await http.runWithClient(() async {
          final (account, policy) = await mount(tester, address: exact, design: design);
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('owner-access-shell')), findsOneWidget);
          expect(find.byType(SteriaApp), findsNothing);
          expect(find.byType(BuildingReliabilitySummary), findsNothing);
          expect(find.text('Здания Москвы'), findsNothing);
          expect(requests.every((r) =>
              r.method == 'GET' &&
              const ['/v1/auth', '/v1/auth/owner'].contains(r.url.path)), isTrue);
          expect(requests.where((r) => r.url.path == '/v1/auth/owner').length,
              status == null ? 0 : 1);
          expect(policy.isOpen, isFalse);
          expect((await SharedPreferences.getInstance()).containsKey('location.cities'), isFalse);
          if (status == 401 || status == 403) {
            expect(account.state.session, isNull);
            expect((await SharedPreferences.getInstance()).containsKey('account.session'), isFalse);
          }
          if (status != 503) {
            expect(find.text('Войти через Яндекс'), findsOneWidget);
            expect(find.text('Войти через Google'), findsNothing);
          }
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          await account.close();
        }, () => MockClient((r) async {
          requests.add(r);
          if (r.url.path == '/v1/auth') return http.Response('{"providers":["google","yandex"]}', 200);
          return http.Response('{}', status ?? 401);
        }));
      });
    }

    testWidgets('$design valid owner: pending gate no private GET, exact deep link, logout hides all data', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design,
        'appearance.animations': false,
        'location.city': 'msk',
        'location.cities': json.encode(fixture.catalog()),
        'account.session': 'owner-test',
      });
      final requests = <http.Request>[];
      final verified = Completer<http.Response>();
      var denyProtected = false;
      await http.runWithClient(() async {
        final (account, policy) = await mount(tester, address: exact, design: design);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const ValueKey('owner-access-shell')), findsOneWidget);
        expect(requests.every((r) => const ['/v1/auth', '/v1/auth/owner'].contains(r.url.path)), isTrue);
        verified.complete(http.Response('{"owner":true}', 200));
        // The real private shell uses the normal bundled photo widgets. Their
        // assets need real image decoding in Flutter's fake-async test zone.
        await settlePrivate(tester);
        expect(find.byType(SteriaApp), findsOneWidget);
        expect(find.byType(BuildingReliabilitySummary), findsOneWidget);
        expect(requests.any((r) => r.url.path == '/v1/feature/${fixture.id('msk')}' &&
            r.url.queryParameters['city'] == 'msk'), isTrue);
        final private = requests.where((r) => !const ['/v1/auth', '/v1/auth/owner'].contains(r.url.path));
        expect(private.isNotEmpty, isTrue);
        expect(private.every((r) => r.headers['Authorization'] == 'Bearer owner-test'), isTrue);
        expect(requests.every((r) => r.method == 'GET'), isTrue);
        final old = policy.generation;
        if (design == 'glass') {
          denyProtected = true;
          await expectLater(
            get(Uri.parse(HouseRepository.baseUrl).resolve('/v1/feature/${fixture.id('msk')}?city=msk')),
            throwsA(isA<http.ClientException>()),
          );
        } else {
          await account.signOut();
        }
        await tester.pumpAndSettle();
        expect(policy.isCurrent(old), isFalse);
        expect(find.byType(SteriaApp), findsNothing);
        expect(find.byType(BuildingReliabilitySummary), findsNothing);
        expect(find.byKey(const ValueKey('owner-access-shell')), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await account.close();
      }, () => MockClient((r) async {
        requests.add(r);
        if (r.url.path == '/v1/auth') return http.Response('{"providers":["yandex"]}', 200);
        if (r.url.path == '/v1/auth/owner') return verified.future;
        if (denyProtected) {
          return http.Response('{}', 401, headers: {'x-steria-owner-gate': 'denied'});
        }
        return fixture.response(r);
      }));
    });
  }

  for (final design in ['glass', 'classic']) {
    testWidgets('$design startup cached: shell before held catalogue, one request and no redundant city emission', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design,
        'appearance.animations': false,
        'location.city': 'msk',
        'location.cities': jsonEncode(fixture.catalog()),
        'account.session': 'owner-test',
      });
      final verified = Completer<http.Response>();
      final catalogue = Completer<http.Response>();
      final requests = <http.Request>[];
      var frames = 0;
      var elapsed = Duration.zero;
      await http.runWithClient(() async {
        final (account, policy) = await mount(tester, address: publicSite, design: design);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(SteriaApp), findsNothing);
        expect(requests.every((r) => const ['/v1/auth', '/v1/auth/owner'].contains(r.url.path)), isTrue);
        verified.complete(http.Response('{"owner":true}', 200));
        Future<void> tick(Duration delay) async {
          await tester.pump(delay);
          elapsed += delay;
          frames++;
        }
        int? visibleMs;
        for (var i = 0; i < 6; i++) {
          await tick(const Duration(milliseconds: 16));
          if (find.byType(SteriaApp).evaluate().isNotEmpty) {
            visibleMs = elapsed.inMilliseconds;
            break;
          }
        }
        expect(visibleMs, isNotNull);
        expect(visibleMs!, lessThanOrEqualTo(96));
        expect(policy.isOpen, isTrue);
        final firstFramePumps = frames;
        final app = tester.element(find.byType(SteriaApp));
        final cities = app.read<CityCubit>();
        expect(cities.state.id, 'msk');
        expect(cities.awaitingInitialCatalogue, isFalse);
        expect(find.byType(InitialCityCatalogueLoading), findsNothing);
        final changed = <City>[];
        final subscription = cities.stream.listen(changed.add);
        final joining = cities.refresh();
        var joined = false;
        unawaited(joining.then<void>((_) { joined = true; }));
        expect(identical(joining, cities.refresh()), isTrue);
        await tick(const Duration(milliseconds: 3000) - elapsed);
        expect(find.byType(SteriaApp), findsOneWidget);
        expect(requests.where((r) => r.url.path == '/v1/cities'), hasLength(1));
        expect(requests.where((r) => r.url.path == '/v1/city/houses'), hasLength(1));
        catalogue.complete(fixture.jsonResponse(fixture.catalog()));
        await tick(const Duration(milliseconds: 16));
        await tick(const Duration(milliseconds: 16));
        expect(joined, isTrue);
        expect(changed, isEmpty);
        expect(requests.where((r) => r.url.path == '/v1/cities'), hasLength(1));
        expect(requests.where((r) => r.url.path == '/v1/city/houses'), hasLength(1));
        expect(requests.every((r) => r.method == 'GET'), isTrue);
        // Simulated widget time after owner response; not device/network latency.
        debugPrint('startup-after $design: verified->shell=${visibleMs}ms; pumps=$firstFramePumps; catalogue=3000ms; catalogue GET=1; feed GET=1; catalogue emits=0');
        // This is only the test observer. Its broadcast cancellation future
        // need not hold the test's fake async zone or production refresh.
        unawaited(subscription.cancel());
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle(const Duration(milliseconds: 16), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
        var accountClosed = false;
        unawaited(account.close().then<void>((_) { accountClosed = true; }));
        await tester.pump();
        expect(accountClosed, isTrue);
      }, () => MockClient((r) async {
        requests.add(r);
        if (r.url.path == '/v1/auth') return http.Response('{"providers":["yandex"]}', 200);
        if (r.url.path == '/v1/auth/owner') return verified.future;
        if (r.url.path == '/v1/cities') return catalogue.future;
        return fixture.response(r);
      }));
    }, timeout: const Timeout(Duration(seconds: 45)));
  }

  for (final design in ['glass', 'classic']) {
    for (final shared in [false, true]) {
      testWidgets('$design cold startup shared=$shared: no guessed feed, one exact catalogue', (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'location.city': 'msk',
          'account.session': 'owner-test',
        });
        final catalogue = Completer<http.Response>();
        final requests = <http.Request>[];
        await http.runWithClient(() async {
          final (account, policy) = await mount(tester, address: shared ? exact : publicSite, design: design);
          await tester.pump(const Duration(milliseconds: 32));
          await tester.pump(const Duration(milliseconds: 32));
          expect(policy.isOpen, isTrue);
          expect(find.byType(SteriaApp), findsOneWidget);
          if (!shared) expect(find.byType(InitialCityCatalogueLoading), findsOneWidget);
          expect(find.text('Здания Петербурга'), findsNothing);
          expect(find.byType(BuildingReliabilitySummary), findsNothing);
          expect(requests.where((r) => r.url.path == '/v1/city/houses'), isEmpty);
          expect(requests.where((r) => r.url.path == '/v1/cities'), hasLength(1));
          if (shared) expect(requests.any((r) => r.url.path == '/v1/feature/${fixture.id('msk')}'), isTrue);
          final cities = tester.element(find.byType(SteriaApp)).read<CityCubit>();
          expect(cities.awaitingInitialCatalogue, isTrue);
          catalogue.complete(fixture.jsonResponse(fixture.catalog()));
          await tester.pump(const Duration(milliseconds: 32));
          await tester.pump(const Duration(milliseconds: 32));
          await tester.pump(const Duration(milliseconds: 100));
          expect(cities.awaitingInitialCatalogue, isFalse);
          expect(cities.state.id, 'msk');
          expect(find.byType(InitialCityCatalogueLoading), findsNothing);
          if (shared) {
            expect(find.byType(BuildingReliabilitySummary), findsOneWidget);
            // The hidden search page may not mount until the exact route
            // returns. Do not require a needless background feed GET.
            final hiddenFeed = requests.where((r) => r.url.path == '/v1/city/houses');
            expect(hiddenFeed.length, lessThanOrEqualTo(1));
            expect(hiddenFeed.every((r) => r.url.queryParameters['city'] == 'msk'), isTrue);
            Navigator.of(tester.element(find.byType(BuildingReliabilitySummary))).pop();
            await tester.pump(const Duration(milliseconds: 32));
            await tester.pump(const Duration(milliseconds: 32));
            await tester.pump(const Duration(milliseconds: 400));
          }
          final feed = requests.where((r) => r.url.path == '/v1/city/houses');
          expect(feed, hasLength(1));
          expect(feed.single.url.queryParameters['city'], 'msk');
          expect(requests.where((r) => r.url.path == '/v1/cities'), hasLength(1));
          expect(requests.every((r) => r.method == 'GET'), isTrue);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle(const Duration(milliseconds: 16), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
          var accountClosed = false;
          unawaited(account.close().then<void>((_) { accountClosed = true; }));
          await tester.pump();
          expect(accountClosed, isTrue);
        }, () => MockClient((r) async {
          requests.add(r);
          if (r.url.path == '/v1/auth') return http.Response('{"providers":["yandex"]}', 200);
          if (r.url.path == '/v1/auth/owner') return http.Response('{"owner":true}', 200);
          if (r.url.path == '/v1/cities') return catalogue.future;
          return fixture.response(r);
        }));
      }, timeout: const Timeout(Duration(seconds: 45)));
    }

    testWidgets('$design cached choice wins pending refresh, signout discards held reply', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design,
        'appearance.animations': false,
        'location.city': 'msk',
        'location.cities': jsonEncode(fixture.catalog()),
        'account.session': 'owner-test',
      });
      final catalogue = Completer<http.Response>();
      final next = Completer<http.Response>();
      final requests = <http.Request>[];
      var reads = 0;
      await http.runWithClient(() async {
        final (account, policy) = await mount(tester, address: publicSite, design: design);
        await tester.pump(const Duration(milliseconds: 32));
        await tester.pump(const Duration(milliseconds: 32));
        final cities = tester.element(find.byType(SteriaApp)).read<CityCubit>();
        var chose = false;
        unawaited(cities.choose(cities.cities.singleWhere((city) => city.id == 'bangkok'))
            .then<void>((_) { chose = true; }));
        await tester.pump();
        expect(chose, isTrue);
        expect(cities.state.id, 'bangkok');
        catalogue.complete(fixture.jsonResponse(fixture.catalog()));
        await tester.pump();
        await tester.pump();
        expect(cities.state.id, 'bangkok');
        var drained = false;
        unawaited(cities.refresh().then<void>((_) { drained = true; }));
        await tester.pump();
        expect(reads, 2);
        final epoch = policy.generation;
        var signedOut = false;
        unawaited(account.signOut().then<void>((_) { signedOut = true; }));
        await tester.pumpAndSettle(const Duration(milliseconds: 16), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
        expect(signedOut, isTrue);
        expect(policy.isCurrent(epoch), isFalse);
        expect(find.byType(SteriaApp), findsNothing);
        expect((await SharedPreferences.getInstance()).containsKey('location.cities'), isFalse);
        expect(drained, isTrue);
        next.complete(fixture.jsonResponse(fixture.catalog()));
        await tester.pumpAndSettle(const Duration(milliseconds: 16), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
        expect((await SharedPreferences.getInstance()).containsKey('location.cities'), isFalse);
        expect(find.byType(SteriaApp), findsNothing);
        expect(requests.every((r) => r.method == 'GET'), isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle(const Duration(milliseconds: 16), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
        var accountClosed = false;
        unawaited(account.close().then<void>((_) { accountClosed = true; }));
        await tester.pump();
        expect(accountClosed, isTrue);
      }, () => MockClient((r) async {
        requests.add(r);
        if (r.url.path == '/v1/auth') return http.Response('{"providers":["yandex"]}', 200);
        if (r.url.path == '/v1/auth/owner') return http.Response('{"owner":true}', 200);
        if (r.url.path == '/v1/cities') return ++reads == 1 ? catalogue.future : next.future;
        return fixture.response(r);
      }));
    }, timeout: const Timeout(Duration(seconds: 45)));
  }

  for (final design in ['glass', 'classic']) {
    testWidgets('$design cold map route waits neutrally and restores exact city map', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design,
        'appearance.animations': false,
        'location.city': 'msk',
        'account.session': 'owner-test',
      });
      tester.binding.platformDispatcher.defaultRouteNameTestValue = '/map';
      addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
      final catalogue = Completer<http.Response>();
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        final (account, _) = await mount(tester, address: publicSite, design: design);
        await tester.pump(const Duration(milliseconds: 32));
        await tester.pump(const Duration(milliseconds: 32));
        final app = tester.element(find.byType(SteriaApp));
        final nav = app.read<NavigatorBloc>();
        final cities = app.read<CityCubit>();
        expect(nav.state, SteriaDestination.map);
        expect(find.byType(InitialCityCatalogueLoading), findsOneWidget);
        expect(find.byType(CityMapPage), findsNothing);
        expect(requests.where((r) => r.url.path == '/v1/city/houses'), isEmpty);
        catalogue.complete(fixture.jsonResponse(fixture.catalog()));
        await tester.pump(const Duration(milliseconds: 32));
        await tester.pump(const Duration(milliseconds: 32));
        expect(nav.state, SteriaDestination.map);
        expect(cities.state.id, 'msk');
        expect(find.byType(CityMapPage), findsOneWidget);
        expect(requests.where((r) => r.url.path == '/v1/cities'), hasLength(1));
        expect(requests.every((r) => r.method == 'GET'), isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle(const Duration(milliseconds: 16), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
        var accountClosed = false;
        unawaited(account.close().then<void>((_) { accountClosed = true; }));
        await tester.pump();
        expect(accountClosed, isTrue);
      }, () => MockClient((r) async {
        requests.add(r);
        if (r.url.path == '/v1/auth') return http.Response('{"providers":["yandex"]}', 200);
        if (r.url.path == '/v1/auth/owner') return http.Response('{"owner":true}', 200);
        if (r.url.path == '/v1/cities') return catalogue.future;
        return fixture.response(r);
      }));
    }, timeout: const Timeout(Duration(seconds: 45)));
  }

  for (final design in ['glass', 'classic']) {
    for (final session in [null, 'old-nonowner']) {
      testWidgets('$design $session explicit public: exact shared card, no private catalogue or action', (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design, 'appearance.animations': false,
          'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
          'location.city': 'msk',
          'location.cities': json.encode({'cities': [City.spb.toJson()]}),
          if (session != null) 'account.session': session,
        });
        final requests = <http.Request>[];
        var public = true;
        await http.runWithClient(() async {
          final (account, policy) = await mount(tester, address: exact, design: design);
          await tester.pumpAndSettle();
          expect(policy.isGuest, isTrue);
          expect(policy.isOpen, isFalse);
          expect(account.state.session, isNull);
          expect(find.byType(SteriaApp), findsOneWidget);
          expect(find.byType(BuildingReliabilitySummary), findsOneWidget);
          expect(find.text('Найти сведения'), findsNothing);
          expect(find.text('Дополнить карточку'), findsNothing);
          expect(find.text('Нарисовать'), findsNothing);
          expect(find.text('Промпт'), findsNothing);
          expect(find.text('Ход поиска'), findsNothing);
          expect(find.text('Фото пока не опубликовано'), findsWidgets);
          expect(tester.element(find.byType(SteriaApp)).read<CityCubit>().publicScope, isTrue);
          expect(requests.any((r) => r.url.path == '/v1/feature/${fixture.id('msk')}'), isTrue);
          final reads=requests.where((r)=>r.url.path.startsWith('/v1/feature/')||r.url.path.startsWith('/v1/building-research/')).length;
          await tester.pump(const Duration(seconds:15));await tester.pumpAndSettle();
          expect(requests.where((r)=>r.url.path.startsWith('/v1/feature/')||r.url.path.startsWith('/v1/building-research/')).length,reads);
          expect(requests.where((r) => r.url.path != '/v1/auth/owner').every((r) =>
            r.method == 'GET' && !r.headers.containsKey('Authorization')), isTrue);
          expect((await SharedPreferences.getInstance()).getString('location.cities'), isNull);
          final epoch = policy.generation;
          // The periodic production recheck must preserve the same guest
          // scope when true, and close it on missing/failed capability.
          await tester.pump(const Duration(minutes:1));
          await tester.pumpAndSettle();
          expect(policy.isCurrent(epoch),isTrue);
          public = false;
          await tester.pump(const Duration(minutes:1));
          await tester.pumpAndSettle();
          expect(policy.isCurrent(epoch), isFalse);
          expect(find.byType(SteriaApp), findsNothing);
          expect(find.byKey(const ValueKey('owner-access-shell')), findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          await account.close();
        }, () => MockClient((r) async {
          requests.add(r);
          if (r.url.path == '/v1/auth') return fixture.jsonResponse({
            'providers': ['yandex'], if (public) 'public_read_only': true,
          });
          if (r.url.path == '/v1/auth/owner') return http.Response('{}', 403);
          if (r.url.path == '/v1/feature/${fixture.id('msk')}') {
            final detail = fixture.detail('msk');
            final house = Map<String,dynamic>.from(detail['house'] as Map)
              ..remove('illustration')..remove('illustration_beta')..remove('purpose_url');
            return fixture.jsonResponse({...detail, 'house':house,
              'photo_status':session==null?'not_published':'searching',
              if(session!=null)...{'status':'researching','purpose_status':'searching',
                'purpose_stage':'research','research_scope':'building','research_algorithm':'managed',
                'research_refresh_available':true,'photo_search_available':true}});
          }
          if (r.url.path.startsWith('/v1/building-research/')) return fixture.jsonResponse({
            'city':'msk','id':fixture.id('msk'),'status':session==null?'partial':'running',
            'reason':'public_read_only','search_available':session!=null,
            'free_search_available':session!=null,'entry_available':session!=null,
            if(session!=null)...{'free_status':'running','auto_status':'running',
              'auto_image_status':'reserved','job_id':'stale-owner-job','quota':{'owner':true}},

            'building_facts':{},'missing_fields':['years'],'filtered_fields':[],
          });
          if (r.url.path == '/v1/city/houses') return fixture.jsonResponse({'houses':[], 'total':0});
          return fixture.response(r);
        }));
      });
    }
  }

  for (final design in ['glass','classic']) {
    testWidgets('$design guest settings with enlarged text expose only stored-data accuracy and owner login', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      final previousError=FlutterError.onError;
      FlutterError.onError=(details){debugPrint(details.toString());previousError?.call(details);};
      addTearDown(()=>FlutterError.onError=previousError);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({
        'appearance.design':design,'appearance.animations':false,'location.city':'msk',
        'location.hidden_treasures_beta':true,
      });
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        final (account,policy) = await mount(tester,address:publicSite,design:design,width:320);
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(SteriaApp));
        final cities = context.read<CityCubit>();
        expect(cities.publicScope,isTrue);
        expect(cities.hiddenTreasures,isFalse);
        await cities.setHiddenTreasures(true);
        expect(cities.hiddenTreasures,isFalse);
        context.read<NavigatorBloc>().add(const NavigatorChangePageByIndex(SteriaDestination.settings));
        await tester.pumpAndSettle();
        Future<void> reveal(String label) async {
          for(var i=0;i<8 && find.text(label).evaluate().isEmpty;i++){
            await tester.dragFrom(Offset(tester.view.physicalSize.width/2,680),const Offset(0,-400));
            await tester.pumpAndSettle();
          }
          expect(find.text(label),findsOneWidget);
        }
        await reveal('Вход владельца через Яндекс');
        await reveal('Точность сведений из базы');
        expect(find.text('Мои рисунки'),findsNothing);
        expect(find.text('Сбросить рисунки ИИ'),findsNothing);
        expect(find.text('Рисунки ИИ'),findsNothing);
        await cities.setResearchAccuracy(ResearchAccuracy.strict);
        await tester.pumpAndSettle();
        expect(find.text('Только проверенные сохранённые сведения.'),findsOneWidget);
        await cities.setResearchAccuracy(ResearchAccuracy.expanded);
        await tester.pumpAndSettle();
        expect(find.text('Все допустимые сохранённые сведения о точном здании, с пометками ИИ и разночтениями.'),findsOneWidget);
        expect(policy.isGuest,isTrue);
        expect(requests.every((r)=>r.method=='GET' && !r.headers.containsKey('Authorization') &&
          !r.url.path.startsWith('/v1/admin/') && !r.url.path.startsWith('/v1/illustrations')),isTrue);
        expect(tester.takeException(),isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await account.close();
      },()=>MockClient((r) async {
        requests.add(r);
        if(r.url.path=='/v1/auth')return fixture.jsonResponse({'providers':['yandex'],'public_read_only':true});
        if(r.url.path=='/v1/city/houses')return fixture.jsonResponse({'houses':[],'total':0});
        return fixture.response(r);
      }));
    });
  }

  for (final supported in [true,false]) {
    testWidgets('guest SPB bounded feed supported=$supported never uses bundled owner rows', (tester) async {
      SharedPreferences.setMockInitialValues({'appearance.design':'glass','appearance.animations':false,'location.city':'spb'});
      final requests=<http.Request>[];
      final rows=List.generate(7,(i){
        final address='Набережная, ${i+1}',lat=59.9+i/1000,lon=30.3;
        return {'city_id':'spb','legacy_id':legacyBuildingId(address,lat,lon),
          'r_name':'Публичный петербургский дом ${i+1}','r_adress':address,
          'r_years_string':'1900','lat':lat,'lon':lon};
      });
      await http.runWithClient(() async {
        final (account,policy)=await mount(tester,address:publicSite,design:'glass');
        await tester.pumpAndSettle();
        expect(policy.isGuest,isTrue);
        expect(find.text('Исаакиевский собор'),findsNothing);
        if(supported){
          expect(find.text('Публичный петербургский дом 1'),findsOneWidget);
          for(var i=0;i<7 && find.text('Показать ещё').evaluate().isEmpty;i++){
            await tester.dragFrom(const Offset(180,650),const Offset(0,-400));
            await tester.pumpAndSettle();
          }
          expect(find.text('Показать ещё'),findsOneWidget);
          await tester.ensureVisible(find.text('Показать ещё'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Показать ещё'));await tester.pumpAndSettle();
          for(var i=0;i<4 && find.text('Публичный петербургский дом 7').evaluate().isEmpty;i++){
            await tester.dragFrom(const Offset(180,650),const Offset(0,-250));await tester.pumpAndSettle();
          }
          expect(find.text('Публичный петербургский дом 7'),findsOneWidget);
          expect(requests.where((r)=>r.url.path=='/v1/city/houses').map((r)=>r.url.queryParameters['offset']),['0','6']);
        }else{
          expect(find.text('Каталог Петербурга пока недоступен. Воспользуйтесь поиском.'),findsOneWidget);
        }
        expect(requests.every((r)=>r.method=='GET'&&!r.headers.containsKey('Authorization')),isTrue);
        expect(requests.where((r)=>r.url.path.startsWith('/v1/photo/')),isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());await tester.pumpAndSettle();await account.close();
      },()=>MockClient((r) async {
        requests.add(r);
        if(r.url.path=='/v1/auth')return fixture.jsonResponse({'providers':['yandex'],'public_read_only':true});
        if(r.url.path=='/v1/city/houses'){
          expect(r.url.queryParameters['limit'],'6');
          if(!supported)return http.Response('',400);
          final offset=int.parse(r.url.queryParameters['offset']!);
          return fixture.jsonResponse({'houses':rows.skip(offset).take(6).toList(),'total':7,if(offset==0)'next_offset':6});
        }
        return fixture.response(r);
      }));
    });
  }

  for (final guest in [true,false]) {
    testWidgets('actual main: ${guest?'guest':'owner'} gate denial immediately removes scope', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design':'glass','appearance.animations':false,
        'onboarding.seen':true,'release.seenVersion':'99.99.99',
        'location.city':'msk','location.cities':json.encode(fixture.catalog()),
        if(!guest)'account.session':'owner-test',
      });
      var denied=false;
      await http.runWithClient(() async {
        await tester.pumpWidget(await production.prepareSteriaApp(publicSite));
        await tester.pumpAndSettle();
        final policy=OwnerAccessTransport.active!;
        expect(policy.isGuest,guest);
        expect(policy.isOpen,!guest);
        expect(find.byType(SteriaApp),findsOneWidget);
        denied=true;
        final old=policy.generation;
        await expectLater(get(Uri.parse(HouseRepository.baseUrl).resolve('/v1/cities')),
          throwsA(isA<http.ClientException>()));
        await tester.pumpAndSettle();
        expect(policy.isCurrent(old),isFalse);
        expect(find.byKey(const ValueKey('owner-access-shell')),findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },()=>MockClient((r) async {
        if(r.url.path=='/v1/auth')return fixture.jsonResponse({'providers':['yandex'],if(guest&&!denied)'public_read_only':true});
        if(r.url.path=='/v1/auth/owner')return fixture.jsonResponse({'owner':true});
        if(denied)return http.Response('{}',401,headers:{'x-steria-owner-gate':'denied'});
        if(r.url.path=='/v1/city/houses')return fixture.jsonResponse({'houses':[],'total':0});
        return fixture.response(r);
      }));
    });
  }

  testWidgets('owner login keeps exact target through existing verifier callback', (tester) async {
    SharedPreferences.setMockInitialValues({
      'appearance.design': 'glass',
      'appearance.animations': false,
    });
    final left = <Uri>[], rewritten = <Uri>[];
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      final (guest, _) = await mount(tester, address: exact, design: 'glass', left: left);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('owner-access-sign-in')));
      await tester.pumpAndSettle();
      expect(left.single.path, '/v1/auth/start');
      expect(left.single.queryParameters['provider'], 'yandex');
      expect(left.single.queryParameters.containsKey('session'), isFalse);
      expect((await SharedPreferences.getInstance()).getString('account.house'),
          'steria-shared://msk/${fixture.id('msk')}');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await guest.close();
      final (owner, _) = await mount(
        tester,
        address: publicSite.replace(queryParameters: {'signin': 'fixture-ticket'}),
        design: 'glass',
        rewritten: rewritten,
      );
      await settlePrivate(tester);
      expect(find.byType(BuildingReliabilitySummary), findsOneWidget);
      expect(rewritten.single.queryParameters.containsKey('signin'), isFalse);
      final status = requests.indexWhere((r) => r.url.path == '/v1/auth/owner');
      final firstPrivate = requests.indexWhere((r) => r.url.path == '/v1/cities');
      expect(status, greaterThanOrEqualTo(0));
      expect(firstPrivate, greaterThan(status));
      expect(requests.where((r) => r.method == 'POST').map((r) => r.url.path),
          ['/v1/auth/session']);
      expect(requests.any((r) => r.url.path == '/v1/feature/${fixture.id('msk')}'), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await owner.close();
    }, () => MockClient((r) async {
      requests.add(r);
      if (r.url.path == '/v1/auth') return http.Response('{"providers":["yandex"]}', 200);
      if (r.url.path == '/v1/auth/session') return http.Response('{"session":"owner-test"}', 200);
      if (r.url.path == '/v1/auth/owner') return http.Response('{"owner":true}', 200);
      return fixture.response(r);
    }));
  });
}
