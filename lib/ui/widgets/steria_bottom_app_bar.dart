import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';

import 'steria_tab_icon.dart';
import 'steria_tab_motion.dart';

class SteriaBottomAppBar extends StatefulWidget {
  final FloatingActionButtonLocation fabLocation;
  final NotchedShape shape;

  /// On the shell a tap switches the tab in place. The legacy detail pages
  /// keep their bar but return to the shell instead of stacking duplicate tabs.
  final bool inShell;
  final SteriaTabMotionController? controller;

  const SteriaBottomAppBar({
    super.key,
    required this.fabLocation,
    required this.shape,
    this.inShell = false,
    this.controller,
  });

  @override
  State<SteriaBottomAppBar> createState() => _SteriaBottomAppBarState();
}

class _SteriaBottomAppBarState extends State<SteriaBottomAppBar> {
  int _replay = 0;
  static const _items = {
    SteriaDestination.search: (kind: SteriaTabIconKind.search, label: 'Поиск'),
    SteriaDestination.map: (kind: SteriaTabIconKind.map, label: 'Карта'),
    SteriaDestination.settings: (
      kind: SteriaTabIconKind.settings,
      label: 'Настройки',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final city = context.watch<CityCubit>();
    final destinations = SteriaDestination.tabs(city.showControls);
    final selected = SteriaDestination.visible(
      context.watch<NavigatorBloc>().state,
      city.showControls,
    );
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return SizedBox(
      height: 100,
      child: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        onTap: (index) {
          FocusManager.instance.primaryFocus?.unfocus();
          if (destinations[index] == selected) setState(() => _replay++);
          widget.controller?.select(index);
          final nav = context.read<NavigatorBloc>();
          if (widget.inShell && nav.state == destinations[index]) {
            if (destinations[index] != SteriaDestination.map)
              nav.reselect(destinations[index]);
          } else {
            nav.add(NavigatorChangePageByIndex(destinations[index]));
          }
          if (!widget.inShell)
            Navigator.of(context).popUntil((route) => route.isFirst);
        },
        iconSize: 45,
        selectedItemColor: dark ? theme.colorScheme.primary : Colors.white,
        unselectedItemColor: dark ? theme.colorScheme.onSurfaceVariant : null,
        backgroundColor: dark
            ? theme.colorScheme.surfaceContainer
            : Colors.grey,
        currentIndex: destinations.indexOf(selected),
        items: [
          for (final destination in destinations)
            BottomNavigationBarItem(
              icon: _ClassicTabIcon(
                kind: _items[destination]!.kind,
                selected: selected == destination,
                replay: selected == destination ? _replay : 0,
              ),
              label: _items[destination]!.label,
            ),
        ],
      ),
    );
  }
}

/// Inherit BottomNavigationBar's existing animated palette and sizing.
class _ClassicTabIcon extends StatelessWidget {
  const _ClassicTabIcon({
    required this.kind,
    required this.selected,
    required this.replay,
  });
  final SteriaTabIconKind kind;
  final bool selected;
  final int replay;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return SteriaTabIcon(
      kind: kind,
      selected: selected,
      color: theme.color ?? Theme.of(context).colorScheme.onSurface,
      size: theme.size ?? 45,
      replayToken: replay,
    );
  }
}
