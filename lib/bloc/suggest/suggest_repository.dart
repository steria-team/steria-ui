import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:steriaf/bloc/house/house_repository.dart';

import 'suggestion.dart';

class SuggestRepository {
  Future<List<Suggestion>> suggest(String text, {String city = 'spb'}) async {
    final uri = Uri.parse(
        '${HouseRepository.baseUrl}/v1/suggest?q=${Uri.encodeQueryComponent(text)}${city == 'spb' ? '' : '&city=${Uri.encodeQueryComponent(city)}'}');
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('no suggestions');
    }
    final body = json.decode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return [
      for (final item in body['suggestions'] as List)
        Suggestion.fromJson(item as Map<String, dynamic>),
    ];
  }
}
