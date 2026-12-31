import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/onboarding/onboarding_cubit.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

import 'onboarding_examples.dart';
import 'package:steriaf/ui/widgets/steria_overlay_drag.dart';

/// Inside the existing navigator area (not a second navigator), so the
/// update banner is still reachable and closing never changes the route.
class OnboardingGate extends StatelessWidget {
  const OnboardingGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final open = context.watch<OnboardingCubit>().state;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: open,
          child: ExcludeSemantics(
            excluding: open,
            child: IgnorePointer(ignoring: open, child: child),
          ),
        ),
        if (open) const _OnboardingTour(key: ValueKey('onboarding-tour')),
      ],
    );
  }
}

class _OnboardingTour extends StatefulWidget {
  const _OnboardingTour({super.key});

  @override
  State<_OnboardingTour> createState() => _OnboardingTourState();
}

typedef _Step = ({String title, String body, OnboardingExampleKind example});

class _OnboardingTourState extends State<_OnboardingTour> {
  static const List<_Step> _steps = [
    (
      example: OnboardingExampleKind.building,
      title: 'Узнайте историю здания',
      body:
          'Введите адрес или выберите интересный дом на главной. '
          'В карточке — год постройки, архитектурный стиль и назначение, '
          'если они известны.',
    ),
    (
      example: OnboardingExampleKind.architect,
      title: 'Познакомьтесь с архитекторами',
      body:
          'Откройте имя архитектора в карточке, чтобы узнать о нём '
          'больше и увидеть другие здания, которые он спроектировал.',
    ),
    (
      example: OnboardingExampleKind.picture,
      title: 'Посмотрите на дом по-новому',
      body:
          'Переключайтесь между настоящей фотографией и рисунком ИИ, '
          'в том числе экспериментальным вариантом «ИИ Бета». Рисунки '
          'могут содержать неточности; для создания нового может понадобиться вход.',
    ),
    (
      example: OnboardingExampleKind.nearby,
      title: 'Исследуйте город',
      body:
          'Смотрите ближайшие здания на карте в карточке. '
          'Переходите к другим домам и сверяйтесь с доступными '
          'источниками, чтобы узнавать город глубже.',
    ),
  ];

  int _index = 0;
  double _horizontal = 0;
  bool _draggingHorizontal = false;
  bool _horizontalCandidate = false;
  final _bodyScroll = ScrollController(keepScrollOffset: false);
  final _practiceKey = GlobalKey();
  SteriaOverlayDrag? _activeDrag;

  static const _swipeThreshold = 56.0;
  static const _minFlingDistance = 18.0;

  void _close() => context.read<OnboardingCubit>().closeTour();

  @override
  void dispose() {
    _bodyScroll.dispose();
    super.dispose();
  }

  // A live practice example (map, search, drawing selector) retains every
  // pointer it needs. Outside that exact region the common top-bound body
  // gesture works normally; the fixed sheet handle is always available.
  bool _outsidePractice(Offset globalPosition) {
    final box = _practiceKey.currentContext?.findRenderObject();
    return box is! RenderBox || !box.hasSize ||
        !(box.localToGlobal(Offset.zero) & box.size).contains(globalPosition);
  }

  /// Gestures stop at the first/last page. Only the explicit final button
  /// finishes the tour; a stray horizontal swipe never closes it.
  void _step(int delta) {
    if (_activeDrag?.settlingDismiss == true || _activeDrag?.dragging == true) return;
    final next = (_index + delta).clamp(0, _steps.length - 1);
    if (next != _index && _bodyScroll.hasClients) _bodyScroll.jumpTo(0);
    setState(() {
      _index = next;
      _horizontal = 0;
      _draggingHorizontal = false;
      _horizontalCandidate = false;
    });
  }

  void _horizontalStart(DragStartDetails _) {
    if (_activeDrag?.settlingDismiss == true || _activeDrag?.dragging == true) return;
    // Flutter may resolve the horizontal recognizer by default when the
    // outer ScrollView has no extent, even on a purely vertical pointer.
    // A recognizer start is not horizontal user intent. Only an actual
    // horizontal delta owns the page swipe; a top body drag can still
    // acquire vertical ownership in the meantime.
    _horizontalCandidate = true;
    _horizontal = 0;
  }

  void _horizontalUpdate(DragUpdateDetails details) {
    if (!_horizontalCandidate || _activeDrag?.settlingDismiss == true ||
        _activeDrag?.dragging == true) return;
    final delta = details.primaryDelta ?? 0;
    if (delta.abs() < .5) return;
    setState(() {
      _draggingHorizontal = true;
      _horizontal += delta;
    });
  }

  void _horizontalEnd(DragEndDetails details) {
    _horizontalCandidate = false;
    if (!_draggingHorizontal || _activeDrag?.settlingDismiss == true ||
        _activeDrag?.dragging == true) {
      _cancelHorizontal();
      return;
    }
    final speed = details.primaryVelocity ?? 0;
    final distance = _horizontal;
    if (distance.abs() >= _swipeThreshold ||
        (distance.abs() >= _minFlingDistance &&
            speed.abs() >= 550 &&
            speed.sign == distance.sign)) {
      _step(distance < 0 ? 1 : -1);
    } else {
      _cancelHorizontal();
    }
  }

