import 'package:flutter/widgets.dart';

class MapGeoScope extends InheritedWidget {
  const MapGeoScope({
    super.key,
    required this.detectCity,
    required super.child,
  });

  final VoidCallback detectCity;

  static MapGeoScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MapGeoScope>();

  @override
  bool updateShouldNotify(MapGeoScope oldWidget) =>
      oldWidget.detectCity != detectCity;
}
