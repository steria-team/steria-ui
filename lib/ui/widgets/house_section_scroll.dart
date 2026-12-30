import 'package:flutter/material.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

typedef HouseSectionBuilder = Widget Function(
  BuildContext context,
  ScrollController scroll,
  GlobalKey nearbyAnchor,
  VoidCallback jumpToNearby,
);

/// Owns the existing detail scroll position independently of data polling.
/// The section may be outside a lazy ListView's painted/cache extent; warm up
/// the end of that same scroll view before aligning the actual anchor.
class HouseSectionScroll extends StatefulWidget {
  const HouseSectionScroll({super.key, required this.builder});
  final HouseSectionBuilder builder;

  @override
  State<HouseSectionScroll> createState() => _HouseSectionScrollState();
}

class _HouseSectionScrollState extends State<HouseSectionScroll> {
  final _scroll = ScrollController();
  final _nearby = GlobalKey();
  bool _jumping = false;

  Future<void> _jump() async {
    if (_jumping || !_scroll.hasClients) return;
    _jumping = true;
    try {
      // The maximum extent of variable-size lazy rows is an estimate until
      // later rows are laid out. Never issue a new data or map request here.
      for (var step = 0; step < 3 && mounted; step++) {
        if (_nearby.currentContext case final target?) {
          await Scrollable.ensureVisible(
            target,
            alignment: 0,
            duration: GlassMotion.of(context, 260),
            curve: GlassMotion.curve,
          );
          return;
        }
        if (!_scroll.hasClients) return;
        final end = _scroll.position.maxScrollExtent;
        final duration = GlassMotion.of(context, 220);
        if (duration == Duration.zero) {
          _scroll.jumpTo(end);
        } else {
          await _scroll.animateTo(
            end,
            duration: duration,
            curve: GlassMotion.curve,
          );
        }
        if (!mounted) return;
        // Let the lazy target mount. If the user interrupted the animation,
        // don't pull them back against their own scrolling gesture.
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || !_scroll.hasClients) return;
        if (duration != Duration.zero &&
            (_scroll.offset - end).abs() > 2 &&
            _nearby.currentContext == null)
          return;
      }
    } finally {
      _jumping = false;
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _scroll, _nearby, _jump);
}
