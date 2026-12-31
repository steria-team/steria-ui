import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;

import 'house_repository.dart';

class ServerVersion {
  const ServerVersion({required this.version, this.updatedAt});

  final String version;

  /// Missing when the server does not run from its Docker image.
  final DateTime? updatedAt;

  static Future<ServerVersion> fetch() async {
    final res = await http
        .get(Uri.parse('${HouseRepository.baseUrl}/v1/version'))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('no server version: ${res.statusCode}');
    }
    final body = json.decode(res.body) as Map<String, dynamic>;
    return ServerVersion(
      version: body['version'] as String,
      updatedAt: DateTime.tryParse(body['updated_at'] as String? ?? ''),
    );
  }
}
