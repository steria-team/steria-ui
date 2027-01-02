import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/external_sites.dart';

import 'building_facts_test.dart' as facts;
import 'building_detail_navigation.dart';
import 'city_photo_parity_test.dart' as pictures;
import 'launch.dart';
import 'metropolises_test.dart' as fixture;
import 'unified_building_research_test.dart' as unified;

const _city = 'msk';
const _id = 'msk-osm-way-42';
const _address = 'Мытищи, улица Борисовка, 28';
const _title = 'Тестовый жилой дом';
const _disabled = 'Рисунки по описанию пока недоступны.';
const _oldLocalityBlock = 'Рисунки для Мытищ пока недоступны.';
const _search = 'Поиск сведений для Мытищ пока недоступен. Сохранённые сведения видны.';
const _unknown = 'Для рисунка по описанию нужно однозначно определить здание.';

Map<String, dynamic> _raw({String address = _address, String? district = 'mytishchi',
    String name = _title, String city = _city, String id = _id,
    String reason = 'unidentified_building'}) => {
  'city_id': city,
  'feature_id': id,
  if (district != null) 'district_id': district,
  'r_name': name,
  'r_adress': address,
  'r_years_string': '2016',
  'lat': 55.91, 'lon': 37.72,
  'illustration_approximate_reason': reason,
  'building_facts': {
    'name': facts.fact(name, 'source_reported'),
    if (address.isNotEmpty) 'address': facts.fact(address, 'map_derived'),
    'years': facts.fact('2016', 'source_reported'),
    'floors': facts.fact('25', 'source_reported'),
  },
};

