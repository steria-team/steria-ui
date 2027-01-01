import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/metropolis_house_loader.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'metropolises_test.dart' as fixture;

import 'package:steriaf/ui/widgets/building_card_loader.dart';

const _error =
    'Не удалось загрузить сведения. Показаны только ранее доступные данные.';
const _retry = 'Повторить проверку';

class _RecordingLauncher extends UrlLauncherPlatform {
  final urls = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    urls.add(url);
    return true;
  }
}

// Hold each read until the test has interacted with the pending card.
class _Reads {
  final requests = <http.Request>[];
  final replies = <Completer<http.Response>>[];

  Future<http.Response> handle(http.Request request) {
    requests.add(request);
    final reply = Completer<http.Response>();
    replies.add(reply);
    return reply.future;
  }

  void expectCities(List<String> cities) {
    expect(requests.map((r) => '${r.method} ${r.url.path}?${r.url.query}'), [
      for (final city in cities)
        'GET /v1/feature/${fixture.id(city)}?city=$city',
    ]);
  }
}

Future<void> _withCard(
  WidgetTester tester,
  Future<void> Function(CityCubit cities, _Reads reads) run,
) async {
  SharedPreferences.setMockInitialValues({
    'location.city': 'msk',
    'location.cities': jsonEncode(fixture.catalog()),
  });
  final cities = await CityCubit.load();
  addTearDown(cities.close);
  final reads = _Reads();
  await http.runWithClient(() async {
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: cities),
          BlocProvider(create: (_) => AccountCubit()),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).pushNamed('/card'),
                child: const Text('Открыть карточку'),
              ),
            ),
          ),
          routes: {
            '/card': (context) {
              final city = cities.state.id;
              return MetropolisHouseLoader(
                seed: HouseData(
                  name: 'Контур $city',
                  address: '',
                  cityId: city,
                  featureId: fixture.id(city),
                ),
                builder: (context, house, panel, loading, history) => Scaffold(
                  appBar: AppBar(title: Text(house.name)),
                  body: SingleChildScrollView(
                    child: Column(
                      children: [
                        CardReadStatus(loading: loading),
                        panel,
                      ],
                    ),
                  ),
                ),
              );
            },
          },
        ),
      ),
    );
    await _open(tester);
    await run(cities, reads);
  }, () => MockClient(reads.handle));
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('Открыть карточку'));
  await tester.pump();
  // Finish navigation without waiting on the pending request.
  await tester.pump(const Duration(milliseconds: 400));
  expect(find.text('Загружаю сведения…'), findsOneWidget);
}

