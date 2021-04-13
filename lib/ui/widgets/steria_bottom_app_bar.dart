import 'package:flutter/material.dart';

class SteriaBottomAppBar extends StatefulWidget {

  final FloatingActionButtonLocation fabLocation;
  final NotchedShape shape;

  const SteriaBottomAppBar({Key key,
    this.fabLocation,
    this.shape,
  });


  @override
  _SteriaBottomAppBarState createState() => _SteriaBottomAppBarState();
}


class _SteriaBottomAppBarState extends State<SteriaBottomAppBar> {
  static final centerLocations = <FloatingActionButtonLocation>[
    FloatingActionButtonLocation.centerDocked,
    FloatingActionButtonLocation.centerFloat,
  ];

  int _selectedIndex = 0;

  BottomNavigationBarItem getItem({IconData iconData, String label}){
    return BottomNavigationBarItem(
        icon: Icon(iconData),
        label: label
    );
  }
  void _onItemTapped(int index){
    setState(() {
      _selectedIndex = index;
    });
  }
  @override
  Widget build(BuildContext context) {
    return Container(
      child: SizedBox(
        height: 100,
        child: BottomNavigationBar(
          onTap: _onItemTapped,
          iconSize: 45,
          selectedItemColor: Colors.white,
          backgroundColor: Colors.grey,
          // shape: this.shape,
          currentIndex: _selectedIndex,
          items: [
            getItem(iconData: Icons.search, label: 'Поиск'),
            getItem(iconData: Icons.favorite_border, label: 'Избранное'),
            getItem(iconData: Icons.settings, label: 'Настройки'),
          ],
        ),
      ),
    );
  }
}

//
// class SteriaBottomAppBar extends StatefulWidget {
//
//
//
//
//
//
//   @override
//   Widget build(BuildContext context) {
//     return
//   }
//
//   @override
//   State<StatefulWidget> createState() {
//     // TODO: implement createState
//     throw UnimplementedError();
//   }
// }
