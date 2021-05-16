import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';

import 'package:steriaf/ui/style.dart' as style;

class HousePage extends StatelessWidget {


  const HousePage(
      {Key key, @required this.houseData}
      ):
      assert(houseData != null),
      super(key: key);


  final HouseData houseData;

  Widget backButton(){
    return Container();
  }

  @override
  Widget build(BuildContext context) {
    TextStyle _textStyle = TextStyle(fontSize: 30);

    return Container(
      child: Center(
        child: Row(
          children: [
            OutlinedButton(
              onPressed: () {
                Navigator.pop(context);
              },
              child: SizedBox(
                  width: 200,
                  height: 40,
                  child: Center(
                      child: Text('Закрыть', style: _textStyle.copyWith(color: Colors.white, fontSize: 25))
                  )
              ),
            ),
            Text(
                'Воспользуйся строкой поиска ${houseData.name}',
              style: style.main_text_style.copyWith(fontSize: 18)
            ),
          ]
        ),
      ),
    );
  }
}
