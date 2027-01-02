import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/widgets/map_home.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/pages/home_page.dart';
import 'package:steriaf/ui/pages/settings_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/city_sheet_shell.dart';
import 'package:steriaf/ui/widgets/initial_city_catalogue_loading.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';
import 'package:steriaf/ui/widgets/steria_motion.dart';
import 'package:steriaf/ui/widgets/steria_tab_motion.dart';
import 'package:steriaf/ui/widgets/steria_tab_pages.dart';

/// A single root route for the classic design. Detail routes are pushed onto
/// that navigator and returning never rebuilds another copy of the tabs.
class ClassicShell extends StatefulWidget {
  const ClassicShell({super.key, required this.initialDestination});
  final int initialDestination;

  @override
  State<ClassicShell> createState() => _ClassicShellState();
}

class _ClassicShellState extends State<ClassicShell>
    with SingleTickerProviderStateMixin {
  late final SteriaTabMotionController _tabsMotion;

  @override
  void initState() {
    super.initState();
    final city = context.read<CityCubit>();
    final nav = context.read<NavigatorBloc>();
    final destination = SteriaDestination.visible(
      widget.initialDestination,
      city.showControls,
    );
    final tabs = SteriaDestination.tabs(city.showControls);
    _tabsMotion = SteriaTabMotionController(
      vsync: this,
      count: tabs.length,
      index: tabs.indexOf(destination),
    );
    if (!city.awaitingInitialCatalogue && nav.state != destination)
      nav.add(NavigatorChangePageByIndex(destination));
  }

  @override
  void dispose() {
    _tabsMotion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final city = context.watch<CityCubit>().state;
    final showMap = context.read<CityCubit>().showControls;
    final home = context.select((AppearanceCubit? a) => a?.state.mapHome ?? false);
    if (home && showMap) {
      return MapHome(city: city, onOpen: (house) => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => HousePage(houseData: house)),
      ));
    }
    final destination = SteriaDestination.visible(
      context.watch<NavigatorBloc>().state,
      showMap,
    );
    final tabs = SteriaDestination.tabs(showMap);
    _tabsMotion.sync(
      index: tabs.indexOf(destination),
      count: tabs.length,
      reduced: SteriaMotion.reduced(context),
    );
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
      child: Scaffold(
        body: CitySheetShell(
          tabBottom: 100,
          body: Padding(
            padding: const EdgeInsets.only(bottom: 100),
            child: SteriaTabPages(
              controller: _tabsMotion,
              pages: [
                SteriaTabPage(
                  destination: SteriaDestination.search,
                  builder: (context, _) =>
                      context.read<CityCubit>().awaitingInitialCatalogue
                      ? const InitialCityCatalogueLoading()
                      : HomePage(showBottomBar: false),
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
                      onOpen: (house) async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                HousePage(houseData: house, allowEntry: true),
                          ),
                        );
                      },
                    ),
                  ),
                SteriaTabPage(
                  destination: SteriaDestination.settings,
                  builder: (_, _) => SettingsPage(showBottomBar: false),
                ),
              ],
            ),
          ),
          tabBar: SteriaBottomAppBar(
            controller: _tabsMotion,
            fabLocation: FloatingActionButtonLocation.miniCenterFloat,
            shape: CircularNotchedRectangle(),
            inShell: true,
          ),
        ),
      ),
    );
  }
}
