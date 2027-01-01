import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/ui/pages/classic_shell.dart';
import 'package:steriaf/ui/pages/not_found_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/pages/pages.dart';
import 'package:steriaf/ui/widgets/shared_building_page.dart';

import 'package:steriaf/ui/glass/glass_app.dart';
import 'package:steriaf/ui/widgets/motion_settings.dart';
import 'package:steriaf/ui/widgets/steria_motion.dart';
import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:steriaf/ui/version/update_banner.dart';
import 'package:steriaf/ui/version/release_sheet.dart';
import 'package:steriaf/ui/onboarding/onboarding.dart';
import 'package:steriaf/bloc/onboarding/onboarding_cubit.dart';
import 'package:steriaf/bloc/release/release_cubit.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/api/owner_http.dart';
import 'package:steriaf/ui/account/owner_access_gate.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/bloc/theme/theme.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/city/city_identity.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(await prepareSteriaApp(Uri.base));
}

/// Shared production bootstrap; no protected widget mounts before the gate.
Future<Widget> prepareSteriaApp(Uri address) async {
  // Read before the first frame, so that the other design does not flash.
  final appearance = await AppearanceCubit.load();
  final account = await AccountCubit.load();
  final release = await ReleaseCubit.load(address);
  final onboarding = await OnboardingCubit.load(address);
  // An unfinished first-launch tour takes precedence over release notes,
  // but neither tour nor release content mounts until owner verification.
  if (onboarding.state) await release.dismiss();
  final transport = OwnerAccessTransport(
    origin: Uri.parse(HouseRepository.baseUrl),
    currentSession: () => account.state.session,
    onDenied: () {
      if (account.state.signedIn) {
        unawaited(account.expired());
      } else {
        account.invalidatePublicAccess();
      }
    },
  );
  OwnerAccessTransport.active = transport;
  return MultiBlocProvider(
      providers: [
        BlocProvider.value(value: appearance),
        BlocProvider.value(value: onboarding),
        BlocProvider.value(value: release),
        BlocProvider(create: (_) => ThemeBloc()),
        BlocProvider.value(value: account),
      ],
      child: OwnerAccessGate(
        address: address,
        transport: transport,
        app: (shared) => SteriaApp(shared: shared),
      ),
  );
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
    allowEntry: false,
  );
}

/// Shows the design chosen in the settings.
class SteriaApp extends StatelessWidget {
  const SteriaApp({super.key, this.shared});
  final SharedBuildingLaunch? shared;
  @override
  Widget build(BuildContext context) {
    final design = context.select(
      (AppearanceCubit cubit) => cubit.state.design,
    );
    return MotionScope(
      child: Builder(
        builder: (context) => GlobalAppUpdate(
          child: AnimatedSwitcher(
            duration: SteriaMotion.movement(context),
            child: design == AppDesign.glass
                ? GlassApp(shared: shared)
                : ClassicApp(shared: shared),
          ),
        ),
      ),
    );
  }
}

/// The interface from before version 2.0.
class ClassicApp extends StatelessWidget {
  const ClassicApp({super.key, this.shared});
  final SharedBuildingLaunch? shared;
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: "Steria",
      builder: (context, child) => MotionScope(
        child: AppUpdateBanner(
          child: publicGuest ? child! : OnboardingGate(child: ReleaseGate(child: child!)),
        ),
      ),
      theme: withClassicResponse(context.watch<ThemeBloc>().state.theme.themeData),
      darkTheme: withClassicResponse(classicDarkThemeData()),
      themeMode: context.select(
        (AppearanceCubit cubit) => cubit.state.themeMode,
      ),
      themeAnimationDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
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
        if (shared?.claim() == true)
          MaterialPageRoute(
            settings: const RouteSettings(name: '/shared-building'),
            builder: (_) => SharedBuildingPage(
              launch: shared!,
              card: (house) => HousePage(houseData: house),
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
          allowEntry: context.read<HouseBloc>().state is SetHouseState &&
              (context.read<HouseBloc>().state as SetHouseState).allowEntry,
          houseData:
              BlocProvider.of<HouseBloc>(context).state.houseData ??
              HouseData(name: '-', address: '-'),
        ),
      },
    );
  }
}
