import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/app_version.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';

import 'app_update.dart';

/// Owns exactly one update check and installer for the entire running app,
/// independently of the current route or selected design.
class GlobalAppUpdate extends StatefulWidget {
  const GlobalAppUpdate({super.key, required this.child});

  final Widget child;

  @override
  State<GlobalAppUpdate> createState() => _GlobalAppUpdateState();
}

class _GlobalAppUpdateState extends State<GlobalAppUpdate> {
  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  AppUpdate? _update;
  bool _checking = false;
  bool _installing = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    // Native and local builds cannot reload themselves.
    if (AppUpdater.instance.runningBuild == null) return;
    _lifecycle = AppLifecycleListener(onResume: _check);
    _timer = Timer.periodic(const Duration(minutes: 2), (_) => _check());
    _check();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (_checking || _installing || AppUpdater.instance.runningBuild == null) {
      return;
    }
    _checking = true;
    AppUpdate? update;
    try {
      update = await AppUpdater.instance.check();
    } catch (_) {
      // A stale or unavailable version.json is not an update offer.
    } finally {
      _checking = false;
    }
    if (!mounted || _installing) return;
    setState(() {
      if (update?.buildTime != _update?.buildTime) _failed = false;
      _update = update;
    });
  }

  Future<void> _install() async {
    final update = _update;
    if (update == null || _installing) return;
    setState(() {
      _installing = true;
      _failed = false;
    });
    try {
      await AppUpdater.instance.install(update);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _installing = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) => BlocListener<NavigatorBloc, int>(
    // Also check immediately when the user opens Settings. There is no
    // second checker on that page.
    listener: (_, index) {
      if (index == 1) _check();
    },
    child: _UpdateScope(
      update: _update,
      installing: _installing,
      failed: _failed,
      onInstall: _install,
      child: widget.child,
    ),
  );
}

class _UpdateScope extends InheritedWidget {
  const _UpdateScope({
    required this.update,
    required this.installing,
    required this.failed,
    required this.onInstall,
    required super.child,
  });

  final AppUpdate? update;
  final bool installing;
  final bool failed;
  final VoidCallback onInstall;

  @override
  bool updateShouldNotify(_UpdateScope oldWidget) =>
      update?.buildTime != oldWidget.update?.buildTime ||
      installing != oldWidget.installing ||
      failed != oldWidget.failed;
}

/// Surrounds the Navigator rather than individual pages, so pushed routes and
/// dialogs do not conceal the offer. The Navigator keeps its own widget and
/// receives the remaining layout space, not a covering overlay.
class AppUpdateBanner extends StatelessWidget {
  const AppUpdateBanner({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final state = context.dependOnInheritedWidgetOfExactType<_UpdateScope>();
    final update = state?.update;
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        if (state != null && update != null)
          Material(
            key: const ValueKey('global-update-banner'),
            color: colors.surfaceContainerHighest,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        [
                          update.version == appVersion
                              ? 'Доступно обновление'
                              : 'Доступна версия ${update.version}',
                          if (state.installing) 'загружаем…',
                          if (state.failed) 'не получилось, попробуйте ещё раз',
                        ].join('\n'),
                        style: TextStyle(color: colors.onSurface),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: state.installing ? null : state.onInstall,
                      child: const Text('Обновить'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        Expanded(
          key: const ValueKey('global-update-navigator'),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: update != null,
            child: child,
          ),
        ),
      ],
    );
  }
}