  void _cancelHorizontal() {
    _horizontalCandidate = false;
    if (!_draggingHorizontal) return;
    setState(() {
      _draggingHorizontal = false;
      _horizontal = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final step = _steps[_index];
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = theme.extension<GlassColors>();
    final last = _index == _steps.length - 1;
    final label = glass?.label ?? colors.onSurface;
    final secondary = glass?.secondaryLabel ?? colors.onSurfaceVariant;
    final accent = glass?.accent ?? colors.primary;
    final compact = MediaQuery.sizeOf(context).height < 600;
    final description = Text(
      step.body,
      style: theme.textTheme.bodyLarge?.copyWith(color: label),
    );
    void forward() => last ? _close() : _step(1);

    final content = Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Знакомство со Steria • ${_index + 1} из ${_steps.length}',
            style: theme.textTheme.labelLarge?.copyWith(color: secondary),
          ),
          const SizedBox(height: 8),
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(
              step.title,
              style: theme.textTheme.headlineSmall?.copyWith(
                color: label,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (!compact) ...[const SizedBox(height: 10), description],
          const SizedBox(height: 16),
          KeyedSubtree(
            key: _practiceKey,
            child: OnboardingExample(
              key: ValueKey('onboarding-example-$_index'),
              kind: step.example,
            ),
          ),
          if (compact) ...[const SizedBox(height: 10), description],
        ],
      ),
    );
    final controls = Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (glass != null)
            ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _steps.length; i++)
                    AnimatedContainer(
                      duration: GlassMotion.of(context, 210),
                      curve: GlassMotion.curve,
                      width: i == _index ? 19 : 7,
                      height: 7,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: i == _index ? accent : glass.separator,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
            )
          else
            LinearProgressIndicator(value: (_index + 1) / _steps.length),
          const SizedBox(height: 16),
          if (glass != null)
            Pressable(
              onTap: forward,
              child: GlassSurface(
                radius: 24,
                minTint: 0.65,
                shadow: false,
                blur: false,
                child: SizedBox(
                  height: 48,
                  child: Center(
                    child: Text(
                      last ? 'Начать' : 'Далее',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ),
                ),
              ),
            )
          else
            FilledButton(
              onPressed: forward,
              child: Text(last ? 'Начать' : 'Далее'),
            ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              if (_index > 0)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: accent),
                  onPressed: () => _step(-1),
                  child: const Text('Назад'),
                ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: accent),
                onPressed: _close,
                child: const Text('Пропустить'),
              ),
            ],
          ),
        ],
      ),
    );
    // Leave navigation within reach even when the content must scroll on
    // small screens or with enlarged text.
    Widget surfaceBuilder(BuildContext context, SteriaOverlayDrag drag) {
    _activeDrag = drag;
    final scrolling = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Keep the vertical dismiss gesture on a generous, fixed grab
        // target. The scrollable body and practice components retain their
        // own vertical gestures even on a short viewport.
        Semantics(
          button: true,
          label: 'Закрыть знакомство',
          hint: 'Потяните вниз, чтобы закрыть',
          onTap: _close,
          child: drag.handle(
            key: const ValueKey('onboarding-drag-handle'),
            child: SizedBox(
              height: 48,
              width: double.infinity,
              child: Center(
                child: Container(
                  height: 4,
                  width: 36,
                  decoration: BoxDecoration(
                    color: glass?.secondaryLabel ?? colors.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
        ),
        Flexible(
          child: drag.body(
            atTop: () => !_bodyScroll.hasClients || _bodyScroll.offset <= .5,
            canStart: _outsidePractice,
            retainScrollRecognizer: _bodyScroll,
            child: IgnorePointer(
              ignoring: drag.settlingDismiss,
              child: SingleChildScrollView(
                key: ValueKey('onboarding-scroll-$_index'),
                controller: _bodyScroll,
                child: glass == null || MediaQuery.disableAnimationsOf(context)
                    ? content
                    : TweenAnimationBuilder<double>(
                        key: ValueKey('onboarding-transition-$_index'),
                        tween: Tween(begin: .65, end: 1),
                        duration: GlassMotion.of(context, 180),
                        builder: (_, opacity, child) =>
                            Opacity(opacity: opacity, child: child),
                        child: content,
                      ),
              ),
            ),
          ),
        ),
        IgnorePointer(ignoring: drag.settlingDismiss, child: controls),
      ],
    );
    return glass != null
        ? GlassSurface(
            radius: 36,
            minTint: 0.78,
            child: scrolling,
          )
        : Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(28),
            clipBehavior: Clip.antiAlias,
            child: scrolling,
          );
    }
    return Material(
      color: glass != null
          ? Colors.black.withValues(alpha: 0.17)
          : colors.scrim.withValues(alpha: 0.55),
      child: SafeArea(
        minimum: const EdgeInsets.all(12),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                    _step(-1),
                const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                    _step(1),
                const SingleActivator(LogicalKeyboardKey.escape): _close,
              },
              child: Focus(
                autofocus: true,
                child: GestureDetector(
                  key: const ValueKey('onboarding-swipe-area'),
                  behavior: HitTestBehavior.translucent,
                  excludeFromSemantics: true,
                  dragStartBehavior: DragStartBehavior.down,
                  onHorizontalDragStart: _horizontalStart,
                  onHorizontalDragUpdate: _horizontalUpdate,
                  onHorizontalDragEnd: _horizontalEnd,
                  onHorizontalDragCancel: _cancelHorizontal,
                  child: SteriaOverlaySheetMotion(
                    offsetKey: const ValueKey('onboarding-drag-offset'),
                    onDismissed: _close,
                    dragEnabled: !_draggingHorizontal,
                    horizontalOffset: (_horizontal * .28).clamp(-36.0, 36.0),
                    horizontalDragging: _draggingHorizontal,
                    builder: surfaceBuilder,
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
