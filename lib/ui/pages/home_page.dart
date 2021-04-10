import 'package:flutter/material.dart';

import 'package:steriaf/ui/widgets/search_box.dart';

import 'package:steriaf/ui/style.dart' as style;

class HomePage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      child: Column(
        children: [
          Text('Воспользуйся строкой поиска', style: style.main_text_style),
          SearchBoxWidget(desc: 'Название улицы и номер дома')
        ]
      ),
      color: Colors.grey,
    );
  }
}
