import 'package:flutter/material.dart';

abstract class Theme{
  String name;
  TextStyle textStyle;
  Color mainColor;
  Color secondColor;
  ThemeData themeData;

}

enum ThemeType{
  black,
  white
}

class ThemeBlack extends Theme{
  final String name = 'Black';
  final TextStyle textStyle = TextStyle();
  final Color mainColor = Colors.white70;
  final Color secondColor = Colors.grey;
  final ThemeData themeData = ThemeData(
    primaryColor: Colors.lightBlue,
    backgroundColor: Colors.grey,
    textTheme: TextTheme(headline6: TextStyle(color: Colors.red)),
    visualDensity: VisualDensity.adaptivePlatformDensity,
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
          primary: Colors.purple,
        backgroundColor: Colors.blue,
      ),
    ),
  );

}

Theme getThemeByType(ThemeType themeType){
  if (themeType == ThemeType.black){
    return ThemeBlack();
  }else{
    throw Exception('Theme not found');
  }
}
