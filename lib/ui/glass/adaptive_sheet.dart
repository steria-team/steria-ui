import 'package:flutter/material.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';

/// All ordinary sheets retain their existing typed route result and body.
/// The shared frame supplies the single-height modal interaction in both
/// designs: a handle without a cross and top-bound nested scroll drag.
Future<T?> showSteriaSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showSteriaModalSheet<T>(context: context, builder: builder);
