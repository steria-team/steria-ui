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

  @override
  Widget build(BuildContext context) {
    return BottomAppBar(
      shape: null,
      child: IconTheme(
        data: IconThemeData(color: Theme.of(context).colorScheme.onPrimary),
        child: Row(
          children: [
            const Spacer(),
            _ButtonAppBar(icon: Icons.search, text: 'Поиск'),
            const Spacer(),
            _ButtonAppBar(icon: Icons.favorite_border, text: 'Избранное'),
            const Spacer(),
            _ButtonAppBar(icon: Icons.settings, text: 'Настройки'),
            const Spacer(),
            // if (centerLocations.contains(fabLocation)) const Spacer(),
          ],
        ),
      ),
    );
  }
}


class _ButtonAppBar extends StatelessWidget {
  final IconData icon;
  final String text;

  const _ButtonAppBar({Key key, @required this.icon, @required this.text})
      : assert(icon != null),
        assert(text != null),
        super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
        // padding: EdgeInsets.only(bottom: 10),
        child: Column(
          children: [
            IconButton(
              tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
              icon: Icon(this.icon),
              onPressed: () {
                print('Menu button pressed');
              },
            ),
            Text(
              this.text,
              // style: TextStyle(fontSize: 4, color: Colors.black),
            )
          ],
        ));
  }
}
