import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/research_trace.dart';
import 'package:steriaf/ui/glass/glass_architect_page.dart';
import 'package:steriaf/ui/pages/architect_page.dart';
import 'package:steriaf/ui/widgets/feature_house_loader.dart';
import 'package:steriaf/ui/widgets/metropolis_house_loader.dart';
import 'package:steriaf/ui/widgets/research_desk.dart';

import 'launch.dart';
import 'building_detail_navigation.dart';
import 'metropolises_test.dart' as fixture;
import 'city_photo_parity_test.dart' as photo;

const credit = 'Осип Бове, Августин Бетанкур';
const current = 'Музей по источнику';
const original = 'Манеж';
Map<String, dynamic> _fact(String value) => {
  'value': value,
  'confidence': 'verified',
  'verified': true,
  'evidence': 'exact_excerpt',
  'source': {
    'url': 'https://ru.wikipedia.org/wiki/Fixture',
    'title': 'Проверенный источник назначения',
    'license': 'CC BY-SA 4.0',
  },
};
Map<String, dynamic> _catalog() => {
  'cities': [
    for (final city in photo.catalog()['cities'])
      {...city as Map, if (city['id'] != 'spb') 'purpose_search_enabled': true},
  ],
};
Map<String, dynamic> _house(String city, {bool ready = false, String? id}) => {
  ...photo.house(city, id: id),
  'r_name': id == null ? 'Parity $city' : 'Работа $city',
  'r_architect': credit,
  'purpose': {'now': current, 'was': ready ? original : '', 'ai': ready},
  'research_info': {
    for (final entry in (fixture.house(city)['research_info'] as Map).entries)
      if (entry.key != 'original_purpose') entry.key: entry.value,
    'architect': fixture.fact(credit),
    'purpose': fixture.fact(current),
    if (ready) 'original_purpose': _fact(original),
  },
};
Map<String, dynamic> _detail(String city, String status) => {
  ...fixture.detail(city),
  'house': _house(city, ready: status == 'ready'),
  'info': _house(city, ready: status == 'ready')['research_info'],
  'purpose_status': status,
  'purpose_search_available': status == 'not_tried',
  if (status == 'searching') 'purpose_stage': 'checking_sources',
};

