import 'package:steriaf/api/owner_http.dart' show publicGuest;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/ui/widgets/search_box.dart';
import 'package:steriaf/ui/widgets/tab_reselect_scroll.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';
import 'package:steriaf/ui/widgets/house_card.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/widgets/city_controls.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/featured_houses_sliver.dart';
import 'package:steriaf/ui/widgets/samui_feed.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/pages/pages.dart';

class HomePage extends StatelessWidget {
  HomePage({super.key, this.showBottomBar = true});
  final bool showBottomBar;

  @override
  Widget build(BuildContext context) {
    final headingStyle = TextStyle(
      fontSize: 18,
      color: Theme.of(context).colorScheme.onSurface,
    );
    return BlocListener<HouseBloc, HouseState>(
      listenWhen: (prev, cur) => cur is SetHouseState,
      listener: (context, state) {
        if (context.read<NavigatorBloc>().state == SteriaDestination.search &&
            state is SetHouseState &&
            state.houseData != null &&
            context.read<CityCubit>().state.id == state.houseData!.cityId) {
          final house = state.houseData!;
          if (house.cityId != 'spb') {
            openCitySearchResult(context, house, (value) async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => HousePage(houseData: value, allowEntry: state.allowEntry)),
              );
            });
          } else {
            Navigator.pushNamed(context, pages.house);
          }
        }
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SearchBoxWidget(
          child: TabReselectScroll(destination: SteriaDestination.search,
            builder: (scroll) => CustomScrollView(
            controller: scroll,
            key: PageStorageKey('classic-search-catalogue-${context.watch<CityCubit>().state.id}'),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.only(top: 10),
                sliver: SliverList.list(children: [
                  Text(
                    'Воспользуйся строкой поиска внизу',
                    textAlign: TextAlign.center,
                    style: headingStyle,
                  ),
                  const SizedBox(height: 20),
                  const CityControls(),
                  if ((publicGuest || context.watch<CityCubit>().state.id != 'spb'))
                    const Text('Выберите объект на карте или воспользуйтесь поиском.')
                  else
                    Text(
                      'Здания Петербурга',
                      textAlign: TextAlign.center,
                      style: headingStyle,
                    ),
                ]),
              ),
              if (publicGuest || context.watch<CityCubit>().state.id != 'spb')
                SamuiFeed(
                  key: ValueKey('feed-${context.watch<CityCubit>().state.id}'),
                  cityId: context.watch<CityCubit>().state.id,
                  card: (context, house) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: HouseCard(houseData: house, photo: house.photo),
                  ),
                )
              else if (!publicGuest)
                FeaturedHousesSliver(
                  houses: featuredHouses,
                  card: (_, house) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: HouseCard(houseData: house, photo: house.photo!),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 20)),
            ],
          )),
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
        bottomNavigationBar: showBottomBar
            ? SteriaBottomAppBar(
                fabLocation: FloatingActionButtonLocation.miniCenterFloat,
                shape: CircularNotchedRectangle(),
              )
            : null,
      ),
    );
  }
}
