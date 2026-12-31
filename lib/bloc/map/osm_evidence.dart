import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;
import 'package:steriaf/bloc/house/house_repository.dart';

/// Additional public map evidence, never merged into architectural HouseData.
class OsmEvidence {
  const OsmEvidence._({
    required this.accepted,
    required this.scope,
    required this.name,
    required this.aliases,
    required this.address,
    required this.locality,
    required this.purpose,
    required this.buildingType,
    required this.source,
    required this.sourceId,
    required this.snapshot,
    required this.reason,
    this.siteEvidence,
  });

  final bool accepted;
  final String scope, name, address, locality, purpose, buildingType, reason;
  final List<String> aliases;
  final Uri? source;
  final String sourceId;
  final DateTime? snapshot;
  final ReviewedSiteEvidence? siteEvidence;

  factory OsmEvidence.fromJson(Map<String, dynamic> json) {
    String text(String key) =>
        json[key] is String ? (json[key] as String).trim() : '';
    final accepted = json['decision'] == 'accepted';
    final scope = text('scope');
    if (!['accepted', 'rejected'].contains(json['decision']) ||
        json['provenance'] != 'osm' ||
        !['site', 'building'].contains(scope)) {
      throw const FormatException('Invalid OSM evidence');
    }
    final raw = Uri.tryParse(text('source_url'));
    final id = text('source_id');
    final source =
        raw != null &&
            raw.scheme == 'https' &&
            raw.host == 'www.openstreetmap.org' &&
            raw.userInfo.isEmpty &&
            !raw.hasQuery &&
            !raw.hasFragment &&
            RegExp(r'^(node|way|relation)/[0-9]+$').hasMatch(id) &&
            raw.path == '/$id'
        ? raw
        : null;
    if (accepted && (text('name').isEmpty || source == null)) {
      throw const FormatException('Invalid accepted OSM evidence');
    }
    return OsmEvidence._(
      accepted: accepted,
      scope: scope,
      // Explicitly discard all identity data in rejected results.
      name: accepted ? text('name') : '',
      aliases: accepted && json['aliases'] is List
          ? (json['aliases'] as List)
                .whereType<String>()
                .where((v) => v.trim().isNotEmpty)
                .take(6)
                .toList()
          : const [],
      address: accepted ? text('address') : '',
      locality: accepted ? text('locality') : '',
      purpose: accepted ? text('purpose') : '',
      buildingType: accepted ? text('building_type') : '',
      source: accepted ? source : null,
      sourceId: accepted ? id : '',
      snapshot: DateTime.tryParse(text('snapshot')),
      reason: text('reason'),
      siteEvidence: accepted && scope == 'site'
          ? ReviewedSiteEvidence.tryParse(json['site_evidence'])
          : null,
    );
  }

