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
import 'package:steriaf/bloc/onboarding/onboarding_cubit.dart';
import 'package:steriaf/bloc/release/release_cubit.dart';
import 'package:steriaf/bloc/theme/theme.dart';
import 'package:steriaf/main.dart';
import 'package:steriaf/ui/account/owner_access_gate.dart';
import 'package:steriaf/ui/widgets/building_reliability.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/ui/widgets/house_image.dart';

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
}) async {
  tester.view.physicalSize = Size(design == 'classic' ? 320 : 390, 844);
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
    onDenied: () => unawaited(account.expired()),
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
