import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/steria_motion.dart';

/// Colours of the search history, readable on both designs and themes.
class TraceTones {
  TraceTones.of(BuildContext context)
    : accent =
          Theme.of(context).extension<GlassColors>()?.accent ??
          Theme.of(context).colorScheme.primary,
      good = Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF84E3A7)
          : const Color(0xFF236841),
      warn = Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFFFFC56B)
          : const Color(0xFF8A5300),
      bad = Theme.of(context).colorScheme.error,
      muted =
          Theme.of(context).extension<GlassColors>()?.secondaryLabel ??
          Theme.of(context).colorScheme.onSurfaceVariant;

  final Color accent, good, warn, bad, muted;
}

/// Comes in once: [seen] remembers what was shown, so scrolling back or a
/// refresh of the running search does not play the entrance again.
class TraceReveal extends StatefulWidget {
  const TraceReveal({
    super.key,
    required this.id,
    required this.seen,
    required this.child,
    this.order = 0,
  });

  final String id;
  final Set<String> seen;
  final int order;
  final Widget child;

  @override
  State<TraceReveal> createState() => _TraceRevealState();
}

class _TraceRevealState extends State<TraceReveal> {
  late final bool _animate = widget.seen.add(widget.id);

  @override
  Widget build(BuildContext context) {
    if (!_animate || SteriaMotion.reduced(context)) return widget.child;
    final delay = math.min(widget.order, 8) * 60;
    final total = delay + SteriaMotion.transition.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: SteriaMotion.curve),
      builder: (_, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - value)),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

class TraceFlowStep {
  const TraceFlowStep(this.icon, this.label, this.value, {this.good = false});
  final IconData icon;
  final String label;
  final int value;
  final bool good;
}

/// What was left after each step: queries, links, opened pages, findings.
/// Bars share one scale, so the losses are visible at a glance.
class TraceFlow extends StatelessWidget {
  const TraceFlow({super.key, required this.steps});
  final List<TraceFlowStep> steps;

  @override
  Widget build(BuildContext context) {
    final tones = TraceTones.of(context);
    final most = steps.fold(1, (max, step) => math.max(max, step.value));
    return Column(
      children: [
        for (final step in steps)
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Icon(
                    step.icon,
                    size: 20,
                    color: step.good && step.value > 0
                        ? tones.good
                        : tones.accent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(step.label),
                        const SizedBox(height: 4),
                        TraceBar(
                          share: step.value / most,
                          color: step.good ? tones.good : tones.accent,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${step.value}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class TraceBar extends StatelessWidget {
  const TraceBar({super.key, required this.share, required this.color});
  final double share;
  final Color color;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: SizedBox(
      height: 6,
      width: double.infinity,
      child: ColoredBox(
        color: color.withValues(alpha: .16),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: share.clamp(0, 1).toDouble()),
          duration: SteriaMotion.movement(
            context,
            const Duration(milliseconds: 500),
          ),
          curve: SteriaMotion.curve,
          builder: (_, value, child) => FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: value,
            child: child,
          ),
          child: ColoredBox(color: color),
        ),
      ),
    ),
  );
}

enum TraceStepState { done, active, skipped, failed }

class TraceStep {
  const TraceStep({
    required this.icon,
    required this.title,
    required this.state,
    required this.time,
    this.duration,
    this.share = 0,
    this.details = const [],
  });

  final IconData icon;
  final String title, time;
  final TraceStepState state;

  /// Null while the step is running or when its end was not recorded.
  final String? duration;

  /// Of the longest step.
  final double share;
  final List<String> details;
}

/// The recorded steps on a line. Only the step the server works on now moves.
class TraceTimeline extends StatelessWidget {
  const TraceTimeline({
    super.key,
    required this.run,
    required this.steps,
    required this.seen,
  });
  final String run;
  final List<TraceStep> steps;
  final Set<String> seen;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (index, step) in steps.indexed)
        TraceReveal(
          key: ValueKey('trace-step-$index'),
          id: '$run/step/$index',
          seen: seen,
          order: index,
          child: _TimelineRow(step: step, last: index == steps.length - 1),
        ),
    ],
  );
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.step, required this.last});
  final TraceStep step;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final tones = TraceTones.of(context);
    final color = switch (step.state) {
      TraceStepState.done => tones.good,
      TraceStepState.active => tones.accent,
      TraceStepState.skipped => tones.muted,
      TraceStepState.failed => tones.bad,
    };
    final secondary = TextStyle(fontSize: 13, color: tones.muted);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 36,
            child: Column(
              children: [
                _Node(
                  icon: step.icon,
                  color: color,
                  active: step.state == TraceStepState.active,
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 2,
                      color: color.withValues(alpha: .35),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: 6, bottom: last ? 0 : 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    step.title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    [
                      step.time,
                      switch (step.state) {
                        TraceStepState.active => 'идёт сейчас',
                        TraceStepState.skipped => 'пропущен',
                        TraceStepState.failed => 'не получилось',
                        TraceStepState.done => step.duration,
                      },
                    ].nonNulls.join(' · '),
                    style: secondary,
                  ),
                  if (step.duration != null && step.share > 0) ...[
                    const SizedBox(height: 5),
                    TraceBar(share: step.share, color: color),
                  ],
                  for (final line in step.details)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(line, style: const TextStyle(fontSize: 14)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Node extends StatefulWidget {
  const _Node({required this.icon, required this.color, required this.active});
  final IconData icon;
  final Color color;
  final bool active;

  @override
  State<_Node> createState() => _NodeState();
}

class _NodeState extends State<_Node> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  void _sync() {
    if (widget.active && !SteriaMotion.reduced(context)) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Node old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 36,
    child: Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        if (widget.active)
          AnimatedBuilder(
            animation: _pulse,
            builder: (_, __) => Container(
              width: 28 + 14 * _pulse.value,
              height: 28 + 14 * _pulse.value,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.color.withValues(alpha: .3 * (1 - _pulse.value)),
              ),
            ),
          ),
        AnimatedContainer(
          duration: SteriaMotion.movement(context),
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.color.withValues(alpha: .16),
            border: Border.all(color: widget.color, width: 1.6),
          ),
          child: Icon(widget.icon, size: 16, color: widget.color),
        ),
      ],
    ),
  );
}
