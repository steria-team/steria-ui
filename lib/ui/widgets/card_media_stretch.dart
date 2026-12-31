import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// A detail route's direct top-edge pull, observed only by the visual media
/// layer. The panel, credit and controls are never scaled with the picture.
class CardMediaStretch extends InheritedWidget {
  const CardMediaStretch({super.key, required this.scale, required super.child});

  final ValueListenable<double> scale;

  static ValueListenable<double>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CardMediaStretch>()?.scale;

  @override
  bool updateShouldNotify(CardMediaStretch oldWidget) =>
      oldWidget.scale != scale;
}
