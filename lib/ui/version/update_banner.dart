import '../widgets/press_feedback.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/semantics.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/app_version.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';

import 'app_update.dart';
import 'update_cat.dart';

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
/// dialogs do not conceal the offer. The card is a top-layer notification;
/// the Navigator retains its full size and safe area without a layout jump.
class AppUpdateBanner extends StatelessWidget {
  const AppUpdateBanner({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final state = context.dependOnInheritedWidgetOfExactType<_UpdateScope>();
    final update = state?.update;
    final colors = Theme.of(context).colorScheme;
    final glass = Theme.of(context).extension<GlassColors>();
    Widget banner = const SizedBox.shrink();
    if (state != null && update != null) {
      final title = [
        update.version == appVersion
            ? 'Доступно обновление'
            : 'Доступна версия ${update.version}',
        if (state.installing) 'загружаем…',
        if (state.failed) 'не получилось, попробуйте ещё раз',
      ].join('\n');
      final content = Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(
          children: [
            if (state.installing) ...[
              const UpdateCat(),
              const SizedBox(width: 10),
            ] else if (glass != null) ...[
              Icon(
                CupertinoIcons.arrow_down_circle,
                color: glass.accent,
                size: 22,
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  title,
                  style: TextStyle(
                    color: glass?.label ?? colors.onSurface,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            if (!state.installing) ...[
              const SizedBox(width: 8),
              // Give this action its own AX node and explicit callback. A
              // transparent visual overlay must not share the semantics node
              // of a button on the Navigator underneath.
              Semantics(
                key: const ValueKey('global-update-action'),
                container: true,
                button: true,
                enabled: true,
                label: 'Обновить',
                onTap: state.onInstall,
                excludeSemantics: true,
                child: glass == null
                    ? FilledButton(
                        onPressed: state.onInstall,
                        child: const Text('Обновить'),
                      )
                    : ImmediatePressFeedback(scale: 1, highlight: true, child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        minimumSize: const Size(44, 44),
                        onPressed: state.onInstall,
                        child: Text(
                          'Обновить',
                          style: TextStyle(
                            color: glass.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )),
              ),
            ],
          ],
        ),
      );
      final card = glass == null
          ? Material(
              key: const ValueKey('global-update-banner'),
              color: colors.surfaceContainerHighest,
              elevation: 8,
              borderRadius: BorderRadius.circular(24),
              clipBehavior: Clip.antiAlias,
              child: content,
            )
          : GlassSurface(
              key: const ValueKey('global-update-banner'),
              radius: 24,
              minTint: .76,
              blur: true,
              // MaterialApp.builder is outside a route Material; supply a
              // transparent Material for correct typography and semantics.
              child: Material(type: MaterialType.transparency, child: content),
            );
      banner = Semantics(
        key: const ValueKey('global-update-overlay'),
        container: true,
        explicitChildNodes: true,
        sortKey: const OrdinalSortKey(0, name: 'app-overlay-order'),
        child: Listener(
          // Consume hits in the exact card bounds, including title and
          // padding. The surrounding page remains fully interactive.
          behavior: HitTestBehavior.opaque,
          child: RepaintBoundary(
            key: const ValueKey('global-update-card-render'),
            child: card,
          ),
        ),
      );
    }
    final motion = glass != null && !MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        KeyedSubtree(
          key: const ValueKey('global-update-navigator'),
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            sortKey: const OrdinalSortKey(1, name: 'app-overlay-order'),
            child: child,
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: ExcludeSemantics(
                    excluding: update == null,
                    child: IgnorePointer(
                      ignoring: update == null,
                      child: motion
                          ? AnimatedSwitcher(
                              duration: GlassMotion.of(context, 240),
                              switchInCurve: GlassMotion.curve,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder: (child, animation) =>
                                  FadeTransition(
                                    opacity: animation,
                                    child: SlideTransition(
                                      position: Tween<Offset>(
                                        begin: const Offset(0, -.24),
                                        end: Offset.zero,
                                      ).animate(animation),
                                      child: child,
                                    ),
                                  ),
                              child: banner,
                            )
                          : banner,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
