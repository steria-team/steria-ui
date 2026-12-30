import 'dart:convert';

import 'package:http/http.dart' as http;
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
  });

  final bool accepted;
  final String scope, name, address, locality, purpose, buildingType, reason;
  final List<String> aliases;
  final Uri? source;
  final String sourceId;
  final DateTime? snapshot;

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
  if (response.statusCode != 200) return const [];
  final body = json.decode(utf8.decode(response.bodyBytes));
  if (body is! Map || body['enabled'] != true || body['results'] is! List)
    return const [];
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
