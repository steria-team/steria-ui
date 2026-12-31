import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/ui/pages/classic_shell.dart';
import 'package:steriaf/ui/pages/not_found_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/pages/pages.dart';

import 'package:steriaf/ui/glass/glass_app.dart';
import 'package:steriaf/ui/widgets/motion_settings.dart';
import 'package:steriaf/ui/version/update_banner.dart';
import 'package:steriaf/ui/version/release_sheet.dart';
import 'package:steriaf/ui/onboarding/onboarding.dart';
import 'package:steriaf/bloc/onboarding/onboarding_cubit.dart';
import 'package:steriaf/bloc/release/release_cubit.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/bloc/theme/theme.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/city/city_identity.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Read before the first frame, so that the other design does not flash.
  final appearance = await AppearanceCubit.load();
  final account = await AccountCubit.load();
  final release = await ReleaseCubit.load(Uri.base);
  final onboarding = await OnboardingCubit.load(Uri.base);
  // An unfinished first-launch tour takes precedence over release notes.
  if (onboarding.state) await release.dismiss();
  final cities = await CityCubit.load();
  final houses = HouseBloc();
  final navigator = NavigatorBloc(
    initialDestination:
        destinationByPageName(
          WidgetsBinding.instance.platformDispatcher.defaultRouteName,
        ) ??
        SteriaDestination.search,
  );
  runApp(
    MultiBlocProvider(
      providers: [
        BlocProvider.value(value: appearance),
        BlocProvider.value(value: onboarding),
        BlocProvider.value(value: release),
        BlocProvider.value(value: navigator),
        BlocProvider(create: (context) => ThemeBloc()),
        BlocProvider.value(value: houses),
        BlocProvider.value(value: cities),
        BlocProvider.value(value: account),
      ],
      child: SteriaApp(),
    ),
  );
  // Back from the sign-in, the visitor sees the house they left.
  if (cities.enabled) unawaited(cities.refresh());
  final house = await account.start(Uri.base);
  if (house != null) {
    // The root listeners must already be mounted before a local feature event.
    await WidgetsBinding.instance.endOfFrame;
    // The search listeners should ignore stale searches when a user changes
    // tabs, but an explicit auth return is a new navigation intent.
    if (navigator.state != SteriaDestination.search) {
      final ready = navigator.stream.firstWhere(
        (value) => value == SteriaDestination.search,
      );
      navigator.add(const NavigatorChangePageByIndex(SteriaDestination.search));
      await ready;
    }
    final target = Uri.tryParse(house);
    if (target?.scheme == 'steria-feature') {
      final event = await restoreFeatureSignInTarget(cities, target!);
      if (event != null) houses.add(event);
    } else {
      houses.add(SearchHouseEvent(house));
    }
  }
}

/// OAuth return uses a city-and-feature identity, never a legacy address lookup.
Future<OpenFeatureEvent?> restoreFeatureSignInTarget(
  CityCubit cities,
  Uri target,
) async {
  if (!cities.enabled ||
      target.scheme != 'steria-feature' ||
      !CityIdentity.featureCities.contains(target.host) ||
      target.userInfo.isNotEmpty ||
      target.hasPort ||
      target.hasQuery ||
      target.hasFragment ||
      target.pathSegments.length != 1 ||
      !CityIdentity.isExactFeature(target.host, target.pathSegments.single))
    return null;
  final catalog = await cities.refresh();
  final city = catalog.where((value) => value.id == target.host).firstOrNull;
  if (city == null || !cities.enabled) return null;
  await cities.choose(city);
  if (cities.state.id != city.id) return null;
  return OpenFeatureEvent(
    city: city.id,
    id: target.pathSegments.single,
    name: 'Здание',
    address: '',
  );
}

/// Shows the design chosen in the settings.
class SteriaApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final design = context.select(
      (AppearanceCubit cubit) => cubit.state.design,
    );
    return MotionScope(
      child: Builder(
        builder: (context) => GlobalAppUpdate(
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 300),
            child: design == AppDesign.glass ? const GlassApp() : ClassicApp(),
          ),
        ),
      ),
    );
  }
}

/// The interface from before version 2.0.
class ClassicApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: "Steria",
      builder: (context, child) => MotionScope(
        child: AppUpdateBanner(
          child: OnboardingGate(child: ReleaseGate(child: child!)),
        ),
      ),
      theme: BlocProvider.of<ThemeBloc>(context).state.theme.themeData,
      // After a switch of design the same section stays open.
      initialRoute: pageNameByIndex(context.read<NavigatorBloc>().state),
      onGenerateInitialRoutes: (route) => [
        MaterialPageRoute(
          settings: RouteSettings(name: route),
          builder: (_) => ClassicShell(
            initialDestination:
                destinationByPageName(route) ?? SteriaDestination.search,
          ),
        ),
      ],
      routes: {
        pages.home: (context) =>
            const ClassicShell(initialDestination: SteriaDestination.search),
        pages.settings: (context) =>
            const ClassicShell(initialDestination: SteriaDestination.settings),
        pages.map: (context) =>
            const ClassicShell(initialDestination: SteriaDestination.map),
        pages.favorites: (context) => NotFoundPage(),
        pages.house: (context) => HousePage(
          houseData:
              BlocProvider.of<HouseBloc>(context).state.houseData ??
              HouseData(name: '-', address: '-'),
        ),
      },
    );
  }
}
