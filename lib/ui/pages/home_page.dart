import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/ui/widgets/search_box.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';
import 'package:steriaf/ui/widgets/house_card.dart';

import 'package:steriaf/bloc/house/house.dart';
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
        body: BlocBuilder<HouseBloc, HouseState>(
          builder: (context, state) {
            return ListView(
              padding: EdgeInsets.only(bottom: 88),
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  child: Column(children: [
                    Text('Воспользуйся строкой поиска',
                        style: style.main_text_style.copyWith(fontSize: 18)),
                    SizedBox(height: 10),
                    SearchBoxWidget(
                      desc: 'Название улицы и номер дома',
                      onSearch: (q) =>
                          context.read<HouseBloc>().add(SearchHouseEvent(q)),
                    ),
                    if (state is HouseSearchLoading)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: LinearProgressIndicator(),
                      ),
                    if (state is HouseSearchError)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          'Упс. Попробуйте другой адрес.',
                          style:
                              style.main_text_style.copyWith(color: Colors.red),
                        ),
                      ),
                    SizedBox(height: 30),
                    HouseCard(
                      houseData: HouseData(
                        name: 'Test',
                        distance: '100',
                        assetPath: 'lib/data/house_photo_empty.jpg',
                        address: 'Москва, Красная площадь',
                      ),
                    ),
                    HouseCard(
                      houseData: HouseData(
                        name: 'Test2',
                        distance: '100500',
                        assetPath: 'lib/data/house_photo_empty.jpg',
                        address: 'Москва, Красная площадь',
                      ),
                    )
                  ]),
                ),
              ],
            );
          },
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
