import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;

import 'package:steriaf/bloc/house/house_repository.dart';

import 'account_state.dart';

/// A [guest] is signed in with Yandex, is not the owner and may only read.
enum OwnerVerification { owner, guest, expired, forbidden, unavailable }

class AccountRepository {
  static final _server = Uri.parse(HouseRepository.baseUrl);

  Future<List<SignInProvider>> providers() async => (await _offer()).providers;

  Future<({List<SignInProvider> providers, bool guests})> _offer() async {
    final res = await http
        .get(_server.resolve('/v1/auth'))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('no sign-in: ${res.statusCode}');
    }
    final body = json.decode(res.body) as Map<String, dynamic>;
    final names = body['providers'];
    final known = SignInProvider.values.asNameMap();
    return (providers: [for (final name in names as List) ?known[name]],
      guests: body['guest_read_only'] == true);
  }

  /// A local token or a successful OAuth exchange is not owner confirmation.
  Future<OwnerVerification> verifyOwner(String session) async {
    try {
      final res = await http.get(
        _server.resolve('/v1/auth/owner'),
        headers: {'Authorization': 'Bearer $session'},
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 401) return OwnerVerification.expired;
      if (res.statusCode == 403) {
        // A valid session of somebody else: a guest, if the server takes them.
        return (await _offer()).guests
            ? OwnerVerification.guest : OwnerVerification.forbidden;
      }
      if (res.statusCode != 200) return OwnerVerification.unavailable;
      final body = json.decode(utf8.decode(res.bodyBytes));
      return body is Map && body['owner'] == true
          ? OwnerVerification.owner
          : OwnerVerification.unavailable;
    } catch (_) {
      return OwnerVerification.unavailable;
    }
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
