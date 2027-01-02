import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/api/owner_backend_image.dart';
import 'package:steriaf/api/owner_http.dart' show OwnerAccessTransport;
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/widgets/building_card_loader.dart';
import 'package:steriaf/ui/widgets/house_card.dart';
import 'package:steriaf/ui/widgets/samui_feed.dart';

import 'featured_city_home_test.dart' as feed;
import 'metropolises_test.dart' as metro;
import 'nyc_manhattan_test.dart' as nyc;
import 'owner_access_gate_test.dart' as auth;

Finder _row(int i) =>
    find.byKey(ValueKey('feed-house-msk-${feed.id('msk', i)}'));

// Count the actual card elements, including the viewport cache extent.
// Glass assigns the feature ID to its private card, Classic uses HouseCard.
final _cards = find.descendant(
  of: find.byType(SamuiFeed),
  skipOffstage: false,
  matching: find.byWidgetPredicate(
    (w) =>
        w is HouseCard ||
        (w.key is ValueKey<String?> &&
            (w.key! as ValueKey<String?>).value?.startsWith('msk-osm-way-') ==
                true),
    skipOffstage: false,
  ),
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  // Wait for decoding only for providers already mounted by the real list.
  final decoded = <OwnerBackendImage>{};
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    final images = tester
        .widgetList<Image>(find.byType(Image, skipOffstage: false))
        .map((w) => w.image)
        .whereType<OwnerBackendImage>()
        .where(decoded.add)
        .toSet();
    if (images.isEmpty) continue;
    final context = tester.element(find.byType(SamuiFeed));
    await tester.runAsync(() async {
      for (final image in images) {
        await precacheImage(image, context);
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
    // A synthetic first window like catalogue_lazy_test: the same four
    // photos with a growing text-only tail. The real request limit stays 20.
    for (final count in [20, 100, 500]) {
      testWidgets('$design $count loaded rows: scroll, return, append', (
        tester,
      ) async {
        BuiltInMapCachingProvider.getOrCreateInstance(
          cacheDirectory: '.dart_tool/feed_scroll_tiles',
          readOnly: true,
        );
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': true,
          'location.city': 'msk',
          'location.cities': json.encode(nyc.catalog()),
          'account.session': 'fixture-owner',
        });
        final requests = <http.Request>[];
        final png = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        );
        final page = Completer<http.Response>();
        final offsets = <String?>[];
        await http.runWithClient(
          () async {
            final (account, _) = await auth.mount(
              tester,
              address: auth.publicSite,
              design: design,
            );
            for (
              var pass = 0;
              pass < 30 && _row(1).evaluate().isEmpty;
              pass++
            ) {
              await tester.pump(const Duration(milliseconds: 20));
            }
            await _settle(tester);
            final city = tester.element(_row(1)).read<CityCubit>();
            expect(city.feedCache('msk'), hasLength(count));
            final scroll = Scrollable.of(tester.element(_row(1))).position;
            var tracked = _cards.evaluate().toSet();
            final mounted = tracked.length;
            expect(mounted, inInclusiveRange(1, 8));
            int photos() => requests
                .where((r) => r.url.path.startsWith('/v1/photo/'))
                .length;
            expect(photos(), mounted);
            var rebuilt = 0;
            final previous = debugOnRebuildDirtyWidget;
            debugOnRebuildDirtyWidget = (element, _) {
              if (tracked.contains(element)) rebuilt++;
            };
            addTearDown(() => debugOnRebuildDirtyWidget = previous);
            final repeats = <String, int>{};
            void sample(String phase) {
              repeats[phase] = rebuilt;
              tracked = _cards.evaluate().toSet();
              rebuilt = 0;
            }

            await tester.timedDragFrom(
              const Offset(150, 550),
              const Offset(0, -280),
              const Duration(milliseconds: 450),
            );
            await _settle(tester);
            expect(scroll.pixels, greaterThan(0));
            sample('drag');
            final before = tester.getRect(_row(1));
            await tester.tap(_row(1).hitTestable());
            await tester.pumpAndSettle();
            final detail = find.byType(BuildingCardLoader);
            expect(
              tester.widget<BuildingCardLoader>(detail).house.featureId,
              feed.id('msk', 1),
            );
            Navigator.of(tester.element(detail)).pop();
            await tester.pumpAndSettle();
            expect(tester.getRect(_row(1)), before);
            sample('return');
            scroll.jumpTo(0);
            await tester.pumpAndSettle();
            sample('top');
            final filter = find.byKey(const ValueKey('feed-filter-photo'));
            await tester.ensureVisible(filter);
            await tester.pumpAndSettle();
            await tester.tap(filter);
            await tester.pumpAndSettle();
            expect(
              find.text('Показано 4 из $count загруженных'),
              findsOneWidget,
            );

            final more = find.byKey(const ValueKey('msk-more'));
            scroll.jumpTo(scroll.maxScrollExtent);
            await _settle(tester);
            expect(offsets, ['0']);
            // The filter fade may remount content. Measure only the cards
            // already present when the user requests the second page.
            tracked = _cards.evaluate().toSet();
            expect(tracked, isNotEmpty);
            final retained = tracked;
            rebuilt = 0;
            expect(photos(), 4);
            final rect = tester.getRect(_row(4));
            await tester.tap(more);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 250));
            expect(offsets, ['0', '$count']);
            expect(tester.widget<TextButton>(more).onPressed, isNull);
            expect(tester.getRect(_row(4)), rect);
            sample('loading');
            expect(tracked, containsAll(retained));
            expect(photos(), 4);
            page.complete(
              metro.jsonResponse({
                'houses': [
                  feed.row('msk', 4, hasPhoto: false),
                  feed.row('msk', count + 1),
                ],
                'total': count + 1,
              }),
            );
            await _settle(tester);
            expect(city.feedCache('msk'), hasLength(count + 1));
            expect(
              find.text(
                'Показано 5 из ${count + 1} загруженных',
                skipOffstage: false,
              ),
              findsOneWidget,
            );
            expect(tester.getRect(_row(4)), rect);
            sample('append');
            expect(tracked, containsAll(retained));
            expect(photos(), 5);
            expect(find.text('Фото не загрузилось'), findsNothing);
            expect(_row(count + 1), findsOneWidget);
            expect(offsets, ['0', '$count']);
            expect(
              requests.every(
                (r) =>
                    r.method == 'GET' &&
                    !r.url.path.contains('/building-research'),
              ),
              isTrue,
            );
            debugPrint(
              'FEED_SCROLL $design loaded=$count initial=$mounted '
              'retained=${retained.length} repeats=$repeats photo_GET=${photos()} feed_offsets=$offsets',
            );
            expect(repeats.values, everyElement(0), reason: repeats.toString());
            debugOnRebuildDirtyWidget = previous;
            await account.signOut();
            await tester.pumpAndSettle();
            await tester.pumpWidget(const SizedBox.shrink());
            await account.close();
          },
          () => MockClient((r) async {
            requests.add(r);
            final path = r.url.path;
            if (path == '/v1/auth')
              return metro.jsonResponse({
                'providers': ['yandex'],
              });
            if (path == '/v1/auth/owner')
              return metro.jsonResponse({'owner': true});
            if (path == '/v1/cities') return metro.jsonResponse(nyc.catalog());
            if (path == '/v1/city/houses') {
              expect(r.url.queryParameters['limit'], '20');
              offsets.add(r.url.queryParameters['offset']);
              if (offsets.length > 1) return page.future;
              return metro.jsonResponse({
                'houses': [
                  for (var i = 1; i <= count; i++)
                    feed.row('msk', i, hasPhoto: i <= 4),
                ],
                'total': count + 1,
                'next_offset': count,
              });
            }
            if (path.startsWith('/v1/photo/'))
              return http.Response.bytes(png, 200);
            if (path == '/v1/feature/${feed.id('msk', 1)}') {
              final house = feed.row('msk', 1);
              return metro.jsonResponse({
                'city': 'msk',
                'id': feed.id('msk', 1),
                'status': 'partial',
                'house': house,
                'name': house['r_name'],
                'address': house['r_adress'],
                'lat': house['lat'],
                'lon': house['lon'],
                'building_facts': house['building_facts'],
                'photo_status': 'ready',
              });
            }
            return http.Response('', 404);
          }),
        );
      });
    }
  }
  testWidgets(
    'curated reveal, parent and dependency updates, same-size refresh and retry',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'location.city': 'msk',
        'location.cities': json.encode(nyc.catalog()),
      });
      final city = await CityCubit.load();
      addTearDown(city.close);
      var requests = 0;
      final refresh = Completer<http.Response>();
      final first = feed.row('msk', 1);
      final second = feed.row('msk', 2, hasPhoto: false);
      final third = feed.row('msk', 3)
        ..['building_facts'] = {'name': metro.fact('No years')};
      final updated = feed.row('msk', 1)
        ..['building_facts'] = {
          'name': metro.fact('Updated'),
          'years': metro.fact('1901'),
        };
      final built = <String>[];
      SamuiFeed list(String label, double width) => SamuiFeed(
        cityId: 'msk',
        maxWidth: width,
        card: (context, house) {
          built.add(house.name);
          final size = MediaQuery.textScalerOf(context).scale(10);
          return Text('$label ${house.name} $size');
        },
      );
      Widget app(SamuiFeed child, {double scale = 1}) => MaterialApp(
        home: BlocProvider.value(
          value: city,
          child: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                disableAnimations: true,
                textScaler: TextScaler.linear(scale),
              ),
              child: CustomScrollView(slivers: [child]),
            ),
          ),
        ),
      );
      await http.runWithClient(
        () async {
          await tester.pumpWidget(app(list('A', 400)));
          await tester.pumpAndSettle();
          expect(_row(2), findsNothing);
          expect(city.feedCache('msk')!.first.photo, isNotNull);
          await tester.tap(find.byKey(const ValueKey('msk-more')));
          await tester.pumpAndSettle();
          expect(_row(2), findsOneWidget);
          expect(_row(3), findsOneWidget);
          expect(find.text('Показано 3 из 3 загруженных'), findsOneWidget);

          final next = list('B', 360);
          await tester.pumpWidget(app(next));
          expect(tester.getSize(find.text('B Landmark msk 1 10.0')).width, 360);
          await tester.pumpWidget(app(next, scale: 1.2));
          expect(find.text('B Landmark msk 1 12.0'), findsOneWidget);

          for (final key in ['photo', 'facts']) {
            final chip = find.byKey(ValueKey('feed-filter-$key'));
            await tester.ensureVisible(chip);
            await tester.pumpAndSettle();
            await tester.tap(chip);
            await tester.pumpAndSettle();
            expect(find.text('Показано 2 из 3 загруженных'), findsOneWidget);
            expect(_row(2), key == 'facts' ? findsOneWidget : findsNothing);
            expect(_row(3), key == 'photo' ? findsOneWidget : findsNothing);
          }
          expect(requests, 1);
          final old = tester.element(_row(1));
          built.clear();
          city.notifyCommittedBuildingFacts(
            'msk',
            feed.id('msk', 1),
            'revision',
          );
          city.notifyFeedChanged();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));
          expect(requests, 2);
          expect(built, isEmpty);
          refresh.complete(http.Response('', 503));
          await tester.pumpAndSettle();
          expect(built, isEmpty);
          expect(find.text('B Landmark msk 1 12.0'), findsOneWidget);
          await tester.tap(find.text('Повторить'));
          await tester.pumpAndSettle();
          expect(requests, 3);
          expect(tester.element(_row(1)), same(old));
          expect(find.text('B Updated 12.0'), findsOneWidget);
          expect(
            tester.getTopLeft(_row(2)).dy,
            lessThan(tester.getTopLeft(_row(1)).dy),
          );
          expect(_row(3), findsNothing);

          // A remount restores the saved filter and the owner-scoped window.
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpWidget(app(list('C', 400)));
          expect(find.text('C Updated 10.0'), findsOneWidget);
          await tester.pumpAndSettle();
          expect(find.text('Показано 2 из 3 загруженных'), findsOneWidget);
          expect(requests, 4);
        },
        () => MockClient((r) async {
          expect(r.method, 'GET');
          expect(r.url.path, '/v1/city/houses');
          requests++;
          if (requests == 2) return refresh.future;
          if (requests == 1) {
            return metro.jsonResponse({
              'featured_houses': [first],
              'houses': [feed.row('msk', 1, hasPhoto: false), second, third],
            });
          }
          return metro.jsonResponse({
            'houses': [second, updated, third],
          });
        }),
      );
    },
  );
}
