import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/bloc/theme/theme.dart';
import 'package:steriaf/main.dart';

void main() {
  testWidgets('Home page renders search and navigation', (tester) async {
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => NavigatorBloc()),
          BlocProvider(create: (_) => ThemeBloc()),
          BlocProvider(create: (_) => HouseBloc()),
        ],
        child: SteriaApp(),
      ),
    );

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Воспользуйся строкой поиска'), findsOneWidget);
    expect(find.text('Избранное'), findsOneWidget);
    expect(find.text('Настройки'), findsOneWidget);
  });
}
