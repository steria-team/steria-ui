import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/bloc/house/building_fact.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';
import 'package:steriaf/ui/glass/glass_house_detail_row.dart';
import 'package:steriaf/ui/widgets/classic_house_detail_row.dart';

import 'building_share_test.dart' as fixture;
import 'launch.dart';

void main() {
  testWidgets('hidden year stays explicit and is never a duplicate or a leaked value', (tester) async {
    final house = HouseData(name: 'Дом', address: '', hasCanonicalFacts: true,
        buildingFacts: {'years': const BuildingFact()});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: BuildingCardFacts(
      house: house, facts: buildingCardFacts(house, null), filteredFields: const {'years'},
      row: (_, fact) => Text('${fact.title}: ${fact.value}'),
    ))));
    expect(find.text('Год постройки: скрыто настройкой точности'), findsOneWidget);
    expect(find.byKey(const ValueKey('building-reliability-summary')), findsOneWidget);
    expect(find.textContaining('Скрыто режимом: год'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('facts of the Moscow register are verified; the note stays only for other sources', (tester) async {
    BuildingFact fact(String value, {bool register = true}) => BuildingFact.fromJson({
      'value': value,
      'confidence': register ? 'verified' : 'source_reported',
      'sources': [{
        'value': value,
        'confidence': register ? 'verified' : 'source_reported',
        'evidence': register ? 'trusted_house_register' : 'open_dataset_exact_building',
        'source': {'url': 'https://www.reformagkh.ru/opendata', 'title': 'Источник', 'match': 'exact_address'},
      }],
    });
    Future<void> show(Map<String, BuildingFact> facts) async {
      final house = HouseData(name: '', address: 'Профсоюзная улица, 37', hasCanonicalFacts: true, buildingFacts: facts);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: BuildingCardFacts(
        house: house, facts: buildingCardFacts(house, null),
        row: (_, fact) => Row(children: [
          Expanded(child: Text('${fact.title}: ${fact.value}')),
          if (fact.accuracy case final accuracy?) FactAccuracyBadge(field: fact.title, fact: accuracy),
        ]),
      )))));
      await tester.pump();
    }
    final note = find.byKey(const ValueKey('unchecked-sources-note'));
    final register = {
      'address': fact('Профсоюзная улица, 37'), 'years': fact('1961'),
      'floors': fact('5'), 'series': fact('I-515'),
    };
    await show(register);
    expect(note, findsNothing);
    expect(find.textContaining('не проверено'), findsNothing);
    expect(find.text('Есть проверенные сведения'), findsOneWidget);
    await tester.tap(find.byType(FactAccuracyBadge).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('в реестре многоквартирных домов Москвы'), findsOneWidget);
    expect(find.text('Сопоставление: Полный адрес'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await show({...register, 'style': fact('Модерн', register: false)});
    expect(note, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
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
          expect(valueCopies, 1, reason: 'No duplicate year summary');
          expect(rect.bottom, lessThan(844), reason: 'Primary year visible in initial viewport');
          final baselineTop = switch ((design, width.toInt())) {
            ('glass', 320) => 581.0,
            ('glass', 390) => 501.0,
            ('classic', 320) => 583.0,
            _ => 563.0,
          };
          expect(rect.top, lessThan(baselineTop - 60),
              reason: 'At least 60px earlier than measured 6.2.0 baseline');
          expect(find.byKey(const ValueKey('building-primary-year')), findsOneWidget);
          expect(find.byKey(const ValueKey('building-primary-address')), findsOneWidget);
          expect(tester.getTopLeft(find.byKey(const ValueKey('building-primary-address'))).dy,
              greaterThanOrEqualTo(rect.bottom));
          expect(tester.getTopLeft(find.byKey(const ValueKey('building-reliability-summary'))).dy,
              greaterThan(rect.bottom));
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
