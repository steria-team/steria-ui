import 'package:steriaf/bloc/navigator/navigator.dart';

class Pages {
  String get home => '/home';
  String get settings => '/settings';
  String get map => '/map';
  String get favorites => '/favorites';
  String get error => '/fail';
  String get house => '/house';
}

var pages = Pages();

String pageNameByIndex(int index) {
  var page = pages.error;

  if (index == 0) {
    page = pages.home;
  } else if (index == 1) {
    page = pages.settings;
  } else if (index == SteriaDestination.map) {
    page = pages.map;
  }

  return page;
}

int? destinationByPageName(String route) => switch (route) {
  '/' || '/home' => SteriaDestination.search,
  '/settings' => SteriaDestination.settings,
  '/map' => SteriaDestination.map,
  _ => null,
};