void main() {
  testWidgets(
    '503 preserves the contour until an explicit retry returns metadata only',
    (tester) async {
      await _withCard(tester, (_, reads) async {
        expect(find.text('Контур msk'), findsOneWidget);
        reads.replies.single.complete(http.Response('', 503));
        await tester.pumpAndSettle();
        expect(find.text(_error), findsOneWidget);
        expect(find.text('Контур msk'), findsOneWidget);
        await tester.pump(const Duration(seconds: 30));
        reads.expectCities(['msk']);

        await tester.tap(find.text(_retry));
        await tester.pump();
        expect(find.text('Загружаю сведения…'), findsOneWidget);
        expect(find.text(_retry), findsNothing);
        expect(find.text(_error), findsNothing);
        reads.replies.last.complete(
          fixture.jsonResponse({
            'city': 'msk',
            'id': fixture.id('msk'),
            'status': 'metadata_only',
          }),
        );
        await tester.pumpAndSettle();
        expect(find.text('Контур msk'), findsOneWidget);
        expect(find.text(_retry), findsNothing);
        expect(find.text('Загружаю сведения…'), findsNothing);
        reads.expectCities(['msk', 'msk']);
      });
    },
  );

  testWidgets(
    'wrong feature is rejected and retry renders only eligible source links',
    (tester) async {
      final previousLauncher = UrlLauncherPlatform.instance;
      final launcher = _RecordingLauncher();
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = previousLauncher);
      await _withCard(tester, (_, reads) async {
        reads.replies.single.complete(
          fixture.jsonResponse({
            ...fixture.detail('msk'),
            'id': 'msk-osm-way-99',
          }),
        );
        await tester.pumpAndSettle();
        expect(find.text('Контур msk'), findsOneWidget);
        expect(find.text(fixture.title('msk')), findsNothing);
        expect(find.text(_error), findsOneWidget);
        final disclosure = find.byKey(
          const ValueKey('building-data-disclosure'),
        );
        await tester.ensureVisible(disclosure);
        await tester.tap(find.text('Об источниках и данных'));
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(TextButton, 'Dataset fixture'),
          findsNothing,
        );
        expect(launcher.urls, isEmpty);
        await tester.tap(find.text('Об источниках и данных'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text(_retry));
        await tester.tap(find.text(_retry));
        await tester.pump();
        reads.replies.last.complete(
          fixture.jsonResponse({
            ...fixture.detail('msk'),
            'sources': [
              {'url': 'https://archive.example/42'},
              {'url': 'http://archive.example/42', 'title': 'HTTP'},
              {'url': 'https://user@archive.example/42', 'title': 'User info'},
            ],
          }),
        );
        await tester.pumpAndSettle();
        expect(find.text(fixture.title('msk')), findsOneWidget);
        expect(find.text('Контур msk'), findsNothing);
        expect(find.text(_error), findsNothing);
        final source = find.widgetWithText(TextButton, 'archive.example');
        expect(source, findsNothing);
        await tester.ensureVisible(disclosure);
        await tester.tap(find.text('Об источниках и данных'));
        await tester.pumpAndSettle();
        expect(source, findsOneWidget);
        expect(find.text('HTTP'), findsNothing);
        expect(find.text('User info'), findsNothing);
        expect(launcher.urls, isEmpty);
        await tester.ensureVisible(source);
        await tester.tap(source);
        await tester.pump();
        expect(launcher.urls, ['https://archive.example/42']);
        reads.expectCities(['msk', 'msk']);
      });
    },
  );

  testWidgets(
    'closing and reopening the contour isolates a late failure from the new card',
    (tester) async {
      await _withCard(tester, (_, reads) async {
        final oldRead = reads.replies.single;
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(MetropolisHouseLoader), findsNothing);
        await _open(tester);
        reads.replies.last.complete(
          fixture.jsonResponse(fixture.detail('msk')),
        );
        await tester.pumpAndSettle();
        expect(find.text(fixture.title('msk')), findsOneWidget);

        oldRead.complete(http.Response('', 503));
        await tester.pumpAndSettle();
        expect(find.text(fixture.title('msk')), findsOneWidget);
        expect(find.text(_error), findsNothing);
        expect(find.text(_retry), findsNothing);
        reads.expectCities(['msk', 'msk']);
      });
    },
  );

  testWidgets(
    'switching city closes the Moscow card and ignores its late success in Bangkok',
    (tester) async {
      await _withCard(tester, (cities, reads) async {
        final moscow = reads.replies.single;
        await cities.choose(
          cities.cities.singleWhere((city) => city.id == 'bangkok'),
        );
        await tester.pumpAndSettle();
        expect(find.byType(MetropolisHouseLoader), findsNothing);
        await _open(tester);
        moscow.complete(fixture.jsonResponse(fixture.detail('msk')));
        await tester.pump();
        expect(find.text('Контур bangkok'), findsOneWidget);
        expect(find.text(fixture.title('msk')), findsNothing);
        expect(find.text('Загружаю сведения…'), findsOneWidget);

        reads.replies.last.complete(
          fixture.jsonResponse(fixture.detail('bangkok')),
        );
        await tester.pumpAndSettle();
        expect(find.text(fixture.title('bangkok')), findsOneWidget);
        reads.expectCities(['msk', 'bangkok']);
      });
    },
  );

  testWidgets(
    'unrelated preference preserves the pending card and disabling metropolises dismisses it',
    (tester) async {
      await _withCard(tester, (cities, reads) async {
        await cities.setHiddenTreasures(true);
        await tester.pump();
        expect(find.text('Контур msk'), findsOneWidget);
        expect(find.text('Загружаю сведения…'), findsOneWidget);
        await cities.setMetropolises(false);
        await tester.pump();
        // The card is still mounted during the reverse route animation.
        reads.replies.single.complete(
          fixture.jsonResponse(fixture.detail('msk')),
        );
        await tester.pump();
        expect(find.text(fixture.title('msk')), findsNothing);
        await tester.pumpAndSettle();
        expect(find.byType(MetropolisHouseLoader), findsNothing);
        expect(find.text('Открыть карточку'), findsOneWidget);
        expect(cities.state.id, 'spb');
        reads.expectCities(['msk']);
      });
    },
  );
}
