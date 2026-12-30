import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:steriaf/bloc/house/house_repository.dart';
import 'package:steriaf/bloc/map/osm_evidence.dart';

import 'suggestion.dart';

class SuggestRepository {
  Future<List<Suggestion>> suggestWithOsm(
    String text, {
    String city = 'samui',
  }) async {
    final existing = suggest(
      text,
      city: city,
    ).catchError((_) => <Suggestion>[]);
    final additional = readOsmSearch(
      text,
      city: city,
    ).catchError((_) => <OsmSearchMatch>[]);
    final normal = await existing;
    final matches = await additional;
    // Bangkok site results are separate accepted aliases: if the same
    // building also matches by name, expose the site scope rather than a
    // misleading duplicate card. Preserve Samui's old ordering.
    final merged = city == 'bangkok'
        ? normal
              .where(
                (item) =>
                    !matches.any((match) => match.featureId == item.featureId),
              )
              .toList()
        : normal;
    final seen = {for (final item in merged) item.featureId};
    return [
      ...merged,
      for (final match in matches)
        if (seen.add(match.featureId))
          Suggestion(
            cityId: city,
            featureId: match.featureId,
            type: SuggestionType.house,
            title: match.identity.name,
            subtitle:
                match.identity.siteEvidence?.mapLabelNotice ??
                (match.identity.scope == 'site'
                    ? 'OpenStreetMap · объект в здании'
                    : 'OpenStreetMap · контур здания'),
            query: match.identity.name,
            osmScope: match.identity.scope,
          ),
    ].take(12).toList();
  }

  Future<List<Suggestion>> suggest(String text, {String city = 'spb'}) async {
    final uri = Uri.parse(
      '${HouseRepository.baseUrl}/v1/suggest?q=${Uri.encodeQueryComponent(text)}${city == 'spb' ? '' : '&city=${Uri.encodeQueryComponent(city)}'}',
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('no suggestions');
    }
    final body =
        json.decode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return [
      for (final item in body['suggestions'] as List)
        Suggestion.fromJson(item as Map<String, dynamic>),
    ];
  }
}
