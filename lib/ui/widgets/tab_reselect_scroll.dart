import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'steria_motion.dart';

/// One scroll controller for the page; reselecting its visible tab scrolls
/// from the actual current position. A manual scroll can interrupt it.
class TabReselectScroll extends StatefulWidget {
  const TabReselectScroll({super.key, required this.destination, required this.builder});
  final int destination;
  final Widget Function(ScrollController) builder;
  @override
  State<TabReselectScroll> createState() => _TabReselectScrollState();
}
class _TabReselectScrollState extends State<TabReselectScroll> {
  final _scroll = ScrollController();
  StreamSubscription<int>? _subscription;
  @override
  void initState() {
    super.initState();
    _subscription = context.read<NavigatorBloc>().reselected.listen((destination) {
      if (mounted && destination == widget.destination) scrollTabToTop(context, _scroll);
    });
  }
  @override
  void dispose() { _subscription?.cancel(); _scroll.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => widget.builder(_scroll);
}

void scrollTabToTop(BuildContext context, ScrollController scroll) {
  if (!scroll.hasClients || scroll.positions.length != 1 ||
      ModalRoute.of(context)?.isCurrent == false || scroll.offset <= 0) return;
  final duration = SteriaMotion.movement(context, SteriaMotion.scrollToTop);
  if (duration == Duration.zero) {
    scroll.jumpTo(0);
  } else {
    unawaited(scroll.animateTo(0, duration: duration, curve: SteriaMotion.curve));
  }
}