  String? get category => const {
    'amenity:cafe': 'Кафе',
    'amenity:restaurant': 'Ресторан',
    'amenity:bar': 'Бар',
    'amenity:fast_food': 'Быстрое питание',
    'amenity:pub': 'Паб',
    'amenity:bank': 'Банк',
    'amenity:pharmacy': 'Аптека',
    'amenity:hospital': 'Больница',
    'amenity:clinic': 'Клиника',
    'amenity:school': 'Школа',
    'amenity:place_of_worship': 'Место богослужения',
    'amenity:library': 'Библиотека',
    'amenity:police': 'Полицейский участок',
    'amenity:post_office': 'Почта',
    'amenity:townhall': 'Администрация',
    'amenity:marketplace': 'Рынок',
    'amenity:community_centre': 'Общественный центр',
    'amenity:fuel': 'Заправка',
    'tourism:hotel': 'Гостиница',
    'tourism:guest_house': 'Гостевой дом',
    'tourism:hostel': 'Хостел',
    'tourism:resort': 'Курорт',
    'tourism:museum': 'Музей',
    'tourism:gallery': 'Галерея',
    'tourism:attraction': 'Достопримечательность',
    'tourism:information': 'Туристическая информация',
    'shop:supermarket': 'Супермаркет',
    'shop:convenience': 'Магазин',
    'shop:mall': 'Торговый центр',
    'shop:bakery': 'Пекарня',
    'shop:clothes': 'Магазин одежды',
    'shop:department_store': 'Универмаг',
    'shop:books': 'Книжный магазин',
    'shop:gift': 'Магазин подарков',
    'shop:coffee': 'Магазин кофе',
    'shop:florist': 'Цветочный магазин',
    'shop:chemist': 'Магазин косметики и гигиены',
    'shop:beauty': 'Салон красоты',
    'shop:hairdresser': 'Парикмахерская',
    'shop:sports': 'Спортивный магазин',
    'shop:bicycle': 'Веломагазин',
    'historic:monument': 'Памятник',
    'historic:memorial': 'Мемориал',
    'historic:castle': 'Замок',
    'historic:ruins': 'Руины',
    'leisure:fitness_centre': 'Фитнес-центр',
    'leisure:sports_centre': 'Спортивный центр',
    'building:hotel': 'Гостиница',
    'building:commercial': 'Коммерческое здание',
    'building:retail': 'Торговое здание',
    'building:school': 'Школьное здание',
    'building:hospital': 'Больничное здание',
    'building:supermarket': 'Супермаркет',
    'building:temple': 'Храм',
    'building:shrine': 'Святилище',
    'building:public': 'Общественное здание',
    'building:civic': 'Общественное здание',
    'building:sports_centre': 'Спортивный центр',
  }[purpose];
}

/// Read-only, independently reviewed source facts about a public place.
/// Never used for a building name, map position, search alias or AI input.
class ReviewedSiteEvidence {
  const ReviewedSiteEvidence._({
    required this.relationship,
    required this.name,
    required this.address,
    required this.category,
    required this.source,
    required this.publisher,
    required this.license,
    required this.checkedAt,
    this.catalog,
    required this.mappedNameStatus,
    required this.historicalName,
    this.historicalNameSource,
    this.addressSource,
    this.locationEvidence,
    this.corroboratingSource,
    this.corroboratingPublisher = '',
  });

  final String relationship, name, address, category, publisher, license;
  final Uri source;
  final Uri? catalog;
  final String mappedNameStatus, historicalName;
  final Uri? historicalNameSource, addressSource, locationEvidence;
  final Uri? corroboratingSource;
  final String corroboratingPublisher;
  bool get unresolvedLabel => mappedNameStatus.isNotEmpty;
  String? get mapLabelNotice => switch (mappedNameStatus) {
    'former_site_name' => 'Прежнее название места',
    'historical_site_label' => 'Историческая подпись на карте',
    'generic_site_descriptor' => 'Общее обозначение места',
    _ => null,
  };
  final DateTime checkedAt;

