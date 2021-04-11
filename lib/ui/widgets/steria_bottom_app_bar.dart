import 'package:flutter/material.dart';


class SteriaBottomAppBar extends StatelessWidget {
  const SteriaBottomAppBar({
    this.fabLocation,
    this.shape,
  });

  final FloatingActionButtonLocation fabLocation;
  final NotchedShape shape;

  static final centerLocations = <FloatingActionButtonLocation>[
    FloatingActionButtonLocation.centerDocked,
    FloatingActionButtonLocation.centerFloat,
  ];

  BottomNavigationBarItem getItem({IconData iconData, String label}){
    return BottomNavigationBarItem(
        icon: Icon(iconData),
        label: label
    );
  }

  @override
  Widget build(BuildContext context) {
    return BottomNavigationBar(
      selectedItemColor: Colors.white,
      backgroundColor: Colors.grey,
      // shape: this.shape,
      currentIndex: 0,
      items: [
        getItem(iconData: Icons.search, label: 'Поиск'),
        getItem(iconData: Icons.favorite_border, label: 'Избранное'),
        getItem(iconData: Icons.settings, label: 'Настройки'),
      ],
    );
  }
}
