import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/ui/widgets/search_box.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';
import 'package:steriaf/ui/widgets/house_card.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/ui/pages/pages.dart';

import 'package:steriaf/ui/style.dart' as style;

class HomePage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return BlocListener<HouseBloc, HouseState>(
      listenWhen: (prev, cur) => cur is SetHouseState,
      listener: (context, state) {
        if (state is SetHouseState && state.houseData != null) {
          Navigator.pushNamed(context, pages.house);
        }
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SearchBoxWidget(
          child: ListView(
            padding: EdgeInsets.only(top: 10, bottom: 20),
            children: [
              Text('Воспользуйся строкой поиска внизу',
                  textAlign: TextAlign.center,
                  style: style.main_text_style.copyWith(fontSize: 18)),
              SizedBox(height: 20),
              Text('Здания Петербурга',
                  textAlign: TextAlign.center,
                  style: style.main_text_style.copyWith(fontSize: 18)),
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
