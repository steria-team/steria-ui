import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/pages/home_page.dart';
import 'package:steriaf/ui/pages/settings_page.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/city_sheet_shell.dart';
import 'package:steriaf/ui/widgets/initial_city_catalogue_loading.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';

/// A single root route for the classic design. Detail routes are pushed onto
/// that navigator and returning never rebuilds another copy of the tabs.
class ClassicShell extends StatefulWidget {
  const ClassicShell({super.key, required this.initialDestination});
  final int initialDestination;

  @override
  State<ClassicShell> createState() => _ClassicShellState();
}

class _ClassicShellState extends State<ClassicShell> {
  @override
  void initState() {
    super.initState();
    final city = context.read<CityCubit>();
    final nav = context.read<NavigatorBloc>();
    final destination = SteriaDestination.visible(
      widget.initialDestination,
      city.showControls,
    );
    if (!city.awaitingInitialCatalogue && nav.state != destination)
      nav.add(NavigatorChangePageByIndex(destination));
  }

  @override
  Widget build(BuildContext context) {
    final city = context.watch<CityCubit>().state;
    final showMap = context.read<CityCubit>().showControls;
    final destination = SteriaDestination.visible(
      context.watch<NavigatorBloc>().state,
      showMap,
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
          body: Padding(padding: const EdgeInsets.only(bottom: 100), child: IndexedStack(
          index: destination,
          children: [
            ExcludeFocus(
              excluding: destination != SteriaDestination.search,
              child: context.read<CityCubit>().awaitingInitialCatalogue
                  ? const InitialCityCatalogueLoading()
                  : HomePage(showBottomBar: false),
            ),
            ExcludeFocus(
              excluding: destination != SteriaDestination.settings,
              child: SettingsPage(showBottomBar: false),
            ),
            if (destination == SteriaDestination.map)
              CityMapPage(
                key: ValueKey('map-tab-${city.id}'),
                city: city,
                embedded: true,
                onOpen: (house) async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => HousePage(houseData: house, allowEntry: true),
                    ),
                  );
                },
              )
            else
              const SizedBox.shrink(),
          ],
        )),
        tabBar: const SteriaBottomAppBar(
          fabLocation: FloatingActionButtonLocation.miniCenterFloat,
          shape: CircularNotchedRectangle(),
          inShell: true,
        ),
        ),
      ),
    );
  }
}
