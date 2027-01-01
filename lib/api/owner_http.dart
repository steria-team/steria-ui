import 'dart:convert';

import 'package:http/http.dart' as raw;

export 'package:http/http.dart' show Request, Response;

/// One backend origin and one verified owner lifetime. The server remains the
/// authority; an arbitrary stored OAuth session does not open this transport.
/// Installed by the production bootstrap before any private view is created.
class OwnerAccessTransport {
  OwnerAccessTransport({
    required this.origin,
    required this.currentSession,
    required this.onDenied,
  });

  static OwnerAccessTransport? active;

  final Uri origin;
  final String? Function() currentSession;
  final void Function() onDenied;
  String? _ownerSession;
  bool _guest = false;
  int _generation = 0;
  final _privateClients = <Client>{};

  int get generation => _generation;
  bool get isOpen =>
      _ownerSession != null && _ownerSession == currentSession();
  bool get isGuest => _guest && currentSession() == null;
  bool get canRead => isOpen || isGuest;
  bool isCurrent(int epoch) => epoch == _generation && canRead;

  /// Only call after a fresh, exact auth capability says public_read_only:true.
  bool confirmPublicRead(bool advertised) {
    if (!advertised || currentSession() != null) return false;
    revoke();
    _guest = true;
    return true;
  }

  bool owns(Uri uri) =>
      uri.scheme == origin.scheme &&
      uri.host == origin.host &&
      uri.port == origin.port &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment;

  /// Only call after the new owner-status endpoint has returned owner:true
  /// for this exact still-current session, never after login merely exchanged
  /// a ticket or restored the local token.
  bool confirmVerifiedOwner(String session) {
    if (session.isEmpty || session != currentSession()) return false;
    revoke();
    _ownerSession = session;
    return true;
  }

  void revoke({bool denied = false}) {
    final hadAccess = _ownerSession != null || _guest;
    _ownerSession = null;
    _guest = false;
    _generation++;
    for (final client in List<Client>.of(_privateClients)) {
      client.close();
    }
    _privateClients.clear();
    if (denied && hadAccess) onDenied();
  }

  bool _public(raw.BaseRequest request) {
    final method = request.method;
    final path = request.url.path;
    return (method == 'GET' || method == 'HEAD') &&
            const {'/test', '/v1/version', '/v1/auth'}.contains(path) ||
        method == 'GET' &&
            const {
              '/v1/auth/owner',
              '/v1/auth/start',
              '/v1/auth/callback',
            }.contains(path) ||
        method == 'POST' && path == '/v1/auth/session';
  }

  // Mirror the server's deliberately narrow stored-data route whitelist.
  // Never accept slash, percent-encoded or path traversal ambiguities.
  bool _guestRead(raw.BaseRequest request) {
    if (request.method != 'GET' && request.method != 'HEAD') return false;
    final path = request.url.path;
    if (path.contains('%') || path.contains('\\') || path.contains('//') ||
        request.url.pathSegments.any((part) => part == '.' || part == '..')) return false;
    if (const {
      '/v1/cities', '/v1/city/houses', '/v1/map/features', '/v1/osm/search',
      '/v1/house', '/v1/house/nearby', '/v1/architect', '/v1/suggest',
      '/v1/architect/biography',
    }.contains(path)) return true;
    return RegExp(r'^/v1/(?:feature/[^/]+(?:/osm)?|house/id/[^/]+|building-research/[^/]+|purpose/[^/]+|photo/[^/]+|illustration/[^/]+(?:/beta|/approximate)?)$').hasMatch(path);
  }

  bool _hasQueryCredential(Uri uri) => uri.queryParametersAll.keys.any(
    (key) => const {
      'authorization',
      'session',
      'session_token',
      'token',
      'access_token',
    }.contains(key.toLowerCase()),
  );
}