void main() {
  test('Metro purpose verified evidence is allowed only for the two purpose fields', () {
    final raw = _house('msk', ready: true);
    final data = HouseData.fromJson({
      ...raw,
      'research_info': {
        ...raw['research_info'] as Map,
        'style': _fact('Untrusted style'),
      },
    }, cityId: 'msk');
    expect(data.fact('purpose')?.sourceReported, isTrue);
    expect(data.fact('original_purpose')?.verifiedPurpose, isTrue);
    expect(data.fact('style'), isNull);
    expect(data.sourcedArchitectCredit, isTrue);
    expect(
      HouseData.fromJson({
        ...raw,
        'r_architect': 'Another credit',
      }, cityId: 'msk').sourcedArchitectCredit,
      isFalse,
    );
  });
  test('Managed retrieval exposes only bounded HTTP/XML and approved service codes', () {
    final safe = ResearchTraceRetrieval.fromJson({
      'http_status': 200,
      'search_xml_code': 42,
      'provider_code': 'permission_denied',
      'reason': 'provider_auth',
    });
    expect(safe.httpStatus, 200);
    expect(safe.searchXmlCode, 42);
    expect(safe.providerCode, 'permission_denied');
    final invalid = ResearchTraceRetrieval.fromJson({
      'http_status': 401,
      'search_xml_code': 42,
      'provider_code': 'secret=abc',
    });
    expect(invalid.searchXmlCode, isNull);
    expect(invalid.providerCode, isNull);
    expect(
      ResearchTraceRetrieval.fromJson({'http_status': 999999}).httpStatus,
      isNull,
    );
    expect(
      ResearchTraceRetrieval.fromJson({
        'http_status': 200,
        'search_xml_code': 100000,
      }).searchXmlCode,
      isNull,
    );
  });

  for (final city in ['msk', 'bangkok', 'samui']) {
    for (final design in ['glass', 'classic']) {
      testWidgets(
        '$city $design: exact credit one work and explicit purpose resume',
        (tester) async {
          SharedPreferences.setMockInitialValues({
            'appearance.design': design,
            'appearance.animations': false,
            'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
            'location.city': city,
            'location.cities': json.encode(_catalog()),
            'account.session': 'owner',
          });
          final calls = <http.Request>[];
          var status = 'not_tried', posts = 0;
          Future<void> reveal(Finder target) async {
            if (target.evaluate().isEmpty) {
              await tester.scrollUntilVisible(
                target,
                180,
                scrollable: find.byType(Scrollable).first,
                maxScrolls: 60,
              );
            }
            await Scrollable.ensureVisible(
              tester.element(target.first),
              alignment: .25,
            );
            await tester.pumpAndSettle();
          }

          await http.runWithClient(
            () async {
              await launch(
                tester,
                width: design == 'glass' ? 320 : 390,
                loadCities: true,
              );
              await tester.tap(find.text('Parity $city').first);
              await tester.pumpAndSettle();
              expect(posts, 0);
              final label = find.text(credit);
              await reveal(label);
              expect(label, findsOneWidget);
              await tester.tap(label);
              await tester.pumpAndSettle();
              final architect = find.byType(
                design == 'glass' ? GlassArchitectPage : ArchitectPage,
              );
              expect(architect, findsOneWidget);
              expect(
                find.textContaining('Личность и биография не подтверждены'),
                findsOneWidget,
              );
              expect(find.text('Зданий с таким указанием: 1'), findsOneWidget);
              expect(find.text('Wrong city'), findsNothing);
              expect(
                calls.where((r) => r.url.path.contains('biography')),
                isEmpty,
              );
              await tester.tap(find.text('Работа $city'));
              await tester.pumpAndSettle();
              final loader = find.byType(
                city == 'samui' ? FeatureHouseLoader : MetropolisHouseLoader,
              );
              expect(loader, findsOneWidget);
              expect(
                calls.where(
                  (r) =>
                      r.url.path == '/v1/feature/$city-osm-way-43' &&
                      r.url.queryParameters['city'] == city,
                ),
                isNotEmpty,
              );
              Navigator.of(tester.element(loader)).pop();
              await tester.pumpAndSettle();
              Navigator.of(tester.element(architect)).pop();
              await tester.pumpAndSettle();
              await openBuildingSupplement(tester);
              final button = find.text('Найти назначение');
              await reveal(button);
              expect(posts, 0);
              await tester.tap(button);
              await tester.pump(const Duration(milliseconds: 100));
              await tester.pumpAndSettle();
              expect(posts, 1);
              expect(find.byType(ResearchDesk), findsOneWidget);
              expect(find.text('Сверяю источники'), findsOneWidget);
              await closeBuildingSupplement(tester);
              Navigator.of(tester.element(loader)).pop();
              await tester.pumpAndSettle();
              await tester.tap(find.text('Parity $city').first);
              await tester.pumpAndSettle();
              expect(posts, 1);
              status = 'ready';
              await tester.pump(const Duration(seconds: 3));
              await tester.pumpAndSettle();
              final list = find
                  .descendant(of: loader, matching: find.byType(Scrollable))
                  .first;
              tester.state<ScrollableState>(list).position.jumpTo(0);
              await tester.pumpAndSettle();
              await reveal(find.text(current));
              expect(find.text(current), findsWidgets);
              await reveal(find.text(original));
              expect(find.text(original), findsOneWidget);
              expect(find.text('Подтверждено источником'), findsOneWidget);
              expect(
                find.text('Источник: Проверенный источник назначения'),
                findsOneWidget,
              );
              expect(posts, 1);
              expect(calls.where((r) => r.method == 'POST'), hasLength(1));
              expect(tester.takeException(), isNull);
            },
            () => MockClient((r) async {
              calls.add(r);
              final path = r.url.path;
              if (path == '/v1/cities') return fixture.jsonResponse(_catalog());
              if (path == '/v1/city/houses')
                return fixture.jsonResponse({
                  'houses': [_house(city)],
                  'total': 1,
                });
              if (path == '/v1/feature/${fixture.id(city)}')
                return fixture.jsonResponse(_detail(city, status));
              if (path == '/v1/feature/$city-osm-way-43')
                return fixture.jsonResponse({
                  ..._detail(city, status),
                  'id': '$city-osm-way-43',
                  'house': _house(city, id: '$city-osm-way-43'),
                });
              if (path == '/v1/architect') {
                expect(r.url.queryParameters['city'], city);
                expect(r.url.queryParameters['name'], credit);
                return fixture.jsonResponse({
                  'works': [
                    _house(city, id: '$city-osm-way-43'),
                    {
                      ..._house('msk', id: 'msk-osm-way-44'),
                      'city_id': 'spb',
                      'r_name': 'Wrong city',
                    },
                  ],
                  'identity_status': 'unresolved_source_label',
                  'biography_status': 'unavailable',
                  'attribution': 'source_reported_labels',
                });
              }
              if (path == '/v1/feature/${fixture.id(city)}/purpose') {
                expect(r.url.queryParameters['city'], city);
                expect(r.method, 'POST');
                expect(r.headers['authorization'], 'Bearer owner');
                posts++;
                status = 'searching';
                return fixture.jsonResponse(_detail(city, status), 202);
              }
              return http.Response('', 404);
            }),
          );
        },
      );
    }
  }
}
