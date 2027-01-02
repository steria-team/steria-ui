import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/geo_location.dart';

import 'city_map_page.dart';
import 'city_sheet_shell.dart';
import 'map_geo_controller.dart';

/// The tab destination remains untouched so disabling the experiment
/// restores the previous design and destination.
class MapHome extends StatefulWidget {
  const MapHome({super.key, required this.city, required this.onOpen});

  final City city;
  final ValueChanged<HouseData> onOpen;

  @override
  State<MapHome> createState() => _MapHomeState();
}

class _MapHomeState extends State<MapHome> {
  late final _geo = MapGeoController(context.read<CityCubit>(), (city) {
    context.read<HouseBloc>().add(const ResetHouseSearch());
    context.read<CityCubit>().choose(city);
  }, locate: context.read<Future<GeoFix> Function()?>() ?? locateOnce);

  @override
  void dispose() {
    _geo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final city = widget.city;
    final onOpen = widget.onOpen;
    _geo.syncCity(city.id);
    // The local search handles its own results. Keep the existing signed-in
    // launch path, which can also deliver a building through the root bloc.
    return BlocListener<HouseBloc, HouseState>(
      listenWhen: (_, state) => state is SetHouseState && !state.allowEntry,
      listener: (context, state) {
        final house = state.houseData;
        if (house != null &&
            house.cityId == city.id &&
            ModalRoute.of(context)?.isCurrent == true) {
          onOpen(house);
        }
      },
      child: CitySheetShell(
        onDetectCity: _geo.start,
        mapHome: true,
        tabBottom: MediaQuery.paddingOf(context).bottom,
        tabBar: const SizedBox.shrink(),
        body: CityMapPage(
          geo: _geo,
          key: ValueKey('map-home-${city.id}'),
          embedded: true,
          mapHome: true,
          city: city,
          onOpen: onOpen,
        ),
      ),
    );
  }
}