  static ReviewedSiteEvidence? tryParse(Object? raw) {
    if (raw is! Map || raw['scope'] != 'site') return null;
    String text(String key) =>
        raw[key] is String ? (raw[key] as String).trim() : '';
    Uri? publicLink(String value) {
      final uri = Uri.tryParse(value);
      return uri != null &&
              uri.scheme == 'https' &&
              uri.host.contains('.') &&
              uri.userInfo.isEmpty &&
              !uri.hasPort
          ? uri
          : null;
    }

    final relationship = text('relationship');
    final source = publicLink(text('source_url'));
    final checkedAt = DateTime.tryParse(text('checked_at'));
    if (!const [
          'reviewed_site_match',
          'official_name_at_same_address',
          'operator_confirmed_former_site_name',
          'reviewed_public_shrine_site',
          'reviewed_operator_site',
        ].contains(relationship) ||
        text('name').isEmpty ||
        text('publisher').isEmpty ||
        text('license').isEmpty ||
        source == null ||
        checkedAt == null)
      return null;
    final operatorSite = relationship == 'reviewed_operator_site';
    final corroborating = operatorSite
        ? publicLink(text('corroborating_source_url'))
        : null;
    final corroboratingPublisher = operatorSite
        ? text('corroborating_publisher')
        : '';
    if (operatorSite &&
        (corroborating == null ||
            corroboratingPublisher.isEmpty ||
            corroborating.host.toLowerCase() == source.host.toLowerCase() ||
            !const ['hotel', 'restaurant'].contains(text('category'))))
      return null;
    final mappedStatus = text('mapped_name_status');
    if (mappedStatus.isNotEmpty &&
        !(relationship == 'operator_confirmed_former_site_name' &&
                mappedStatus == 'former_site_name' ||
            relationship == 'official_name_at_same_address' &&
                mappedStatus == 'historical_site_label' ||
            relationship == 'reviewed_public_shrine_site' &&
                mappedStatus == 'generic_site_descriptor'))
      return null;
    if ((relationship == 'operator_confirmed_former_site_name' ||
            relationship == 'reviewed_public_shrine_site') &&
        mappedStatus.isEmpty)
      return null;
    return ReviewedSiteEvidence._(
      relationship: relationship,
      name: text('name'),
      address: text('address'),
      category: text('category'),
      source: source,
      publisher: text('publisher'),
      license: text('license'),
      checkedAt: checkedAt,
      catalog: publicLink(text('catalog_url')),
      mappedNameStatus: mappedStatus,
      historicalName: text('historical_name'),
      corroboratingSource: corroborating,
      corroboratingPublisher: corroboratingPublisher,
      historicalNameSource: publicLink(text('historical_name_source_url')),
      addressSource: publicLink(text('address_source_url')),
      locationEvidence:
          text('location_evidence_kind') == 'published_plus_code_pointer'
          ? publicLink(text('location_evidence_url'))
          : null,
    );
  }
}

/// Returns null for disabled backend, older server, or unknown feature.
/// No authentication, provider calls or state mutation.
Future<OsmEvidence?> readOsmEvidence(String feature) async {
  final url = Uri.parse(HouseRepository.baseUrl)
      .resolve('/v1/feature/${Uri.encodeComponent(feature)}/osm')
      .replace(queryParameters: {'city': 'samui'});
  final response = await http.get(url).timeout(const Duration(seconds: 10));
  if (response.statusCode == 404) return null;
  if (response.statusCode != 200) throw StateError('OSM evidence unavailable');
  return OsmEvidence.fromJson(
    json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
  );
}

class OsmSearchMatch {
  const OsmSearchMatch(this.featureId, this.identity);
  final String featureId;
  final OsmEvidence identity;
}

Future<List<OsmSearchMatch>> readOsmSearch(
  String query, {
  String city = 'samui',
}) async {
  if (!const ['samui', 'bangkok'].contains(city)) return const [];
  final url = Uri.parse(HouseRepository.baseUrl)
      .resolve('/v1/osm/search')
      .replace(queryParameters: {'city': city, 'q': query, 'limit': '6'});
  final response = await http.get(url).timeout(const Duration(seconds: 4));
  if (response.statusCode != 200)
    throw StateError('OSM suggestions unavailable');
  final body = json.decode(utf8.decode(response.bodyBytes));
  if (body is! Map || body['enabled'] != true || body['results'] is! List)
    throw StateError('OSM suggestions unavailable');
  final results = <OsmSearchMatch>[];
  for (final raw in (body['results'] as List).take(6)) {
    if (raw is! Map ||
        raw['feature_id'] is! String ||
        raw['identity'] is! Map<String, dynamic>)
      continue;
    final id = raw['feature_id'] as String;
    if (!RegExp('^$city-osm-(way|relation)-[0-9]+\$').hasMatch(id)) continue;
    try {
      final evidence = OsmEvidence.fromJson(
        raw['identity'] as Map<String, dynamic>,
      );
      if (evidence.accepted) results.add(OsmSearchMatch(id, evidence));
    } catch (_) {}
  }
  return results;
}
