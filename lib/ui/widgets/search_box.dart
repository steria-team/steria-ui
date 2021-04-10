import 'package:flutter/material.dart';

import 'package:steriaf/ui/style.dart' as style;



class SearchBoxWidget extends StatelessWidget {

  final String desc;

  const SearchBoxWidget({Key key, @required this.desc})
      : assert(desc != null),
        super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 60,
      child: Material(
        borderRadius: BorderRadius.all(Radius.circular(10)),
        color: Colors.white,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10.00),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Icon(Icons.search, color: style.main_color),
              SizedBox(
                width: 10.0,
              ),
              Expanded(
                child: TextField(
                  // controller: _controller,
                  // onSubmitted: (String text) {
                  //   searchBehavior(context);
                  // },
                  style: TextStyle(fontSize: 14, color: Colors.black),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintStyle: TextStyle(
                        fontSize: 14,
                        color: Colors.grey,
                        fontWeight: FontWeight.bold),
                    hintText: this.desc,
                    focusColor: Colors.blue,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
