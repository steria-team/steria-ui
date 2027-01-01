import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'discovery_finish_test.dart' show mapPoint;
import 'launch.dart';
import 'map_tab_test.dart' as fixture;

void main() {
  for (final glass in [true, false]) {
    for (final count in [50, 1, 6]) {
      testWidgets('map list fits short content and isolates scrolling '
          '(glass=$glass, rows=$count)', (tester) async {
        BuiltInMapCachingProvider.getOrCreateInstance(
          cacheDirectory: '.dart_tool/map_scroll_tiles',
          readOnly: true,
        );
        SharedPreferences.setMockInitialValues({
          'appearance.design': glass ? 'glass' : 'classic',
          'appearance.themeMode': glass ? 'dark' : 'light',
          'location.cities': jsonEncode(fixture.catalog),
          'location.city': 'samui',
        });
        final calls = <String>[];
        final client = MockClient((request) async {
          calls.add('${request.method} ${request.url.path}');
          if (request.url.path == '/v1/city/houses') {
            return fixture.jsonResponse({'houses': [], 'total': 0});
          }
          if (request.url.path != '/v1/map/features') return http.Response('', 404);
          return fixture.jsonResponse({
            'features': [
              for (var i = 0; i < count; i++)
                mapPoint('samui-osm-way-${1000000000 + i}', 'House $i', 100.04539, 9.46582),
            ],
          });
        });
        final list = find.byKey(const ValueKey('map-loaded-objects-list'));
        Future<void> openList() async {
          await tester.tap(find.byKey(const ValueKey('map-information-filter')));
          await tester.pumpAndSettle();
          final open = find.byKey(const ValueKey('map-loaded-objects'));
          await tester.ensureVisible(open);
          await tester.pumpAndSettle();
          await tester.tap(open);
          await tester.pumpAndSettle();
        }

        await http.runWithClient(() async {
          final width = glass ? 320.0 : 390.0;
          await launch(tester, width: count == 6 ? 400 : width);
          await tester.tap(find.text('Карта').last);
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
          expect(calls, contains('GET /v1/map/features'));
          calls.clear();
          await openList();
          expect(calls, isEmpty);
          final scroll = tester.widget<ListView>(list).controller!;
          final rect = tester.getRect(list);
          final panel = tester.renderObject(
            find.ancestor(of: list, matching: find.byType(Column)).first,
          );
          if (count == 1) {
            final row = find.byKey(const ValueKey('map-list-samui-osm-way-1000000000'));
            expect(rect.height, tester.getSize(row).height + 12); // bottom padding
            expect(scroll.position.maxScrollExtent, 0);
          } else if (count == 6) {
            // Six 44pt targets exactly reach the 66% cap in landscape.
            final portrait = tester.view.physicalSize;
            scroll.jumpTo(20);
            await tester.pumpAndSettle();
            tester.view.physicalSize = portrait.flipped;
            await tester.pumpAndSettle();
            expect(tester.getSize(list).height, lessThan(rect.height));
            expect(scroll.offset, 20);
            scroll.jumpTo(30);
            expect(panel.debugNeedsLayout, isFalse);
            await tester.pumpAndSettle();
            tester.view.physicalSize = portrait;
            await tester.pumpAndSettle();
            expect(tester.getRect(list), rect);
            expect(scroll.offset, 30);
          } else {
            final drag = await tester.startGesture(rect.bottomCenter - const Offset(0, 30));
            await drag.moveBy(const Offset(0, -25));
            const frame = Duration(milliseconds: 16);
            await tester.pump(frame);
            var layoutRequests = 0;
            for (var i = 0; i < 20; i++) {
              await drag.moveBy(const Offset(0, -15));
              // Check before pump clears the pending layout flags.
              if (panel.debugNeedsLayout) layoutRequests++;
              await tester.pump(frame);
            }
            await drag.up();
            await tester.pumpAndSettle();
            expect(scroll.offset, greaterThan(250));
            expect(tester.getRect(list), rect);
            final offset = scroll.offset;
            Navigator.of(tester.element(list)).pop();
            await tester.pumpAndSettle();
            await openList();
            expect(tester.widget<ListView>(list).controller!.offset, closeTo(offset, 1));
            expect(calls, isEmpty);
            expect(layoutRequests, 0, reason: 'Scrolling should only lay out the list');
          }
          await tester.pumpWidget(const SizedBox());
        }, () => client);
      });
    }
  }
}
