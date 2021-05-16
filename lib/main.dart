import 'package:flutter/material.dart';

import 'package:bloc/bloc.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/ui/pages/home_page.dart';
import 'package:steriaf/ui/pages/settings_page.dart';
import 'package:steriaf/ui/pages/not_found_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/pages/pages.dart';

import 'package:url_strategy/url_strategy.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/bloc/theme/theme.dart';
import 'package:steriaf/bloc/house/house.dart';

void main() {
  setPathUrlStrategy();
  runApp(
    MultiBlocProvider(
        providers: [
          BlocProvider(
            create: (context) => NavigatorBloc(),
          ),
          BlocProvider(
            create: (context) => ThemeBloc(),
          ),
          BlocProvider(
            create: (context) => HouseBloc(),
          )
        ],
        child: SteriaApp()
    ),
  );
}

class SteriaApp extends StatelessWidget {

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: "Steria",
      theme: BlocProvider.of<ThemeBloc>(context).state.theme.themeData,
      home: HomePage(),
      initialRoute: pages.home,
      routes: {
        pages.home: (context) => HomePage(),
        pages.settings: (context) => SettingsPage(),
        pages.favorites: (context) => NotFoundPage(),
        pages.house: (context) => HousePage(houseData: BlocProvider.of<HouseBloc>(context).state.houseData),
      },
    );
  }
}
