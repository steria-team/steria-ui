import 'package:flutter/material.dart';

import 'package:steriaf/ui/widgets/search_box.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';

import 'package:steriaf/ui/style.dart' as style;

class HomePage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text('Demo'),
      ),
      body: ListView(
        padding: EdgeInsets.only(bottom: 88),
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            child: Column(children: [
              Text('Воспользуйся строкой поиска', style: style.main_text_style),
              SearchBoxWidget(desc: 'Название улицы и номер дома')
            ]),
            color: Colors.grey,
          ),
        ]
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.miniCenterFloat,
      bottomNavigationBar: SteriaBottomAppBar(
        fabLocation: FloatingActionButtonLocation.miniCenterFloat,
        // shape: CircularNotchedRectangle(),
      ),
    );
  }
}
