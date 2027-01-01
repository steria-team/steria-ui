import 'package:flutter/material.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';
import 'package:steriaf/ui/widgets/building_sheet_navigation.dart';

/// All ordinary sheets retain their existing typed route result and body.
/// The shared frame supplies the single-height modal interaction in both
/// designs: a handle without a cross and top-bound nested scroll drag.
Future<T?> showSteriaSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  String stepTitle = 'Подробнее',
  bool stepHasHeading=false,
}) {
  final internal = BuildingSheetNavigationScope.maybeOf(context);
  if (internal != null) return internal.step<T>(context,builder,title:stepTitle,showTitle:!stepHasHeading);
  return showSteriaModalSheet<T>(context: context, builder: builder);
}
