import 'package:flutter/material.dart';

import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';

import 'package:steriaf/ui/style.dart' as style;

class SettingsPage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Text('Sorry :(', style: style.main_text_style),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      bottomNavigationBar: SteriaBottomAppBar(
        fabLocation: FloatingActionButtonLocation.miniCenterFloat,
        shape: CircularNotchedRectangle(),
      ),
    );
  }
}

//
// class SettingsButton extends StatelessWidget {
//
//
//   final String _text;
//
//   @override
//   Widget build(BuildContext context) {
//     return Container();
//   }
// }