/// All application backend repositories use this client. Public UI version
/// metadata and public basemap tiles use separate unauthenticated clients.
/// Legacy isolated repository/widget tests may omit the installed policy;
/// production installs it before any app HTTP calls.
class Client extends raw.BaseClient {
  Client() : _inner = raw.Client(), _policy = OwnerAccessTransport.active,
    _epoch = OwnerAccessTransport.active?.generation;
  final raw.Client _inner;
  final OwnerAccessTransport? _policy;
  final int? _epoch;
  bool _closed = false;

  Never _blocked() => throw raw.ClientException('Owner access is not available');

  @override
  Future<raw.StreamedResponse> send(raw.BaseRequest request) async {
    final policy = _policy;
    if (policy == null) return _inner.send(request);
    final uri = request.url;
    if (_closed || !policy.owns(uri) || policy._hasQueryCredential(uri)) {
      _blocked();
    }
    // Never forward an authenticated request to a redirect target, even with
    // an otherwise valid source URL. Existing OAuth navigation is separate.
    request.followRedirects = false;
    final supplied = request.headers.entries
        .where((it) => it.key.toLowerCase() == 'authorization')
        .map((it) => it.value)
        .toList();
    request.headers.removeWhere((k, _) => k.toLowerCase() == 'authorization');
    if (policy._public(request)) {
      // The status endpoint verifies the stored session, but must not receive
      // another account's stale bearer from a pending request.
      if (uri.path == '/v1/auth/owner') {
        final session = policy.currentSession();
        if (session == null ||
            supplied.length != 1 ||
            supplied.single != 'Bearer $session') {
          _blocked();
        }
        request.headers['Authorization'] = 'Bearer $session';
      }
      return _inner.send(request);
    }
    if (!policy.canRead || _epoch != policy.generation) _blocked();
    final guest = policy.isGuest;
    if (guest && (!policy._guestRead(request) || supplied.isNotEmpty)) _blocked();
    final session = policy._ownerSession;
    if (supplied.isNotEmpty &&
        (supplied.length != 1 || supplied.single != 'Bearer $session')) {
      // Do not change the account of a stale explicit action.
      _blocked();
    }
    final epoch = policy.generation;
    if (!guest) request.headers['Authorization'] = 'Bearer $session';
    policy._privateClients.add(this);
    final response = await _inner.send(request);
    if (_closed || !policy.isCurrent(epoch)) _blocked();
    if ((response.statusCode == 401 || response.statusCode == 403) &&
        response.headers['x-steria-owner-gate'] == 'denied') {
      policy.revoke(denied: true);
      _blocked();
    }
    // Reject bytes arriving after a sign-out, denial or new owner epoch;
    // closing the underlying client also aborts any protected request.
    return raw.StreamedResponse(
      response.stream.map((chunk) {
        if (_closed || !policy.isCurrent(epoch)) _blocked();
        return chunk;
      }),
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _policy?._privateClients.remove(this);
    _inner.close();
  }
}

Future<raw.Response> get(Uri url, {Map<String, String>? headers}) async {
  final client = Client();
  try {
    return await client.get(url, headers: headers);
  } finally {
    client.close();
  }
}

Future<raw.Response> post(
  Uri url, {
  Map<String, String>? headers,
  Object? body,
  Encoding? encoding,
}) async {
  final client = Client();
  try {
    return await client.post(url, headers: headers, body: body, encoding: encoding);
  } finally {
    client.close();
  }
}


// Direct widget tests may not install the production policy. Once installed,
// only verified owner access can start a mutation; a public scope is read-only.
bool get publicGuest => OwnerAccessTransport.active?.isGuest == true;
bool get ownerActionsAllowed => OwnerAccessTransport.active?.isOpen ?? true;

// A mounted route's asynchronous work is bound to the access lifetime that
// started it. An isolated test without a production policy has no epoch.
int? get accessEpoch => OwnerAccessTransport.active?.generation;
bool accessEpochIsCurrent(int? value) => value == null
    ? OwnerAccessTransport.active == null
    : OwnerAccessTransport.active?.isCurrent(value) == true;
