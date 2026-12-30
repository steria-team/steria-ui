import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/onboarding/onboarding_cubit.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/bloc/theme/theme.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/main.dart';
import 'package:steriaf/ui/widgets/house_image.dart';

/// Starts the app the way a launch does.
Future<void> launch(WidgetTester tester, {double width = 390, bool firstLaunch = false, Uri? address}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final appearance = await AppearanceCubit.load();
  final account = await AccountCubit.load();
  final onboarding = firstLaunch
      ? await OnboardingCubit.load(address ?? Uri.parse('http://localhost/'))
      : OnboardingCubit(null, showOnLaunch: false);
  await account.start(Uri.parse('http://localhost/'));
  await tester.pumpWidget(
    MultiBlocProvider(
      key: UniqueKey(),
      providers: [
        BlocProvider(create: (_) => NavigatorBloc()),
        BlocProvider(create: (_) => ThemeBloc()),
        BlocProvider(create: (_) => HouseBloc()),
        BlocProvider.value(value: appearance),
        BlocProvider.value(value: onboarding),
        BlocProvider.value(value: account),
      ],
      child: SteriaApp(),
    ),
  );
  // Tests decode images only on request, and the loading indicators never stop
  // without them.
  final context = tester.element(find.byType(SteriaApp));
  await tester.runAsync(() async {
    for (final house in featuredHouses) {
      await precacheImage(houseImage(house.photo!), context);
    }
  });
  await tester.pumpAndSettle();
}
