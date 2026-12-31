import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

class CardMediaStretch extends InheritedWidget {
  const CardMediaStretch({super.key,required this.scale,required super.child});
  final ValueListenable<double> scale;
  static ValueListenable<double>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CardMediaStretch>()?.scale;
  @override
  bool updateShouldNotify(CardMediaStretch oldWidget)=>oldWidget.scale!=scale;
}
