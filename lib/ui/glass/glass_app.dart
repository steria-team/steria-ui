import 'package:steriaf/api/owner_http.dart' show publicGuest;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/city_sheet_shell.dart';
import 'package:steriaf/ui/widgets/map_home.dart';

import 'dart:math' as math;

import 'package:steriaf/ui/widgets/initial_city_catalogue_loading.dart';
import 'package:steriaf/ui/widgets/shared_building_page.dart';

import 'glass_house_page.dart';

import 'package:steriaf/ui/version/update_banner.dart';
import 'package:steriaf/ui/widgets/motion_settings.dart';
import 'package:steriaf/ui/widgets/steria_motion.dart';
import 'package:steriaf/ui/widgets/steria_tab_icon.dart';
import 'package:steriaf/ui/widgets/steria_tab_motion.dart';
import 'package:steriaf/ui/widgets/steria_tab_pages.dart';
import 'package:steriaf/ui/version/release_sheet.dart';
import 'package:steriaf/ui/onboarding/onboarding.dart';

import 'glass_home_page.dart';
import 'glass_settings_page.dart';
import 'glass_tab_bar.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';

/// The iOS 27 style interface.
class GlassApp extends StatelessWidget {
  const GlassApp({super.key, this.shared});
  final SharedBuildingLaunch? shared;

  static Route<void> _shell() => CupertinoPageRoute(
    settings: const RouteSettings(name: '/'),
    builder: (_) => const _GlassShell(),
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Steria',
      theme: glassThemeData(Brightness.light),
      darkTheme: glassThemeData(Brightness.dark),
      themeMode: context.select(
        (AppearanceCubit cubit) => cubit.state.themeMode,
      ),
      themeAnimationDuration: SteriaMotion.movement(context),
      themeAnimationCurve: GlassMotion.curve,
      // The classic design leaves addresses such as #/settings in the browser;
      // here every one of them opens the shell.
      onGenerateRoute: (_) => _shell(),
      onGenerateInitialRoutes: (_) => [
        _shell(),
        if (shared?.claim() == true)
          CupertinoPageRoute<void>(
            settings: const RouteSettings(name: '/shared-building'),
            builder: (_) => SharedBuildingPage(
              launch: shared!,
              card: (house) => GlassHousePage(house: house),
            ),
          ),
      ],
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Theme.of(context).brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        child: MotionScope(
          child: AppUpdateBanner(
            child: publicGuest ? child! : OnboardingGate(child: ReleaseGate(child: child!)),
          ),
        ),
      ),
    );
  }
}

class _GlassShell extends StatefulWidget {
  const _GlassShell();

  @override
  State<_GlassShell> createState() => _GlassShellState();
}

class _GlassShellState extends State<_GlassShell>
    with SingleTickerProviderStateMixin {
  late final SteriaTabMotionController _tabsMotion;

  @override
  void initState() {
    super.initState();
    final nav = context.read<NavigatorBloc>();
    final showMap = context.read<CityCubit>().showControls;
    final tabs = SteriaDestination.tabs(showMap);
    _tabsMotion = SteriaTabMotionController(
      vsync: this,
      count: tabs.length,
      index: tabs.indexOf(SteriaDestination.visible(nav.state, showMap)),
    );
    if (!context.read<CityCubit>().awaitingInitialCatalogue &&
        !context.read<CityCubit>().showControls &&
        nav.state == SteriaDestination.map) {
      nav.add(const NavigatorChangePageByIndex(SteriaDestination.search));
    }
  }

  @override
  void dispose() {
    _tabsMotion.dispose();
    super.dispose();
  }

  static const _tabs = {
    SteriaDestination.search: GlassTab(
      CupertinoIcons.search,
      CupertinoIcons.search,
      'Поиск',
      iconKind: SteriaTabIconKind.search,
    ),
    SteriaDestination.map: GlassTab(
      CupertinoIcons.map,
      CupertinoIcons.map_fill,
      'Карта',
      iconKind: SteriaTabIconKind.map,
    ),
    SteriaDestination.settings: GlassTab(
      CupertinoIcons.gear,
      CupertinoIcons.gear_solid,
      'Настройки',
      iconKind: SteriaTabIconKind.settings,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final city = context.watch<CityCubit>().state;
    final showMap = context.read<CityCubit>().showControls;
    final home = context.select((AppearanceCubit a) => a.state.mapHome);
    if (home && showMap) {
      return MapHome(city: city, onOpen: (house) => GlassHousePage.open(
        context, house, allowEntry: false,
      ));
    }
    final tabs = SteriaDestination.tabs(showMap);
    return BlocListener<CityCubit, City>(
      listener: (context, _) {
        if (!context.read<CityCubit>().awaitingInitialCatalogue &&
            !context.read<CityCubit>().showControls &&
            context.read<NavigatorBloc>().state == SteriaDestination.map) {
          context.read<NavigatorBloc>().add(
            const NavigatorChangePageByIndex(SteriaDestination.search),
          );
        }
      },
      child: BlocBuilder<NavigatorBloc, int>(
        builder: (context, destination) {
          final index = tabs.indexOf(
            SteriaDestination.visible(destination, showMap),
          );
          _tabsMotion.sync(
            index: index,
            count: tabs.length,
            reduced: SteriaMotion.reduced(context),
          );
          return GlassBackground(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              resizeToAvoidBottomInset: false,
              body: CitySheetShell(
                tabBottom:
                    math.max(
                      MediaQuery.paddingOf(context).bottom,
                      GlassTabBar.margin.bottom,
                    ) +
                    GlassTabBar.height,
                body: SteriaTabPages(
                  controller: _tabsMotion,
                  pages: [
                    SteriaTabPage(
                      destination: SteriaDestination.search,
                      builder: (context, _) =>
                          context.read<CityCubit>().awaitingInitialCatalogue
                          ? const InitialCityCatalogueLoading()
                          : const GlassHomePage(),
                    ),
                    if (showMap)
                      SteriaTabPage(
                        destination: SteriaDestination.map,
                        maintainState: false,
                        builder: (_, active) => CityMapPage(
                          key: ValueKey('map-tab-${city.id}'),
                          city: city,
                          embedded: true,
                          active: active,
                          onOpen: (house) async =>
                              GlassHousePage.open(context, house),
                        ),
                      ),
                    SteriaTabPage(
                      destination: SteriaDestination.settings,
                      builder: (_, _) => const GlassSettingsPage(),
                    ),
                  ],
                ),
                tabBar: SafeArea(
                  minimum: GlassTabBar.margin,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: GlassTabBar(
                      controller: _tabsMotion,
                      tabs: [for (final tab in tabs) _tabs[tab]!],
                      index: index,
                      onChanged: (i) {
                        FocusManager.instance.primaryFocus?.unfocus();
                        final nav = context.read<NavigatorBloc>();
                        if (nav.state == tabs[i]) {
                          if (tabs[i] != SteriaDestination.map)
                            nav.reselect(tabs[i]);
                        } else {
                          nav.add(NavigatorChangePageByIndex(tabs[i]));
                        }
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
