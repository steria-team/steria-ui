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
import 'dart:math' as math;
import 'package:steriaf/ui/widgets/initial_city_catalogue_loading.dart';
import 'package:steriaf/ui/widgets/shared_building_page.dart';

import 'glass_house_page.dart';

import 'package:steriaf/ui/version/update_banner.dart';
import 'package:steriaf/ui/widgets/motion_settings.dart';
import 'package:steriaf/ui/widgets/steria_motion.dart';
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

class _GlassShellState extends State<_GlassShell> {
  @override
  void initState() {
    super.initState();
    final nav = context.read<NavigatorBloc>();
    if (!context.read<CityCubit>().awaitingInitialCatalogue &&
        !context.read<CityCubit>().showControls &&
        nav.state == SteriaDestination.map) {
      nav.add(const NavigatorChangePageByIndex(SteriaDestination.search));
    }
  }

  static const _tabs = {
    SteriaDestination.search: GlassTab(
      CupertinoIcons.search,
      CupertinoIcons.search,
      'Поиск',
    ),
    SteriaDestination.map: GlassTab(
      CupertinoIcons.map,
      CupertinoIcons.map_fill,
      'Карта',
    ),
    SteriaDestination.settings: GlassTab(
      CupertinoIcons.gear,
      CupertinoIcons.gear_solid,
      'Настройки',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final city = context.watch<CityCubit>().state;
    final showMap = context.read<CityCubit>().showControls;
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
          return GlassBackground(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              resizeToAvoidBottomInset: false,
              body: CitySheetShell(
                tabBottom: math.max(MediaQuery.paddingOf(context).bottom, GlassTabBar.margin.bottom) + GlassTabBar.height,
                body: Stack(
                children: [
                  Positioned.fill(
                    child: Offstage(
                      offstage: destination == SteriaDestination.map && showMap,
                      child: _TabPage(
                        offset: tabs.indexOf(SteriaDestination.search) - index,
                        child: context.read<CityCubit>().awaitingInitialCatalogue
                            ? const InitialCityCatalogueLoading()
                            : const GlassHomePage(),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: _TabPage(
                      offset: tabs.indexOf(SteriaDestination.settings) - index,
                      child: const GlassSettingsPage(),
                    ),
                  ),
                  if (showMap && destination == SteriaDestination.map)
                    Positioned.fill(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0.0, end: 1.0),
                        duration: SteriaMotion.fade(context),
                        curve: Curves.easeOut,
                        builder: (_, opacity, child) =>
                            Opacity(opacity: opacity, child: child),
                        child: CityMapPage(
                          key: ValueKey('map-tab-${city.id}'),
                          city: city,
                          embedded: true,
                          onOpen: (house) async {
                            await GlassHousePage.open(context, house);
                          },
                        ),
                      ),
                    ),
                ],
                ),
                tabBar: SafeArea(
                      minimum: GlassTabBar.margin,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 380),
                        child: GlassTabBar(
                          tabs: [for (final tab in tabs) _tabs[tab]!],
                          index: index,
                          onChanged: (i) {
                            FocusManager.instance.primaryFocus?.unfocus();
                            final nav = context.read<NavigatorBloc>();
                            if (nav.state == tabs[i]) {
                              if (tabs[i] != SteriaDestination.map) nav.reselect(tabs[i]);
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

/// Keeps a tab alive and cross-fades it with a short slide when it changes.
class _TabPage extends StatelessWidget {
  const _TabPage({required this.offset, required this.child});

  /// 0 for the open tab, negative for the ones to its left.
  final int offset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final active = offset == 0;
    return IgnorePointer(
      ignoring: !active,
      child: ExcludeSemantics(
        excluding: !active,
        child: ExcludeFocus(
          excluding: !active,
          child: AnimatedOpacity(
            opacity: active ? 1 : 0,
            duration: SteriaMotion.fade(context, active ? SteriaMotion.transition : SteriaMotion.pressOut),
            curve: Curves.easeOut,
            child: AnimatedSlide(
              offset: MediaQuery.disableAnimationsOf(context)
                  ? Offset.zero
                  : Offset(0.04 * offset.sign, 0),
              duration: SteriaMotion.movement(context),
              curve: GlassMotion.curve,
              // Cache the stable page content while only its transform and
              // opacity layers change during tab navigation.
              child: RepaintBoundary(child: child),
            ),
          ),
        ),
      ),
    );
  }
}
