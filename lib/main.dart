import 'package:flutter/material.dart';

import 'package:bloc/bloc.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/ui/pages/home_page.dart';
import 'package:steriaf/ui/pages/settings_page.dart';
import 'package:steriaf/ui/pages/not_found_page.dart';
import 'package:steriaf/ui/pages/pages.dart';

import 'package:url_strategy/url_strategy.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';

void main() {
  setPathUrlStrategy();
  runApp(
      BlocProvider(
          create: (context) => NavigatorBloc(),
          child: SteriaApp()
      ),
  );
}

class SteriaApp extends StatelessWidget {

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: "Steria",
      theme: ThemeData(
        primarySwatch: Colors.grey,
        textTheme: TextTheme(headline6: TextStyle(color: Colors.red)),
        visualDensity: VisualDensity.adaptivePlatformDensity,
      ),
      home: HomePage(),
      initialRoute: pages.home,
      routes: {
        pages.home: (context) => HomePage(),
        pages.settings: (context) => NotFoundPage(),
        pages.favorites: (context) => NotFoundPage()
      },
    );
  }
}
