import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/api/owner_http.dart';
import 'package:steriaf/app_version.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/frosted_photo.dart';
import 'package:steriaf/ui/pages/pages.dart';
import 'package:steriaf/ui/widgets/shared_building_page.dart';

/// The public app is only this login/check shell. Private navigation, city
/// caches, card/search state and all media widgets are constructed inside one
/// verified owner lifetime, never while a token is merely locally present.
class OwnerAccessGate extends StatefulWidget {
  const OwnerAccessGate({
    super.key,
    required this.address,
    required this.transport,
    required this.app,
  });

  final Uri address;
  final OwnerAccessTransport transport;
  final Widget Function(SharedBuildingLaunch? shared) app;

  @override
  State<OwnerAccessGate> createState() => _OwnerAccessGateState();
}

class _OwnerAccessGateState extends State<OwnerAccessGate> {
  late final AccountCubit _account = context.read<AccountCubit>();
  late final StreamSubscription<AccountState> _accounts;
  final _repository = AccountRepository();
  AppLifecycleListener? _lifecycle;
  Timer? _checkTimer;
  _AccessScope? _scope;
  SharedBuildingLaunch? _pendingShared;
  String? _legacyReturn, _notice, _observedSession;
  bool _booting = true, _checking = true;
  int _generation = 0;
  Future<void> _catalogueCleanup = Future.value();

  @override
  void initState() {
    super.initState();
    _pendingShared = SharedBuildingLaunch.fromUri(widget.address);
    _observedSession = _account.state.session;
    _accounts = _account.stream.listen(_accountChanged);
    _lifecycle = AppLifecycleListener(onResume: _recheck);
    _checkTimer = Timer.periodic(const Duration(minutes: 1), (_) => _recheck());
    unawaited(_boot());
  }

  void _recheck() {
    if (mounted && _scope != null && !_checking) {
      unawaited(_verify(background: true, refreshCapability: widget.transport.isGuest));
    }
  }

  Future<void> _boot() async {
    String? returned;
    try {
      returned = await _account.start(widget.address);
    } catch (_) {
      // An unavailable account service must leave the login gate closed.
    }
    if (!mounted) return;
    if (returned != null) {
      final target = _savedTarget(returned);
      if (target != null) {
        _pendingShared = SharedBuildingLaunch.forTarget(target);
      } else if (!returned.contains('://')) {
        // Compatibility with an older Petersburg OAuth return, not a
        // fallback for a malformed exact shared/feature link.
        _legacyReturn = returned;
      }
    }
    _observedSession = _account.state.session;
    _booting = false;
    await _verify();
  }

