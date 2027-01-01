import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:steriaf/browser/browser.dart' as browser;
import 'package:steriaf/api/owner_http.dart' as transport;

import 'account_repository.dart';
import 'account_state.dart';

/// Signs the visitor in and remembers it between launches.
///
/// The browser leaves the app for the page of Google or Yandex and comes back
/// with a ticket in the address. The ticket works only together with a secret
/// that stayed here.
class AccountCubit extends Cubit<AccountState> {
  AccountCubit({
    SharedPreferences? prefs,
    this._leave = browser.leaveFor,
    this._replaceAddress = browser.replaceAddress,
  })  : _prefs = prefs,
        super(_read(prefs));

  static const _sessionKey = 'account.session';
  static const _providerKey = 'account.provider';
  static const _verifierKey = 'account.verifier';
  static const _houseKey = 'account.house';

  /// Null when the storage is unavailable; signing in is then impossible.
  final SharedPreferences? _prefs;
  final void Function(Uri page) _leave;
  final void Function(Uri address) _replaceAddress;
  final _repository = AccountRepository();
  Future<void>? _signOutCleanup;
  int _offerRevision = 0;
  Future<bool?>? _offerInFlight;

  // In-memory admission guard for legacy explicit searches. Closing or
  // opening a card cannot turn a lost/limited POST into another paid request.
  // The backend remains authoritative across app sessions.
  final _legacySearchAttempts = <String>{};
  final _legacySearchObserved = <String>{};
  final _legacySearchRevisions = <String, int>{};
  int legacySearchRevision(String key) => _legacySearchRevisions[key] ?? 0;
  bool hasLegacySearchAttempt(String key) => _legacySearchAttempts.contains(key);
  bool claimLegacySearch(String key, {required int revision}) =>
      transport.ownerActionsAllowed && state.signedIn && revision == legacySearchRevision(key) && _legacySearchAttempts.add(key);
  void rememberLegacySearch(String key) {
    _legacySearchAttempts.add(key);
    _legacySearchObserved.add(key);
  }
  // Only a definitive no-admission reply in the same active session may
  // clear the claim, and never if running work was already observed.
  void releaseLegacySearch(String key) {
    if (!_legacySearchObserved.contains(key) && _legacySearchAttempts.remove(key)) {
      _legacySearchRevisions[key] = legacySearchRevision(key) + 1;
    }
  }

  /// Never throws: a blocked storage must not stop the app from starting.
  static Future<AccountCubit> load() async {
    try {
      return AccountCubit(prefs: await SharedPreferences.getInstance());
    } catch (_) {
      return AccountCubit();
    }
  }

  static AccountState _read(SharedPreferences? prefs) {
    final session = prefs?.get(_sessionKey);
    if (session is! String) return const AccountState();
    return AccountState(
      session: session,
      provider: SignInProvider.values.asNameMap()[prefs?.get(_providerKey)],
    );
  }

  /// Finishes a sign-in if [address] is the way back from one. Returns the
  /// house that was open before it.
  Future<String?> start(Uri address) async {
    final offered = _offer();
    final query = {...address.queryParameters};
    final ticket = query.remove('signin');
    final error = query.remove('signin_error');
    if (ticket == null && error == null) {
      await offered;
      return null;
    }
    // A reload or a shared link must not repeat it.
    _replaceAddress(Uri(
      scheme: address.scheme,
      host: address.host,
      port: address.hasPort ? address.port : null,
      path: address.path,
      queryParameters: query.isEmpty ? null : query,
      fragment: address.hasFragment ? address.fragment : null,
    ));
    final verifier = _prefs?.getString(_verifierKey);
    final house = _prefs?.getString(_houseKey);
    await _forget([_verifierKey, _houseKey]);
    // Not started here: an old link, or somebody else's.
    if (verifier == null) return null;

    if (ticket == null) {
      _fail(error == 'denied' ? 'Вы не вошли' : 'Войти не получилось');
      await _forget([_sessionKey, _providerKey]);
      return house;
    }
    try {
      final session = await _repository.session(ticket, verifier);
      await _save(_sessionKey, session);
      emit(AccountState(
        providers: state.providers,
        publicReadOnly: state.publicReadOnly,
        session: session,
        provider: SignInProvider.values.asNameMap()[_prefs?.get(_providerKey)],
      ));
    } catch (_) {
      _fail('Войти не получилось');
      await _forget([_sessionKey, _providerKey]);
    }
    return house;
  }

