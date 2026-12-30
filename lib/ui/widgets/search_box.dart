import 'package:flutter/material.dart';

import 'package:steriaf/ui/style.dart' as style;

class SearchBoxWidget extends StatefulWidget {
  final String desc;
  final void Function(String)? onSearch;

  const SearchBoxWidget({Key? key, required this.desc, this.onSearch})
      : super(key: key);

  @override
  _SearchBoxWidgetState createState() => _SearchBoxWidgetState();
}

class _SearchBoxWidgetState extends State<SearchBoxWidget> {
  final TextEditingController _controller = TextEditingController();

  void _submit() {
    final q = _controller.text.trim();
    if (q.isNotEmpty && widget.onSearch != null) {
      widget.onSearch!(q);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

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
              InkWell(
                onTap: _submit,
                child: Icon(Icons.search, color: style.main_color),
              ),
              SizedBox(width: 10.0),
              Expanded(
                child: TextField(
                  controller: _controller,
                  onSubmitted: (_) => _submit(),
                  style: TextStyle(fontSize: 20, color: Colors.black),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintStyle: TextStyle(
                        fontSize: 14,
                        color: Colors.grey,
                        fontWeight: FontWeight.bold),
                    hintText: widget.desc,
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
