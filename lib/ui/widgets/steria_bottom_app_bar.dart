import 'package:flutter/material.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/pages/pages.dart';

class SteriaBottomAppBar extends StatefulWidget {
  final FloatingActionButtonLocation fabLocation;
  final NotchedShape shape;

  const SteriaBottomAppBar({
    Key? key,
    required this.fabLocation,
    required this.shape,
  }) : super(key: key);

  @override
  _SteriaBottomAppBarState createState() => _SteriaBottomAppBarState();
}

class _SteriaBottomAppBarState extends State<SteriaBottomAppBar> {
  static final centerLocations = <FloatingActionButtonLocation>[
    FloatingActionButtonLocation.centerDocked,
    FloatingActionButtonLocation.centerFloat,
  ];

  BottomNavigationBarItem getItem({required IconData iconData, required String label}) {
    return BottomNavigationBarItem(
      icon: Icon(iconData),
      label: label,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      child: SizedBox(
        height: 100,
        child: BlocBuilder<NavigatorBloc, int>(
          builder: (context, state) {
            return BottomNavigationBar(
              onTap: (int index) {
                var navigatorBloc = BlocProvider.of<NavigatorBloc>(context);
                navigatorBloc.add(NavigatorChangePageByIndex(index));
                Navigator.pushNamed(context, pageNameByIndex(index));
              },
              iconSize: 45,
              selectedItemColor: Colors.white,
              backgroundColor: Colors.grey,
              currentIndex: state,
              items: [
                getItem(iconData: Icons.search, label: 'Поиск'),
                getItem(iconData: Icons.favorite_border, label: 'Избранное'),
                getItem(iconData: Icons.settings, label: 'Настройки'),
              ],
            );
          },
        ),
      ),
    );
  }
}
