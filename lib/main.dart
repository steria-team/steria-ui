import 'package:flutter/material.dart';

import 'package:steriaf/ui/pages/home_page.dart';

void main() {
  runApp(
      SteriaApp(),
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
      initialRoute: '/home-page',
      routes: {
        '/home-page': (context) => HomePage(),
        // '/houseInfo': (context) => MainPage(),
      },
    );
  }
}
