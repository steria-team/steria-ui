import '../widgets/press_feedback.dart';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:flutter/cupertino.dart' show CupertinoButton, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/release/release_cubit.dart';
import 'package:steriaf/data/releases.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

/// Inside the navigator area so the global update banner remains reachable.
class ReleaseGate extends StatelessWidget {
  const ReleaseGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final release = context.watch<ReleaseCubit>().state;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: release != null,
          child: ExcludeSemantics(
            excluding: release != null,
            child: IgnorePointer(ignoring: release != null, child: child),
          ),
        ),
        if (release != null)
          _ReleaseSheet(key: const ValueKey('release-sheet'), release: release),
      ],
    );
  }
}

class _ReleaseSheet extends StatefulWidget {
  const _ReleaseSheet({super.key, required this.release});
  final Release release;

  @override
  State<_ReleaseSheet> createState() => _ReleaseSheetState();
}

class _ReleaseSheetState extends State<_ReleaseSheet>
    with WidgetsBindingObserver {
  final _bodyScroll = ScrollController();
  final _sheetFocus = FocusNode(debugLabel: 'Release announcement');
  bool _expanded = false;
  bool _dragging = false;
  bool _dismissing = false;
  double _drag = 0;

  static const _dismissDistance = 100.0;
  static const _minFlingDistance = 18.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_handleKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sheetFocus.requestFocus();
    });
  }

  // The application builder places this layer beside, not inside, the
  // Navigator's focus scope. Escape still reliably dismisses it if the
  // underlying route briefly owns primary focus during initial layout.
  bool _handleKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        mounted &&
        context.read<ReleaseCubit>().state != null) {
      _close();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_handleKey);
    _sheetFocus.dispose();
    _bodyScroll.dispose();
    super.dispose();
  }

  void _close() {
    if (mounted) context.read<ReleaseCubit>().dismiss();
  }

  // ReleaseGate lives above Navigator in the real app to preserve the
  // global update banner. Also cover platform back in that root position.
  @override
  Future<bool> didPopRoute() async {
    if (!mounted || context.read<ReleaseCubit>().state == null) return false;
    _close();
    return true;
  }

  void _startDrag(DragStartDetails _) {
    if (_dismissing) return;
    setState(() {
      _drag = 0;
      _dragging = true;
    });
  }

  void _updateDrag(DragUpdateDetails details) {
    if (!_dragging || _dismissing) return;
    setState(() => _drag = math.max(0.0, _drag + (details.primaryDelta ?? 0)));
  }

  void _cancelDrag() {
    if (!_dragging) return;
    setState(() {
      _dragging = false;
      _drag = 0;
    });
  }

  void _endDrag(DragEndDetails details) {
    if (!_dragging || _dismissing) return;
    final speed = details.primaryVelocity ?? 0;
    if (_drag >= _dismissDistance ||
        (_drag >= _minFlingDistance && speed >= 700)) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _close();
        return;
      }
      setState(() {
        _dragging = false;
        _dismissing = true;
        _drag = MediaQuery.sizeOf(context).height + 24;
      });
    } else {
      _cancelDrag();
    }
  }

  void _toggleNotes() {
    setState(() => _expanded = !_expanded);
    if (_bodyScroll.hasClients) _bodyScroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final release = widget.release;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final artwork = release.artwork;
    final glass = theme.extension<GlassColors>();
    final dark = theme.brightness == Brightness.dark;
    final label = glass?.label ?? colors.onSurface;
    final secondary = glass?.secondaryLabel ?? colors.onSurfaceVariant;
    final hasHighlights = release.highlights.isNotEmpty;
    final shown = hasHighlights && !_expanded
        ? release.highlights
        : release.notes;

    final handle = SizedBox(
      height: 48,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: Semantics(
              button: true,
              label: 'Закрыть обновление',
              hint: 'Потяните вниз, чтобы закрыть',
              onTap: _close,
              child: GestureDetector(
                key: const ValueKey('release-drag-handle'),
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                dragStartBehavior: DragStartBehavior.down,
                onVerticalDragStart: _startDrag,
                onVerticalDragUpdate: _updateDrag,
                onVerticalDragEnd: _endDrag,
                onVerticalDragCancel: _cancelDrag,
                child: Center(
                  child: Container(
                    height: 4,
                    width: 36,
                    decoration: BoxDecoration(
                      color: secondary,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 8,
            child: Semantics(
              label: 'Закрыть',
              child: IconButton(
                key: const ValueKey('release-close'),
                color: label,
                onPressed: _close,
                icon: const Icon(Icons.close),
              ),
            ),
          ),
        ],
      ),
    );

    final body = SingleChildScrollView(
      key: const ValueKey('release-body'),
      controller: _bodyScroll,
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (artwork != null)
            LayoutBuilder(
              builder: (context, constraints) {
                final cap = math.min(
                  220.0,
                  MediaQuery.sizeOf(context).height * .27,
                );
                return Center(
                  child: SizedBox(
                    width: math.min(constraints.maxWidth, cap * 1.6),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: AspectRatio(
                        aspectRatio: 1.6,
                        child: Image.asset(
                          artwork,
                          key: const ValueKey('release-artwork'),
                          fit: BoxFit.cover,
                          excludeFromSemantics: true,
                          errorBuilder: (_, _, _) => _ArtworkFallback(colors),
                        ),
                      ),
                    ),
                  ),
                );
              },
            )
          else
            SizedBox(height: 88, child: _ArtworkFallback(colors)),
          const SizedBox(height: 12),
          Text(
            'Что нового • ${release.app}',
            style: theme.textTheme.labelLarge?.copyWith(color: secondary),
          ),
          const SizedBox(height: 6),
          Semantics(
            header: true,
            child: Text(
              release.headline ?? 'Приложение обновилось',
              style: theme.textTheme.headlineSmall?.copyWith(
                color: label,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (final note in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      glass == null
                          ? Icons.check_circle_outline_rounded
                          : CupertinoIcons.check_mark_circled,
                      size: 20,
                      color: glass?.accent ?? colors.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      note,
                      style: theme.textTheme.bodyLarge?.copyWith(color: label),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );

    final footer = Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasHighlights)
            Semantics(
              expanded: _expanded,
              child: TextButton(
                key: const ValueKey('release-all-notes'),
                onPressed: _toggleNotes,
                child: Text(_expanded ? 'Кратко' : 'Все изменения'),
              ),
            ),
          if (glass == null)
            FilledButton(
              key: const ValueKey('release-action'),
              onPressed: _close,
              child: const Text('Отлично'),
            )
          else
            ImmediatePressFeedback(scale: 1, highlight: true, child: CupertinoButton(
              key: const ValueKey('release-glass-action'),
              color: glass.accent,
              borderRadius: BorderRadius.circular(26),
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
              onPressed: _close,
              child: Text(
                'Отлично',
                style: TextStyle(
                  color: dark ? Colors.black : Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )),
        ],
      ),
    );

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        handle,
        Flexible(child: body),
        footer,
      ],
    );
    final surface = glass == null
        ? Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(28),
            clipBehavior: Clip.antiAlias,
            child: content,
          )
        : GlassSurface(
            key: const ValueKey('release-glass-surface'),
            radius: 32,
            minTint: dark ? 0.82 : 0.72,
            blur: true,
            child: content,
          );
    return Material(
      color: colors.scrim.withValues(
        alpha: glass == null ? 0.55 : (dark ? 0.32 : 0.17),
      ),
      child: SafeArea(
        minimum: const EdgeInsets.all(12),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 480,
              maxHeight: MediaQuery.sizeOf(context).height * .90,
            ),
            child: PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, result) {
                if (!didPop) _close();
              },
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): _close,
                },
                child: FocusTraversalGroup(
                  child: Focus(
                    focusNode: _sheetFocus,
                    autofocus: true,
                    child: Semantics(
                      scopesRoute: true,
                      namesRoute: true,
                      explicitChildNodes: true,
                      label: 'Что нового',
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(
                          begin: 0,
                          end: MediaQuery.disableAnimationsOf(context)
                              ? 0
                              : _drag,
                        ),
                        duration: _dragging
                            ? Duration.zero
                            : GlassMotion.of(context, 180),
                        curve: GlassMotion.curve,
                        onEnd: () {
                          if (_dismissing) _close();
                        },
                        builder: (_, offset, child) => Transform.translate(
                          key: const ValueKey('release-drag-offset'),
                          offset: Offset(0, offset),
                          child: child,
                        ),
                        child: surface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ArtworkFallback extends StatelessWidget {
  const _ArtworkFallback(this.colors);
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: colors.primaryContainer,
    child: Center(
      child: Icon(
        Icons.auto_awesome_outlined,
        size: 44,
        color: colors.onPrimaryContainer,
      ),
    ),
  );
}