void main() {
  test('locality metadata is exact and independent of stored architectural facts', () {
    final house = HouseData.fromJson(_raw(), cityId: _city);
    expect(house.isMytishchi, isTrue);
    expect(house.approximateAvailabilityNotice, _unknown);
    expect(house.illustrationApproximateAvailable, isFalse);
    expect(house.featureId, _id);
    expect(house.name, _title);
    expect(house.year, '2016');
    final floor = buildingCardFacts(house, house.purpose).singleWhere((f) => f.field == 'floors');
    expect(floor.value, '25');
    expect(floor.accuracy?.confidence, BuildingFactConfidence.sourceReported);
    expect(house.accuracy('years')?.confidence, BuildingFactConfidence.sourceReported);
    expect(HouseData.fromJson(_raw(address: ''), cityId: _city).isMytishchi, isTrue);
    expect(HouseData.fromJson(_raw(district: null), cityId: _city).isMytishchi, isTrue);
    expect(HouseData.fromJson(_raw(reason: 'mode_disabled'), cityId: _city).approximateAvailabilityNotice, _disabled);
    expect(HouseData.fromJson(_raw(reason: 'ambiguous_building'), cityId: _city).approximateAvailabilityNotice, _unknown);
    for (final raw in [
      _raw(address: '', name: 'Мытищи ТЦ', district: null),
      _raw(address: 'Мытищинская улица, 1', district: null),
      _raw(address: 'Тверская улица, 1', name: 'Мытищи', district: null),
      _raw(district: 'other_district'),
      _raw(city: 'bangkok', id: 'bangkok-osm-way-42'),
      _raw(id: 'unknown'),
    ]) {
      final ordinary = HouseData.fromJson(raw, cityId: _city);
      expect(ordinary.isMytishchi, isFalse);
      expect(ordinary.approximateAvailabilityNotice, _unknown);
    }
    final seed = HouseData(name: 'Контур', address: '', cityId: _city, featureId: _id, districtId: 'mytishchi');
    final detail = FeatureDetail({'city': _city, 'id': _id, 'house': _raw(address: '')});
    expect(detail.displayHouse(seed).isMytishchi, isTrue);
    expect(FeatureDetail({'city': _city, 'id': 'msk-osm-way-2', 'house': _raw(address: '')}).displayHouse(seed), same(seed));
  });

  test('Mytishchi advertises the same exact drawing paths as Moscow', () {
    final image = pictures.imageId(_city, _id);
    const place = 'city=$_city&feature_id=$_id';
    final paths = {
      'illustration': '/v1/illustration/$image?$place&v=2',
      'illustration_beta': '/v1/illustration/$image/beta?$place&v=1',
      'illustration_approximate': '/v1/illustration/$image/approximate?$place&v=1',
    };
    for (final available in [true, false]) {
      final raw = {
        ..._raw(),
        ...paths,
        'illustration_approximate_available': available,
      };
      final local = HouseData.fromJson(raw, cityId: _city);
      final moscow = HouseData.fromJson({
        ...raw,
        'district_id': null,
        'r_adress': 'Тверская улица, 1',
        'building_facts': {
          ...raw['building_facts'] as Map,
          'address': facts.fact('Тверская улица, 1', 'map_derived'),
        },
      }, cityId: _city);
      expect(local.isMytishchi, isTrue);
      expect(moscow.isMytishchi, isFalse);
      expect(local.cityId, _city);
      expect(local.featureId, _id);
      expect(local.districtId, 'mytishchi');
      expect(local.address, _address);
      expect(local.illustration, paths['illustration']);
      expect(local.illustration, moscow.illustration);
      expect(local.illustrationBeta, paths['illustration_beta']);
      expect(local.illustrationBeta, moscow.illustrationBeta);
      expect(local.illustrationApproximate, paths['illustration_approximate']);
      expect(local.illustrationApproximate, moscow.illustrationApproximate);
      expect(local.illustrationApproximateAvailable, available);
      expect(local.illustrationApproximateAvailable, moscow.illustrationApproximateAvailable);
      expect(local.approximateAvailabilityNotice, isNull);
    }
    for (final mismatch in [
      {'city_id': 'samui'},
      {'feature_id': 'msk-osm-way-999'},
      {'feature_id': 'unknown'},
    ]) {
      final denied = HouseData.fromJson({
        ..._raw(),
        ...paths,
        'illustration_approximate_available': true,
        ...mismatch,
      }, cityId: _city);
      expect(denied.illustration, isNull);
      expect(denied.illustrationBeta, isNull);
      expect(denied.illustrationApproximate, isNull);
      expect(denied.illustrationApproximateAvailable, isFalse);
    }
  });

  test('Mytishchi drawing notices describe current server reasons like Moscow', () {
    for (final (reason, notice) in [
      ('unidentified_building', _unknown),
      ('ambiguous_building', _unknown),
      ('mode_disabled', _disabled),
      ('description_required', 'Для рисунка по описанию нужны сведения об архитектуре или назначении здания.'),
      ('', null),
    ]) {
      final local = HouseData.fromJson(_raw(reason: reason), cityId: _city);
      final moscow = HouseData.fromJson(_raw(
        address: 'Тверская улица, 1', district: null, reason: reason,
      ), cityId: _city);
      expect(local.approximateAvailabilityNotice, notice);
      expect(local.approximateAvailabilityNotice, moscow.approximateAvailabilityNotice);
      expect(local.illustrationApproximateAvailable, isFalse);
    }
  });

  test('external sites carry the actual Mytishchi address and no Moscow city prefix', () {
    for (final (address, district) in [
      (_address, 'mytishchi'),
      (_address, null),
      ('улица Борисовка, 28', 'mytishchi'),
    ]) {
      final sites = externalSites(HouseData.fromJson(_raw(address: address, district: district), cityId: _city));
      expect(sites.map((s) => s.title), ['MoscowMap', '2ГИС', 'Дзен']);
      expect(sites[0].url.queryParameters['text'], '$_address site:moscowmap.ru');
      expect(sites[1].url.pathSegments, ['moscow', 'search', _address]);
      expect(sites[2].url.queryParameters['text'], '$_address site:dzen.ru');
    }
    expect(externalSites(HouseData.fromJson(_raw(address: ''), cityId: _city)), isEmpty);
    final regular = externalSites(HouseData.fromJson(_raw(address: 'Мытищинская улица, 1', district: null), cityId: _city));
    expect(regular[0].url.queryParameters['text'], 'Москва, Мытищинская улица, 1 site:moscowmap.ru');
  });

  for (final (design, width) in [('glass', 320.0), ('classic', 390.0)]) {
    for (final (reason, entryReason, locality) in [
      ('', '', true), // since server 0.39.0: the same search as in Moscow
      ('unsupported_locality', 'unsupported_locality', true),
      ('unsupported_locality', 'storage_unavailable', true),
      ('disabled', 'storage_unavailable', true),
      ('unsupported_locality', 'unsupported_locality', false),
    ]) {
      testWidgets('$design $reason/$entryReason locality=$locality: exact card is GET only', (tester) async {
        SharedPreferences.setMockInitialValues({
          'appearance.design': design,
          'appearance.animations': false,
          'appearance.themeMode': design == 'glass' ? 'dark' : 'light',
          'location.city': _city,
          'location.cities': json.encode(unified.catalog()),
          'account.session': 'owner',
        });
        tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
        final calls = <http.Request>[];
        final raw = locality ? _raw() : _raw(address: 'Тверская улица, 1', district: null);
        final explicitlyBlocked = locality && reason == 'unsupported_locality' && entryReason == 'unsupported_locality';
        await http.runWithClient(() async {
          await launch(tester, width: width, loadCities: true);
          await tester.tap(find.text(_title).first);
          await tester.pumpAndSettle();
          expect(find.text(_unknown), findsOneWidget);
          expect(find.text(_oldLocalityBlock), findsNothing);
          expect(find.textContaining('2016'), findsWidgets);
          expect(find.byKey(const ValueKey('draw-building')), findsNothing);
          await openBuildingSupplement(tester);
          if (reason.isEmpty) {
            final start = find.byKey(const ValueKey('unified-research-start'));
            if (start.evaluate().isEmpty) {
              await tester.scrollUntilVisible(start, 120, scrollable: buildingDetailScrollable());
            }
            expect(start, findsOneWidget);
            expect(find.text(_search), findsNothing);
            expect(calls.where((r) => r.method != 'GET'), isEmpty);
            return;
          }
          final message = find.text(locality ? _search : 'Поиск сейчас недоступен');
          if (message.evaluate().isEmpty) {
            await tester.scrollUntilVisible(message, 120, scrollable: buildingDetailScrollable());
          }
          expect(message, findsOneWidget);
          if (!locality) expect(find.text(_search), findsNothing);
          expect(find.text('Бесплатная проверка сейчас недоступна.'), explicitlyBlocked ? findsNothing : findsOneWidget);
          expect(find.byKey(const ValueKey('unified-research-start')), findsNothing);
          final site = find.text('2ГИС');
          if (site.evaluate().isEmpty) {
            await tester.scrollUntilVisible(site, 120, scrollable: buildingDetailScrollable());
          }
          expect(site, findsOneWidget);
          expect(calls.where((r) => r.url.path == '/v1/building-research/$_id'), isNotEmpty);
          expect(calls.where((r) => r.method != 'GET'), isEmpty);
          expect(tester.takeException(), isNull);
        }, () => MockClient((r) async {
          calls.add(r);
          if (r.url.path == '/v1/cities') return fixture.jsonResponse(unified.catalog());
          if (r.url.path == '/v1/city/houses') return fixture.jsonResponse({'houses': [raw], 'total': 1});
          if (r.url.path == '/v1/feature/$_id') return fixture.jsonResponse({
            ...fixture.detail(_city),
            'house': raw, 'info': const <String, dynamic>{},
            'building_facts': raw['building_facts'],
          });
          if (r.url.path == '/v1/building-research/$_id') return fixture.jsonResponse({
            // Actual 0.36.0 GET contract: viewLocked returns target.reason;
            // decorateEntry sets free_status and entry_reason from that target.
            ...unified.answer(_city, _id, 'not_tried', available: reason.isEmpty, reason: reason.isEmpty ? null : reason),
            'building_facts': raw['building_facts'],
            'entry_available': false,
            'entry_reason': entryReason,
            'free_status': reason.isEmpty ? 'unsupported' : 'unavailable',
            'free_search_available': false,
            'auto_status': 'not_tried',
            'auto_image_status': 'ineligible',
            'accuracy': 'balanced',
            'found_fields': [],
            'missing_fields': ['architect', 'style', 'purpose', 'original_purpose'],
            'filtered_fields': [],
            'quota': {'owner': true, 'remaining': 3, 'global_remaining': 10},
          });
          return http.Response('', 404);
        }));
      });
    }
  }
}
