import 'package:flutter/material.dart';

abstract class Theme{
  String name;
  TextStyle textStyle;
  Color mainColor;
  Color secondColor;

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

}

Theme getThemeByType(ThemeType themeType){
  if (themeType == ThemeType.black){
    return ThemeBlack();
  }else{
    throw Exception('Theme not found');
  }
}
