import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:steriaf/house.dart';

enum StatePage { homePage, errorPage, loadingPage }

class HouseProvider with ChangeNotifier, DiagnosticableTreeMixin {
  HouseData _houseData = HouseData();
  HouseData get houseData => _houseData;

  bool _isFail = false;
  bool get isFail => _isFail;

  StatePage _currentState = StatePage.homePage;
  StatePage get currentState => _currentState;

  final TextEditingController _controller = TextEditingController();
  TextEditingController get searchController => _controller;

  Future<void> loadData() async {
    _currentState = StatePage.loadingPage;
    notifyListeners();

    if (_controller.text.isEmpty) {
      _currentState = StatePage.errorPage;
      notifyListeners();
      return;
    }

    try {
      _houseData = await HouseDataLoader().load(_controller.text);
      _currentState = StatePage.homePage;
      _isFail = false;
    } on Object {
      _currentState = StatePage.errorPage;
      _isFail = true;
    } finally {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
