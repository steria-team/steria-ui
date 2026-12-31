import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';

class SteriaBottomAppBar extends StatelessWidget {
  final FloatingActionButtonLocation fabLocation;
  final NotchedShape shape;

  /// On the shell a tap switches the tab in place. The legacy detail pages
  /// keep their bar but return to the shell instead of stacking duplicate tabs.
  final bool inShell;

  const SteriaBottomAppBar({
    super.key,
    required this.fabLocation,
    required this.shape,
    this.inShell = false,
  });

  static const _items = {
    SteriaDestination.search: BottomNavigationBarItem(
      icon: Icon(Icons.search),
      label: 'Поиск',
    ),
    SteriaDestination.map: BottomNavigationBarItem(
      icon: Icon(Icons.map_outlined),
      activeIcon: Icon(Icons.map),
      label: 'Карта',
    ),
    SteriaDestination.settings: BottomNavigationBarItem(
      icon: Icon(Icons.settings),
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
          final nav = context.read<NavigatorBloc>();
          if (inShell && nav.state == destinations[index]) {
            if (destinations[index] != SteriaDestination.map) nav.reselect(destinations[index]);
          } else {
            nav.add(NavigatorChangePageByIndex(destinations[index]));
          }
          if (!inShell)
            Navigator.of(context).popUntil((route) => route.isFirst);
        },
        iconSize: 45,
        selectedItemColor: dark ? theme.colorScheme.primary : Colors.white,
        unselectedItemColor: dark ? theme.colorScheme.onSurfaceVariant : null,
        backgroundColor: dark ? theme.colorScheme.surfaceContainer : Colors.grey,
        currentIndex: destinations.indexOf(selected),
        items: [for (final destination in destinations) _items[destination]!],
      ),
    );
  }
}
