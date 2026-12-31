import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/ui/glass/glass_house_detail_row.dart';
import 'package:steriaf/ui/widgets/classic_house_detail_row.dart';

import 'building_share_test.dart' as fixture;
import 'launch.dart';

void main() {
  // Same exact mocked, text-only shared card on all four narrow layouts.
  // The baseline and changed UI run this measurement with the same fixture.
  for (final design in ['glass', 'classic']) {
    for (final width in [320.0, 390.0]) {
      testWidgets('card hierarchy measurement $design ${width.toInt()}', (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'appearance.themeMode': width == 320 ? 'dark' : 'light',
        });
        final calls = <http.Request>[];
        await http.runWithClient(() async {
          await launch(tester, width: width, address:
              BuildingShareTarget.exact('spb', fixture.exactLegacy)!.link(fixture.base));
          final year = find.byWidgetPredicate((w) =>
              w is GlassHouseDetailRow && w.title == 'Год постройки' ||
              w is ClassicHouseDetailRow && w.title == 'Год постройки:');
          expect(year, findsOneWidget);
          final rect = tester.getRect(year);
          final valueCopies = tester.widgetList<Text>(find.byType(Text))
              .where((w) => w.data?.contains('1900–1910') == true).length;
          final scroll = (rect.bottom - 844).clamp(0, double.infinity);
          debugPrintSynchronously('HIERARCHY $design ${width.toInt()} yearTop=${rect.top.toStringAsFixed(1)} yearBottom=${rect.bottom.toStringAsFixed(1)} scroll=${scroll.toStringAsFixed(1)} copies=$valueCopies');
          expect(valueCopies, greaterThanOrEqualTo(1));
          expect(calls.where((r) => r.method != 'GET'), isEmpty);
          expect(tester.takeException(), isNull);
        }, () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/house/id/${fixture.exactLegacy}') {
            return fixture.jsonResult({...fixture.legacyRaw, 'legacy_id': fixture.exactLegacy});
          }
          return http.Response('',404);
        }));
      });
    }
  }
}
