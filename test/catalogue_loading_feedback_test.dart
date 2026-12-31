import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_backend_image.dart';
import 'package:steriaf/api/owner_http.dart' show OwnerAccessTransport;
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/main.dart' show SteriaApp;
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/catalogue_loading.dart';
import 'package:steriaf/ui/widgets/steria_feedback.dart';
import 'package:steriaf/ui/widgets/samui_feed.dart';
import 'featured_city_home_test.dart' as fixture;
import 'metropolises_test.dart' as metro;
import 'nyc_manhattan_test.dart' as nyc;
import 'owner_access_gate_test.dart' as auth;

Finder get _skeleton => find.byType(CatalogueSkeletonCards, skipOffstage: false);
Finder get _delayed => find.descendant(
  of: find.byType(SamuiFeed, skipOffstage: false),
  matching: find.byType(DelayedStaticLoading, skipOffstage: false),
  skipOffstage: false,
);
Finder get _photos => find.descendant(
  of: _skeleton,
  matching: find.byKey(const ValueKey('catalogue-skeleton-photo'), skipOffstage: false),
  skipOffstage: false,
);
bool _visible(WidgetTester tester) => tester.widget<Visibility>(
  find.descendant(of: _delayed,
      matching: find.byType(Visibility, skipOffstage: false),
      skipOffstage: false).first,
).visible;

