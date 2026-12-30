import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'house_data.dart';

class HouseRepository {
  /// For a local backend, run with
  /// `--dart-define=STERIA_API_URL=http://127.0.0.1:5000`.
  static const String baseUrl = String.fromEnvironment(
    'STERIA_API_URL',
    defaultValue: 'https://steria-production.up.railway.app',
  );

  Future<HouseData> search(String address) async {
    // Backend route: GET /v1/house?address=<address> (query param, not path).
    final uri = Uri.parse('$baseUrl/v1/house?address=${Uri.encodeQueryComponent(address.trim())}');
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('house not found');
    }
    // 200 response is a flat JSON object of columns (not wrapped in "message").
    final msg = json.decode(res.body) as Map<String, dynamic>;
    String s(dynamic v) => (v == null) ? '' : v.toString();
    final name = s(msg['r_name']);
    final fullAddress = s(msg['r_adress']);
    return HouseData(
      name: name.isEmpty ? fullAddress : name,
      assetPath: '',
      distance: '',
      address: fullAddress,
      architect: s(msg['r_architect']),
      style: s(msg['r_style']),
      year: s(msg['r_years_string']),
    );
  }
}
