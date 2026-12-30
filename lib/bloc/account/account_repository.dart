import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:steriaf/bloc/house/house_repository.dart';

import 'account_state.dart';

class AccountRepository {
  static final _server = Uri.parse(HouseRepository.baseUrl);

  Future<List<SignInProvider>> providers() async {
    final res = await http
        .get(_server.resolve('/v1/auth'))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('no sign-in: ${res.statusCode}');
    }
    final names = (json.decode(res.body) as Map<String, dynamic>)['providers'];
    final known = SignInProvider.values.asNameMap();
    return [for (final name in names as List) ?known[name]];
  }

  /// The page that starts the sign-in.
  Uri page(SignInProvider provider, String challenge) =>
      _server.resolve('/v1/auth/start').replace(queryParameters: {
        'provider': provider.name,
        'challenge': challenge,
      });

  Future<String> session(String ticket, String verifier) async {
    final res = await http
        .post(
          _server.resolve('/v1/auth/session'),
          headers: {'Content-Type': 'application/json'},
          body: json.encode({'ticket': ticket, 'verifier': verifier}),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception('not signed in: ${res.statusCode}');
    }
    return (json.decode(res.body) as Map<String, dynamic>)['session']
        as String;
  }
}
