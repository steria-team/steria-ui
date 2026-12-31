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
import 'featured_city_home_test.dart' as feed;
import 'metropolises_test.dart' as metro;
import 'nyc_manhattan_test.dart' as nyc;
import 'owner_access_gate_test.dart' as auth;

void main() {
  for (final design in ['glass', 'classic']) {
    for (final count in [20, 100, 500]) {
      testWidgets('$design $count mock photo rows mount a bounded viewport only', (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'location.city': 'msk',
          'account.session': 'fixture-owner',
        });
        final requests = <http.Request>[];
        final png = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        );
        try {
          await http.runWithClient(() async {
            final (account, policy) = await auth.mount(
              tester, address: auth.publicSite, design: design,
            );
            final first = find.byKey(ValueKey('feed-house-msk-${feed.id('msk', 1)}'));
            for (var i = 0; i < 30 && first.evaluate().isEmpty; i++) {
              await tester.pump(const Duration(milliseconds: 20));
            }
            expect(first, findsOneWidget);
            final cards = find.byWidgetPredicate((widget) =>
                widget.key is ValueKey<String> &&
                (widget.key! as ValueKey<String>).value.startsWith('feed-house-msk-'));
            final context = tester.element(first);
            // A lazy sliver can mount another cache-extent row after the
            // first frame. Use the same fixed pump/decode protocol on both
            // implementations instead of waiting on indefinite image spinners.
            final images = <OwnerBackendImage>{};
            for (var pass = 0; pass < 8; pass++) {
              await tester.pump(const Duration(milliseconds: 100));
              final pending = tester.widgetList<Image>(find.byType(Image))
                  .map((widget) => widget.image)
                  .whereType<OwnerBackendImage>()
                  .where((image) => !images.contains(image))
                  .toSet();
              if (pending.isNotEmpty) {
                await tester.runAsync(() async {
                  for (final image in pending) {
                    await precacheImage(image, context);
                  }
                });
                images.addAll(pending);
              }
            }
            await tester.pump(const Duration(milliseconds: 100));
            expect(find.text('Фото не загрузилось'), findsNothing);
            final mounted = cards.evaluate().length;
            final photoGets = requests.where((r) => r.url.path.startsWith('/v1/photo/')).length;
            final feeds = requests.where((r) => r.url.path == '/v1/city/houses').length;
            final decoded = images.where((image) {
              final status = PaintingBinding.instance.imageCache.statusForKey(image);
              return status.live || status.keepAlive;
            }).length;
            debugPrint('CATALOGUE_BENCH design=$design total=$count mounted=$mounted photo_GET=$photoGets unique_image_keys=${images.length} decoded=$decoded feed_GET=$feeds');
            expect(mounted, inInclusiveRange(1, 8));
            expect(photoGets, inInclusiveRange(1, 8));
            expect(images.length, inInclusiveRange(1, 8));
            expect(decoded, images.length);
            expect(feeds, 1);
            expect(tester.element(first).read<CityCubit>().feedCache('msk')!.length, count);
            expect(find.byKey(ValueKey('feed-house-msk-${feed.id('msk', count)}')), findsNothing);
            expect(requests.every((r) => r.method == 'GET' &&
                !r.url.path.contains('/entry') &&
                !r.url.path.contains('/building-research')), isTrue);
            await account.signOut();
            await tester.pumpAndSettle();
            expect(find.byType(SteriaApp), findsNothing);
            expect(policy.isOpen, isFalse);
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
            await account.close();
          }, () => MockClient((r) async {
            requests.add(r);
            final path = r.url.path;
            if (path == '/v1/auth') return metro.jsonResponse({'providers': ['yandex']});
            if (path == '/v1/auth/owner') return metro.jsonResponse({'owner': true});
            if (path == '/v1/cities') return metro.jsonResponse(nyc.catalog());
            if (path == '/v1/city/houses') return metro.jsonResponse({
              'houses': [for (var i = 1; i <= count; i++) feed.row('msk', i)],
              'total': count,
            });
            if (path.startsWith('/v1/photo/')) return http.Response.bytes(png, 200);
            return http.Response('', 404);
          }));
        } finally {
          OwnerAccessTransport.active?.revoke();
          OwnerAccessTransport.active = null;
        }
      });
    }
  }
}
