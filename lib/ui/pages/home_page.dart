import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/ui/widgets/search_box.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';
import 'package:steriaf/ui/widgets/house_card.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/widgets/city_controls.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/samui_examples.dart';
import 'package:steriaf/ui/pages/house_page.dart';
import 'package:steriaf/ui/pages/pages.dart';

import 'package:steriaf/ui/style.dart' as style;

class HomePage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return BlocListener<HouseBloc, HouseState>(
      listenWhen: (prev, cur) => cur is SetHouseState,
      listener: (context, state) {
        if (state is SetHouseState && state.houseData != null) {
          final house = state.houseData!;
          if (house.cityId != 'spb') {
            openCitySearchResult(
              context,
              house,
              (value) => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => HousePage(houseData: value)),
              ),
            );
          } else {
            Navigator.pushNamed(context, pages.house);
          }
        }
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SearchBoxWidget(
          child: ListView(
            padding: EdgeInsets.only(top: 10, bottom: 20),
            children: [
              Text(
                'Воспользуйся строкой поиска внизу',
                textAlign: TextAlign.center,
                style: style.main_text_style.copyWith(fontSize: 18),
              ),
              SizedBox(height: 20),
              CityControls(
                onOpen: (house) => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => HousePage(houseData: house),
                  ),
                ),
              ),
              if (context.watch<CityCubit>().state.id != 'spb')
                const Text(
                  'Выберите объект на карте или воспользуйтесь поиском.',
                )
              else
                Text(
                  'Здания Петербурга',
                  textAlign: TextAlign.center,
                  style: style.main_text_style.copyWith(fontSize: 18),
                ),
              if (context.watch<CityCubit>().state.id == 'samui')
                const SamuiExamples(),
              if (context.watch<CityCubit>().state.id == 'spb')
                for (final house in featuredHouses)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: HouseCard(houseData: house, photo: house.photo!),
                  ),
            ],
          ),
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
        bottomNavigationBar: SteriaBottomAppBar(
          fabLocation: FloatingActionButtonLocation.miniCenterFloat,
          shape: CircularNotchedRectangle(),
        ),
      ),
    );
  }
}
