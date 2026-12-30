import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/bloc/theme/theme.dart';
import 'package:steriaf/main.dart';

/// Starts the app the way a launch does.
Future<void> launch(WidgetTester tester, {double width = 390}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final appearance = await AppearanceCubit.load();
  await tester.pumpWidget(
    MultiBlocProvider(
      key: UniqueKey(),
      providers: [
        BlocProvider(create: (_) => NavigatorBloc()),
        BlocProvider(create: (_) => ThemeBloc()),
        BlocProvider(create: (_) => HouseBloc()),
        BlocProvider.value(value: appearance),
      ],
      child: SteriaApp(),
    ),
  );
  await tester.pumpAndSettle();
}