  /// Wait for the newest applicable public advertisement, even if an
  /// older startup/OAuth request finishes after a later refresh.
  Future<bool> refreshAccess() async {
    var pending = _offer();
    while (true) {
      final value = await pending;
      final newest = _offerInFlight;
      if (newest != null && !identical(newest, pending)) {
        pending = newest;
        continue;
      }
      return value ?? state.publicReadOnly;
    }
  }

  void invalidatePublicAccess() {
    _offerRevision++;
    _offerInFlight = null;
    emit(AccountState(providers: state.providers, session: state.session,
      provider: state.provider, problem: state.problem));
  }

  Future<bool?> _offer() {
    final revision = ++_offerRevision;
    late final Future<bool?> request;
    request = _readOffer(revision).whenComplete(() {
      if (identical(_offerInFlight, request)) _offerInFlight = null;
    });
    return _offerInFlight = request;
  }

  Future<bool?> _readOffer(int revision) async {
    try {
      final offer = await _repository.access();
      if (isClosed || revision != _offerRevision) return null;
      emit(AccountState(
        providers: offer.providers,
        publicReadOnly: offer.publicReadOnly,
        session: state.session,
        provider: state.provider,
        problem: state.problem,
      ));
      return offer.publicReadOnly;
    } catch (_) {
      if (isClosed || revision != _offerRevision) return null;
      // Never retain public access on a failed or unknown capability.
      emit(AccountState(providers: state.providers, session: state.session,
        provider: state.provider, problem: state.problem));
      return false;
    }
  }

  void _fail(String problem) =>
      emit(AccountState(providers: state.providers, problem: problem, publicReadOnly: state.publicReadOnly));

  /// Leaves the app for the page of [provider]. The [house], an address, opens
  /// again on return.
  Future<void> signIn(SignInProvider provider, {String? house}) async {
    // A quick new sign-in must not race the previous sign-out removing its
    // new verifier or exact return target.
    await _signOutCleanup;
    final random = Random.secure();
    final verifier = _encode([for (var i = 0; i < 32; i++) random.nextInt(256)]);
    if (!await _save(_verifierKey, verifier)) {
      _fail('Браузер не даёт сохранить вход');
      return;
    }
    await _save(_providerKey, provider.name);
    if (house == null) {
      await _forget([_houseKey]);
    } else {
      await _save(_houseKey, house);
    }
    _leave(_repository.page(
        provider, _encode(sha256.convert(utf8.encode(verifier)).bytes)));
  }

  static String _encode(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  /// The backend no longer accepts the session, or nobody has signed in.
  Future<void> expired() async {
    if (state.signedIn) await signOut();
    if (state.providers.isEmpty) await _offer();
  }

  Future<void> signOut() async {
    _offerRevision++;
    _offerInFlight = null;
    // Keep opaque unresolved legacy admission claims until the app closes;
    // ending a session is not permission to repeat potentially paid work.
    emit(AccountState(providers: state.providers));
    final cleanup = _forget([_sessionKey, _providerKey, _verifierKey, _houseKey]);
    _signOutCleanup = cleanup;
    await cleanup;
    if (identical(_signOutCleanup, cleanup)) _signOutCleanup = null;
  }

  Future<bool> _save(String key, String value) async {
    try {
      return await _prefs?.setString(key, value) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _forget(List<String> keys) async {
    try {
      for (final key in keys) {
        await _prefs?.remove(key);
      }
    } catch (_) {
      // Nothing else depends on it.
    }
  }
}
