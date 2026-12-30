import 'package:flutter/material.dart';

import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';

import 'package:steriaf/ui/style.dart' as style;

class NotFoundPage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        alignment: Alignment.center,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sorry :(', style: style.main_text_style.copyWith(fontSize: 40)),
            Text('Раздел в разработке', style: style.main_text_style),
          ],
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      bottomNavigationBar: SteriaBottomAppBar(
        fabLocation: FloatingActionButtonLocation.miniCenterFloat,
        shape: CircularNotchedRectangle(),
      ),
    );
  }
}
