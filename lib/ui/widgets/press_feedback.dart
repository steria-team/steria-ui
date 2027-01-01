import 'package:flutter/cupertino.dart';
import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'steria_motion.dart';

/// A raw pointer observer (not a recognizer). Shows feedback on the very
/// first frame, while the ordinary tap/scroll arena still owns the action.
/// Keep the feedback visible briefly for taps shorter than an animation frame.
class ImmediatePressFeedback extends StatefulWidget {
  const ImmediatePressFeedback({super.key, required this.child,
    this.enabled = true, this.scale = .97, this.highlight = false,
    this.onValidityChanged});
  final Widget child;
  final bool enabled, highlight;
  final double scale;
  final ValueChanged<bool>? onValidityChanged;
  @override
  State<ImmediatePressFeedback> createState() => ImmediatePressFeedbackState();
}

class ImmediatePressFeedbackState extends State<ImmediatePressFeedback> {
  bool _pressed = false, _released = false, _minimumElapsed = false;
  int? _pointer;
  Offset? _origin;
  Timer? _minimum;

  void _start() {
    _minimum?.cancel();
    _released = false;
    _minimumElapsed = false;
    if (!_pressed) setState(() => _pressed = true);
    _minimum = Timer(SteriaMotion.pressMinimum, () {
      _minimumElapsed = true;
      if (_released && mounted) _set(false);
    });
  }
  void _set(bool value) {
    if (mounted && value != _pressed) setState(() => _pressed = value);
  }
  void _release() {
    _pointer = null;
    _origin = null;
    _released = true;
    if (_minimumElapsed) _set(false);
  }
  void cancel() {
    _minimum?.cancel();
    _pointer = null;
    _origin = null;
    _released = true;
    _minimumElapsed = true;
    widget.onValidityChanged?.call(false);
    _set(false);
  }
  void pulse() {
    if (!widget.enabled) return;
    _start();
    _release();
  }
  void _down(PointerDownEvent event) {
    if (!widget.enabled || _pointer != null || event.buttons != kPrimaryButton) return;
    _pointer = event.pointer;
    _origin = event.position;
    widget.onValidityChanged?.call(true);
    _start();
  }
  void _move(PointerMoveEvent event) {
    if (_pointer != event.pointer || _origin == null) return;
    final size = context.size;
    if ((event.position - _origin!).distance > kTouchSlop ||
        (size != null && !(Offset.zero & size).contains(event.localPosition))) cancel();
  }
  @override
  void didUpdateWidget(covariant ImmediatePressFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && oldWidget.enabled) cancel();
  }
  @override
  void dispose() {
    _minimum?.cancel();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final reduced = SteriaMotion.reduced(context);
    final tone = Theme.of(context).colorScheme.onSurface;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: (event) { if (_pointer == event.pointer) _release(); },
      onPointerCancel: (event) { if (_pointer == event.pointer) cancel(); },
      child: AnimatedScale(
        key: const ValueKey('steria-press-scale'),
        scale: _pressed && !reduced ? widget.scale : 1,
        duration: reduced ? Duration.zero : _pressed ? SteriaMotion.pressIn : SteriaMotion.pressOut,
        curve: SteriaMotion.curve,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            widget.child,
            if (_pressed)
              Positioned.fill(child: IgnorePointer(child: DecoratedBox(
                key: const ValueKey('steria-pressed-highlight'),
                decoration: BoxDecoration(
                  color: tone.withValues(alpha: widget.highlight || reduced ? .11 : .055),
                  borderRadius: BorderRadius.circular(14),
                ),
              ))),
          ],
        ),
      ),
    );
  }
}

/// Accessible shared pressable. The raw pointer only controls appearance;
/// a completed tap is the sole touch activation, never pointer-down or a drag.
class SteriaPressable extends StatefulWidget {
  const SteriaPressable({super.key, required this.onTap, required this.child,
    this.label, this.scale = .97, this.highlight = false, this.disabledReason,
    this.minimumTarget = true, this.link = false,
    this.semanticValue, this.semanticLiveRegion = false,this.semanticSelected});
  final VoidCallback? onTap;
  final Widget child;
  final String? label, disabledReason, semanticValue;
  final bool semanticLiveRegion;
  final bool? semanticSelected;
  final double scale;
  final bool highlight, minimumTarget, link;
  @override
  State<SteriaPressable> createState() => _SteriaPressableState();
}

