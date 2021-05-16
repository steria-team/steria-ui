import 'package:flutter/material.dart';

import 'package:steriaf/ui/widgets/search_box.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';
import 'package:steriaf/ui/widgets/house_card.dart';

import 'package:steriaf/bloc/house/house.dart';

import 'package:steriaf/ui/style.dart' as style;

class HomePage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).backgroundColor,
      body: ListView(
        padding: EdgeInsets.only(bottom: 88),
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            child: Column(children: [
              Text('Воспользуйся строкой поиска', style: style.main_text_style.copyWith(fontSize: 18)),
              SizedBox(height: 10),
              SearchBoxWidget(desc: 'Название улицы и номер дома'),
              SizedBox(height: 30),
              HouseCard(
                houseData: HouseData(
                  name: 'Test',
                  distance: '100',
                  assetPath: 'lib/data/house_photo_empty.png',
                  address: 'Москва, Красная площадь'
                )
              ),
              HouseCard(
                  houseData: HouseData(
                      name: 'Test2',
                      distance: '100500',
                      assetPath: 'lib/data/house_photo_empty.png',
                      address: 'Москва, Красная площадь'
                  )
              )
            ]),
            // color: Colors.grey,
          ),
        ]
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      bottomNavigationBar: SteriaBottomAppBar(
        fabLocation: FloatingActionButtonLocation.miniCenterFloat,
        shape: CircularNotchedRectangle(),
      ),
    );
  }
}
