import 'package:flutter/material.dart';

import 'steria_tab_motion.dart';

/// A stable destination identity, independent of its current visual position.
class SteriaTabPage {
  const SteriaTabPage({
    required this.destination,
    required this.builder,
    this.maintainState = true,
  });

  final int destination;
  final Widget Function(BuildContext context, bool active) builder;
  final bool maintainState;
}

/// Pages and the bar read the very same fractional tab position. Content is
/// cached between ticks: only transforms and interaction gates change while
/// dragging. The map is mounted only when selected or actually in view.
class SteriaTabPages extends StatefulWidget {
  const SteriaTabPages({
    super.key,
    required this.controller,
    required this.pages,
  });

  final SteriaTabMotionController controller;
  final List<SteriaTabPage> pages;

  @override
  State<SteriaTabPages> createState() => _SteriaTabPagesState();
}

class _SteriaTabPagesState extends State<SteriaTabPages> {
  final _content = <int, ({bool active, Widget child})>{};

  @override
  void didUpdateWidget(covariant SteriaTabPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A shell rebuild may supply a new city or catalogue state. Keys preserve
    // the retained page State; animation frames never take this path.
    _content.clear();
  }

  Widget _page(SteriaTabPage page, bool active) {
    final cached = _content[page.destination];
    if (cached != null && cached.active == active) return cached.child;
    final child = RepaintBoundary(child: page.builder(context, active));
    _content[page.destination] = (active: active, child: child);
    return child;
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final motion = widget.controller;
        return Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < widget.pages.length; i++)
              _positionedPage(widget.pages[i], i, motion),
          ],
        );
      },
    ),
  );

  Widget _positionedPage(
    SteriaTabPage page,
    int index,
    SteriaTabMotionController motion,
  ) {
    final active = index == motion.selectedIndex;
    final offset = index - motion.value;
    final visible = offset.abs() < 1;
    final mounted = page.maintainState || active || visible;
    if (!mounted) _content.remove(page.destination);
    final interactive = active && motion.settled;
    return Positioned.fill(
      key: ValueKey('steria-tab-page-${page.destination}'),
      child: Offstage(
        offstage: !visible,
        child: FractionalTranslation(
          key: ValueKey('steria-tab-page-transform-${page.destination}'),
          translation: Offset(offset, 0),
          child: IgnorePointer(
            ignoring: !interactive,
            child: ExcludeSemantics(
              excluding: !interactive,
              child: ExcludeFocus(
                excluding: !interactive,
                child: TickerMode(
                  enabled: interactive,
                  child: mounted
                      ? _page(page, active)
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