Future<void> _waitForSkeleton(WidgetTester tester) async {
  // Advance bounded frames for dark theme/accessibility bootstrap; stop as
  // soon as the real loading component is mounted (well before its delay).
  for (var i = 0; i < 40 && _delayed.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(find.byType(SteriaApp), findsOneWidget);
  final city = tester.element(find.byType(SteriaApp)).read<CityCubit>();
  expect(find.byType(SamuiFeed), findsOneWidget,
      reason: 'city=${city.state.id}, waiting=${city.awaitingInitialCatalogue}');
  expect(_delayed, findsOneWidget,
      reason: 'city=${city.state.id}, feedCache=${city.feedCache(city.state.id)?.length}, delayed keys=${tester.widgetList<DelayedStaticLoading>(find.byType(DelayedStaticLoading, skipOffstage: false)).map((it) => it.key).toList()}');
}

void main() {
  tearDown(() {
    OwnerAccessTransport.active?.revoke();
    OwnerAccessTransport.active = null;
  });

  testWidgets('static placeholder has exact 199/200ms threshold and no idle frames', (tester) async {
    const key = ValueKey('delay-probe');
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: DelayedStaticLoading(
        key: key,
        reserveSpace: true,
        child: SizedBox(width: 80, height: 120),
      ),
    )));
    final visible = find.descendant(of: find.byKey(key), matching: find.byType(Visibility));
    expect(tester.widget<Visibility>(visible).visible, isFalse);
    await tester.pump(const Duration(milliseconds: 199));
    expect(tester.widget<Visibility>(visible).visible, isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(tester.widget<Visibility>(visible).visible, isTrue);
    await tester.pumpAndSettle(const Duration(milliseconds: 16), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 2));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  for (final design in ['glass', 'classic']) {
    for (final dark in [false, true]) {
      testWidgets('$design dark=$dark: 200ms static skeleton, actual photo geometry and no provider preload', (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design, 'appearance.animations': false,
          'appearance.themeMode': dark ? 'dark' : 'light',
          'location.city': 'msk', 'location.cities': json.encode(nyc.catalog()),
          'account.session': 'owner-fixture',
        });
        tester.platformDispatcher.textScaleFactorTestValue = dark ? 1.65 : 1;
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(disableAnimations: dark);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
        final result = Completer<http.Response>();
        final requests = <http.Request>[];
        final png = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        );
        await http.runWithClient(() async {
          final (account, policy) = await auth.mount(tester, address: auth.publicSite, design: design);
          tester.view.physicalSize = Size(dark ? 320 : 390, 844);
          await _waitForSkeleton(tester);
          expect(_visible(tester), isFalse);
          expect(_photos, findsNWidgets(2));
          final size = tester.getSize(_photos.first);
          final origin = tester.getTopLeft(_photos.first);
          // The actual route is mounted within the previous 16ms frame. The
          // isolated timer test below verifies the exact 199/200ms boundary.
          await tester.pump(const Duration(milliseconds: 150));
          expect(_visible(tester), isFalse);
          await tester.pump(const Duration(milliseconds: 50));
          expect(_visible(tester), isTrue);
          expect(tester.getSize(_photos.first), size);
          expect(tester.getTopLeft(_photos.first), origin);
          // Large text can move the loading section outside the viewport.
          // Reveal it by ordinary scrolling, not by changing its dimensions.
          if (dark) {
            await Scrollable.ensureVisible(tester.element(_photos.first), alignment: .25);
            await tester.pump();
          }
          final visibleOrigin = tester.getTopLeft(_photos.first);
          expect(tester.getRect(_photos.first).bottom, greaterThan(0));
          expect(visibleOrigin.dy, lessThan(844));
          expect(find.byType(LinearProgressIndicator), findsNothing);
          expect(find.byType(CircularProgressIndicator), findsNothing);
          await tester.pumpAndSettle(const Duration(milliseconds: 16), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 2));
          expect(tester.binding.hasScheduledFrame, isFalse);
          expect(requests.where((r) => r.url.path.startsWith('/v1/photo/')), isEmpty);
          result.complete(metro.jsonResponse({
            'featured_houses': [fixture.row('msk', 1), fixture.row('msk', 2)],
            'houses': [], 'total': 2,
          }));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 16));
          final first = find.byKey(ValueKey('feed-house-msk-${fixture.id('msk', 1)}'));
          expect(first, findsOneWidget);
          expect(_skeleton, findsNothing);
          final realPhoto = find.descendant(
            of: first, matching: find.byKey(ValueKey(design == 'glass'
                ? 'discover-card-photo' : 'classic-discovery-photo')),
          );
          expect(tester.getSize(realPhoto), size);
          expect(tester.getTopLeft(realPhoto).dy, closeTo(visibleOrigin.dy, 1));
          final context = tester.element(first);
          final images = tester.widgetList<Image>(find.byType(Image))
              .map((image) => image.image).whereType<OwnerBackendImage>().toSet();
          await tester.runAsync(() async {
            for (final image in images) await precacheImage(image, context);
          });
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.text('Фото не загрузилось'), findsNothing);
          expect(requests.where((r) => r.url.path == '/v1/city/houses'), hasLength(1));
          expect(requests.every((r) => r.method == 'GET' &&
              !r.url.path.contains('/entry') &&
              !r.url.path.contains('/building-research')), isTrue);
          expect(tester.takeException(), isNull);
          await account.signOut();
          await tester.pumpAndSettle();
          expect(policy.isOpen, isFalse);
          expect(_skeleton, findsNothing);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          await account.close();
        }, () => MockClient((r) async {
          requests.add(r);
          if (r.url.path == '/v1/auth') return metro.jsonResponse({'providers':['yandex']});
          if (r.url.path == '/v1/auth/owner') return metro.jsonResponse({'owner':true});
          if (r.url.path == '/v1/cities') return metro.jsonResponse(nyc.catalog());
          if (r.url.path == '/v1/city/houses') return result.future;
          if (r.url.path.startsWith('/v1/photo/')) return http.Response.bytes(png, 200);
          return http.Response('', 404);
        }));
      });
    }

    testWidgets('$design: fast response never reveals skeleton; late old city cannot replace current city', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design, 'appearance.animations': false,
        'location.city': 'msk', 'location.cities': json.encode(nyc.catalog()),
        'account.session': 'owner-fixture',
      });
      final old = Completer<http.Response>();
      final current = Completer<http.Response>();
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        final (account, _) = await auth.mount(tester, address: auth.publicSite, design: design);
        await _waitForSkeleton(tester);
        await tester.pump(const Duration(milliseconds: 100));
        expect(_visible(tester), isFalse);
        final cities = tester.element(find.byType(SteriaApp)).read<CityCubit>();
        await cities.choose(cities.cities.singleWhere((city) => city.id == 'bangkok'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        current.complete(metro.jsonResponse({
          'houses': [fixture.row('bangkok', 2, hasPhoto: false)], 'total': 1,
        }));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(_skeleton, findsNothing);
        expect(find.text(fixture.name('bangkok', 2)), findsOneWidget);
        old.complete(metro.jsonResponse({
          'houses': [fixture.row('msk', 1, hasPhoto: false)], 'total': 1,
        }));
        await tester.pumpAndSettle();
        expect(find.text(fixture.name('msk', 1)), findsNothing);
        expect(find.text(fixture.name('bangkok', 2)), findsOneWidget);
        expect(requests.where((r) => r.url.path == '/v1/city/houses')
            .map((r) => r.url.queryParameters['city']), ['msk','bangkok']);
        expect(requests.every((r) => r.method == 'GET'), isTrue);
        expect(tester.takeException(), isNull);
        await account.signOut();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await account.close();
      }, () => MockClient((r) async {
        requests.add(r);
        if (r.url.path == '/v1/auth') return metro.jsonResponse({'providers':['yandex']});
        if (r.url.path == '/v1/auth/owner') return metro.jsonResponse({'owner':true});
        if (r.url.path == '/v1/cities') return metro.jsonResponse(nyc.catalog());
        if (r.url.path == '/v1/city/houses') {
          return r.url.queryParameters['city'] == 'msk' ? old.future : current.future;
        }
        return http.Response('', 404);
      }));
    });

    testWidgets('$design read failure is persistent and only explicit retry reads', (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.design': design, 'appearance.animations': false,
        'location.city': 'msk', 'location.cities': json.encode(nyc.catalog()),
        'account.session': 'owner-fixture',
      });
      var calls = 0;
      await http.runWithClient(() async {
        final (account, _) = await auth.mount(tester, address: auth.publicSite, design: design);
        for (var i = 0; i < 30 && calls == 0; i++) await tester.pump();
        await tester.pumpAndSettle();
        final error = find.byKey(const ValueKey('feed-error-notice'));
        final retry = find.descendant(of: error, matching: find.text('Повторить'));
        expect(error, findsOneWidget);
        expect(_skeleton, findsNothing);
        await tester.pump(const Duration(seconds: 5));
        expect(error, findsOneWidget);
        expect(calls, 1);
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(calls, 2);
        expect(error, findsNothing);
        expect(find.text(fixture.name('msk', 2)), findsOneWidget);
        await account.signOut();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await account.close();
      }, () => MockClient((r) async {
        expect(r.method, 'GET');
        if (r.url.path == '/v1/auth') return metro.jsonResponse({'providers':['yandex']});
        if (r.url.path == '/v1/auth/owner') return metro.jsonResponse({'owner':true});
        if (r.url.path == '/v1/cities') return metro.jsonResponse(nyc.catalog());
        if (r.url.path == '/v1/city/houses') {
          return ++calls == 1 ? http.Response('', 503) : metro.jsonResponse({
            'houses': [fixture.row('msk', 2, hasPhoto: false)], 'total': 1,
          });
        }
        return http.Response('', 404);
      }));
    });
  }

  testWidgets('glass short confirmation remains above the navigation and dismisses', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(
      theme: glassThemeData(Brightness.dark),
      home: Scaffold(
        body: Stack(children: [
          Center(child: Builder(builder: (context) => TextButton(
            onPressed: () => showSteriaNotice(context, 'Ссылка скопирована'),
            child: const Text('Копировать'),
          ))),
          const Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(key: ValueKey('mock-nav'), height: 78, width: 260),
          ),
        ]),
      ),
    ));
    await tester.tap(find.text('Копировать'));
    await tester.pumpAndSettle();
    final message = find.text('Ссылка скопирована');
    expect(message, findsOneWidget);
    expect(tester.getRect(message).bottom,
        lessThan(tester.getRect(find.byKey(const ValueKey('mock-nav'))).top));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(message, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