  BuildingShareTarget? _savedTarget(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !const {'steria-shared', 'steria-feature'}.contains(uri.scheme) ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.pathSegments.length != 1) {
      return null;
    }
    return BuildingShareTarget.exact(uri.host, uri.pathSegments.single);
  }

  String? get _signInTarget {
    final target = _pendingShared?.target;
    return target == null ? null : 'steria-shared://${target.city}/${target.id}';
  }

  void _accountChanged(AccountState state) {
    if (_booting) return;
    if (state.session == _observedSession) {
      // A denied public read or a failed recheck immediately closes the
      // mounted guest scope. No previous capability grants further access.
      if (_scope?.guest == true && !state.publicReadOnly) {
        _generation++;
        _hidePrivateScope();
        setState(() {
          _checking = false;
          _notice = 'Публичный доступ сейчас недоступен.';
        });
      }
      return;
    }
    _observedSession = state.session;
    _generation++;
    _checking = false;
    _hidePrivateScope();
    // A role transition needs a fresh server advertisement before a guest
    // can mount. Do not infer it from the previous owner or local token.
    unawaited(_verify(refreshCapability: state.session == null));
  }

  void _hidePrivateScope() {
    // Revocation precedes another frame or any asynchronous cleanup. The
    // private navigator is removed without an AnimatedSwitcher retaining it.
    widget.transport.revoke();
    FrostedPhoto.clearOwnerAssetBlurs();
    final old = _scope;
    _scope = null;
    _pendingShared ??= SharedBuildingLaunch.fromUri(Uri.base);
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    final cleanup = old?.cities.retireOwnerScope() ?? CityCubit.clearPersistedCatalogue();
    _catalogueCleanup = Future.wait([_catalogueCleanup, cleanup]).then((_) {});
    if (old != null) {
      // Allow route disposal to cancel private work before closing its blocs.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(old.close());
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
      });
    }
  }

  bool _stillCurrent(int attempt, String? session) =>
      mounted &&
      attempt == _generation &&
      session == _account.state.session;

  Future<void> _verify({bool background = false, bool refreshCapability = false}) async {
    if (!mounted || (_checking && background)) return;
    final attempt = ++_generation;
    final session = _account.state.session;
    _checking = true;
    if (!background) setState(() {});
    if (session == null) {
      final advertised = refreshCapability ? await _account.refreshAccess() : _account.state.publicReadOnly;
      if (!_stillCurrent(attempt, session)) return;
      if (advertised && _account.state.publicReadOnly) {
        if (_scope?.guest == true && widget.transport.isGuest) {
          _checking = false;
          return;
        }
        if (widget.transport.confirmPublicRead(true)) {
          // Even an anonymous cold start must erase any old owner catalogue,
          // not just ignore it. Guest rows are never persisted under this key.
          _catalogueCleanup = Future.wait([_catalogueCleanup,
            CityCubit.clearPersistedCatalogue()]).then((_) {});
          await _mount(attempt, session, guest: true);
          return;
        }
      }
      _hidePrivateScope();
      if (mounted) {
        setState(() {
          _checking = false;
          _notice ??= 'Доступ только владельцу Steria.';
        });
      }
      return;
    }
    final result = await _repository.verifyOwner(session);
    if (!_stillCurrent(attempt, session)) return;
    if (result != OwnerVerification.owner) {
      _notice = switch (result) {
        OwnerVerification.expired => 'Сеанс завершён. Войдите снова.',
        OwnerVerification.forbidden =>
          'Этот аккаунт не является владельцем Steria.',
        _ => 'Не удалось подтвердить доступ. Попробуйте ещё раз.',
      };
      _hidePrivateScope();
      setState(() => _checking = false);
      if (result == OwnerVerification.expired ||
          result == OwnerVerification.forbidden) {
        await _account.signOut();
      }
      return;
    }
    if (_scope != null && widget.transport.isOpen) {
      _checking = false;
      return;
    }
    if (!widget.transport.confirmVerifiedOwner(session)) {
      _hidePrivateScope();
      setState(() {
        _checking = false;
        _notice = 'Не удалось подтвердить текущий сеанс.';
      });
      return;
    }

    await _mount(attempt, session, guest: false);
  }

  Future<void> _mount(int attempt, String? session, {required bool guest}) async {
    // A fresh scope avoids stale detail/feed/map data across auth lifetimes.
    // A revoked scope must finish local catalogue cleanup before another
    // verified session reads it. Network reads are independently cancelled.
    await _catalogueCleanup;
    if (!_stillCurrent(attempt, session) || !widget.transport.canRead) return;
    final cities = await CityCubit.load(publicScope: guest);
    if (!_stillCurrent(attempt, session) || !widget.transport.canRead) {
      // This unpublished controller never owns the active cache. A later
      // verified scope may already be using it.
      await cities.close();
      return;
    }
    // Start the one authenticated catalogue GET without holding the shell.
    // The exact shared route can join it; cached city controls work now.
    final startup = cities.beginStartupRefresh();
    final shared = _pendingShared;
    _pendingShared = null;
    final scope = _AccessScope(
      cities,
      shared,
      guest ? null : _legacyReturn,
      guest: guest,
    );
    _legacyReturn = null;
    setState(() {
      _scope = scope;
      _checking = false;
      _notice = null;
    });
    // Old explicitly initiated OAuth return is restored only after the owner
    // is authenticated and the private navigator is mounted.
    if (scope.legacyReturn != null) {
      unawaited(startup.then((_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && identical(_scope, scope) &&
              widget.transport.isOpen && scope.cities.state.id == 'spb') {
            scope.houses.add(SearchHouseEvent(scope.legacyReturn!, allowEntry: false));
          }
        });
        // The catalogue may finish without changing a cached city; ensure
        // the post-frame restore still runs in that case.
        WidgetsBinding.instance.ensureVisualUpdate();
      }));
    }
  }

  Future<void> _retry() async {
    if (_checking) return;
    setState(() {
      _notice = null;
      _checking = true;
    });
    // Refresh the public provider list without replaying a consumed OAuth
    // ticket or changing the exact pending shared target.
    try {
      await _account.start(widget.address.replace(queryParameters: {}));
    } catch (_) {}
    if (mounted) await _verify();
  }

  Future<void> _signIn() async {
    if (_checking || _account.state.session != null) return;
    setState(() => _checking = true);
    try {
      await _account.signIn(SignInProvider.yandex, house: _signInTarget);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  void dispose() {
    _generation++;
    _accounts.cancel();
    _checkTimer?.cancel();
    _lifecycle?.dispose();
    widget.transport.revoke();
    FrostedPhoto.clearOwnerAssetBlurs();
    final old = _scope;
    if (old != null) unawaited(old.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = _scope;
    if (scope != null && widget.transport.canRead && scope.guest == widget.transport.isGuest) {
      return MultiBlocProvider(
        key: ObjectKey(scope),
        providers: [
          BlocProvider.value(value: scope.cities),
          BlocProvider.value(value: scope.houses),
          BlocProvider.value(value: scope.navigator),
        ],
        child: widget.app(scope.shared),
      );
    }
    final appearance = context.watch<AppearanceCubit>().state;
    final state = context.watch<AccountCubit>().state;
    return MaterialApp(
      title: 'Steria',
      key: const ValueKey('owner-access-shell'),
      theme: appearance.design == AppDesign.glass
          ? glassThemeData(Brightness.light)
          : ThemeData.light(),
      darkTheme: appearance.design == AppDesign.glass
          ? glassThemeData(Brightness.dark)
          : ThemeData.dark(),
      themeMode: appearance.themeMode,
      // The public verifier has no Navigator and cannot resolve private
      // platform routes. The verified scope restores the exact destination.
      builder: (_, _) => Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.lock_outline, size: 56),
                    const SizedBox(height: 16),
                    const Text(
                      'Steria',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _checking
                          ? 'Подтверждаю доступ владельца…'
                          : state.problem ?? _notice ?? 'Доступ только владельцу.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    if (_checking)
                      const LinearProgressIndicator(semanticsLabel: 'Проверка доступа владельца')
                    else ...[
                      if (state.session == null &&
                          state.providers.contains(SignInProvider.yandex))
                        FilledButton(
                          key: const ValueKey('owner-access-sign-in'),
                          onPressed: _signIn,
                          child: const Text('Войти через Яндекс'),
                        ),
                      TextButton(
                        key: const ValueKey('owner-access-retry'),
                        onPressed: _retry,
                        child: const Text('Повторить проверку'),
                      ),
                      if (state.session != null)
                        TextButton(
                          key: const ValueKey('owner-access-sign-out'),
                          onPressed: _account.signOut,
                          child: const Text('Выйти'),
                        ),
                    ],
                    const SizedBox(height: 16),
                    const Text(
                      'Версия $appVersion',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AccessScope {
  _AccessScope(this.cities, this.shared, this.legacyReturn, {required this.guest})
      : navigator = NavigatorBloc(
          initialDestination: shared != null || legacyReturn != null
              ? SteriaDestination.search
              : destinationByPageName(
                    WidgetsBinding.instance.platformDispatcher.defaultRouteName,
                  ) ?? SteriaDestination.search,
        );

  final bool guest;
  final CityCubit cities;
  final SharedBuildingLaunch? shared;
  final String? legacyReturn;
  final HouseBloc houses = HouseBloc();
  final NavigatorBloc navigator;

  Future<void> close() async {
    await Future.wait([
      cities.closeOwnerScope(),
      houses.close(),
      navigator.close(),
    ]);
  }
}