class _SteriaPressableState extends State<SteriaPressable> {
  final _feedback = GlobalKey<ImmediatePressFeedbackState>();
  bool _valid = true, _focus = false;
  void _activate({bool keyboard = false}) {
    if (widget.onTap == null || (!keyboard && !_valid)) return;
    if (keyboard) _feedback.currentState?.pulse();
    widget.onTap!();
  }
  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final focusColor = Theme.of(context).colorScheme.primary;
    final target = ConstrainedBox(
      constraints: widget.minimumTarget
          ? const BoxConstraints(minWidth: SteriaMotion.minimumTarget, minHeight: SteriaMotion.minimumTarget)
          : const BoxConstraints(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: enabled ? () => _activate() : null,
        onTapCancel: enabled ? () => _feedback.currentState?.cancel() : null,
        child: ImmediatePressFeedback(
          key: _feedback, enabled: enabled, scale: widget.scale,
          highlight: widget.highlight,
          onValidityChanged: (value) => _valid = value,
          child: Stack(fit: StackFit.passthrough, children: [
            widget.child,
            if (_focus && enabled) Positioned.fill(child: IgnorePointer(child: DecoratedBox(
              decoration: BoxDecoration(border: Border.all(color: focusColor, width: 2), borderRadius: BorderRadius.circular(14)),
            ))),
          ]),
        ),
      ),
    );
    return Semantics(
      button: !widget.link, link: widget.link, enabled: enabled, label: widget.label,
      hint: enabled ? null : widget.disabledReason,
      value: widget.semanticValue, liveRegion: widget.semanticLiveRegion,selected:widget.semanticSelected,
      onTap: enabled ? () => _activate(keyboard: true) : null,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.forbidden,
        onShowFocusHighlight: (value) { if (mounted) setState(() => _focus = value); },
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) { _activate(keyboard: true); return null; })},
        child: enabled ? target : Column(mainAxisSize: MainAxisSize.min, children: [
          Opacity(opacity: .48, child: target),
          if (widget.disabledReason case final reason?) Text(reason, style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
    );
  }
}

/// ButtonStyle's background layer keeps native Material keyboard/semantics
/// and tap arena intact, while all standard buttons get the same raw feedback.
Widget steriaButtonFeedback(BuildContext context, Set<WidgetState> states, Widget? child) =>
    ImmediatePressFeedback(enabled: !states.contains(WidgetState.disabled),
        scale: 1, highlight: true, child: child ?? const SizedBox.shrink());

/// Classic keeps its existing colours/shapes; only shared touch response is added.
ThemeData withClassicResponse(ThemeData theme) {
  ButtonStyle response(ButtonStyle? style) => (style ?? const ButtonStyle()).copyWith(
    backgroundBuilder: steriaButtonFeedback,
    minimumSize: const WidgetStatePropertyAll(Size(44,44)),
  );
  return theme.copyWith(
    textButtonTheme: TextButtonThemeData(style: response(theme.textButtonTheme.style)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: response(theme.outlinedButtonTheme.style)),
    filledButtonTheme: FilledButtonThemeData(style: response(theme.filledButtonTheme.style)),
    elevatedButtonTheme: ElevatedButtonThemeData(style: response(theme.elevatedButtonTheme.style)),
    iconButtonTheme: IconButtonThemeData(style: response(theme.iconButtonTheme.style)),
  );
}

/// Keep Cupertino's native drag/toggle and semantics; observe only pointer
/// appearance and reserve a 44pt logical touch area.
class SteriaSwitchFeedback extends StatelessWidget {
  const SteriaSwitchFeedback({super.key, required this.child});
  final CupertinoSwitch child;
  @override
  Widget build(BuildContext context) => ImmediatePressFeedback(
    enabled: child.onChanged != null, scale: 1, highlight: true,
    child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 44, minWidth: 44), child: child),
  );
}
