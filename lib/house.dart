import 'dart:convert' as convert;

import 'package:http/http.dart' as http;

class House {
  String title;
  String architect;
  String fullAddress;
  String style;
  String year;
  bool isFail = false;
  bool isLoading = false;

  House({
    this.title = '',
    this.architect = '',
    this.fullAddress = '',
    this.style = '',
    this.year = '',
  });

  static final Uri _baseUri = Uri.https('steria.herokuapp.com', '/v1/house');

  Future<void> getHouseData({required String address}) async {
    isFail = false;
    isLoading = true;

    final response = await http.get(
      _baseUri.replace(queryParameters: {'address': address}),
    );
    final data = convert.jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode == 200) {
      title = data['r_name'].toString();
      architect = data['r_architect'].toString();
      year = data['r_years_string'].toString();
      style = data['r_style'].toString();
      fullAddress = data['r_adress'].toString();
    } else {
      isFail = true;
    }

    isLoading = false;
  }
}

class SteriaBaseException implements Exception {}

class HouseDataLoader {
  static final Uri _baseUri = Uri.https('steria.herokuapp.com', '/v1/house');

  final HouseData _houseData = HouseData();

  String _replaceElseNull(String value) {
    if (value == 'null') {
      return 'Неизвестно';
    }
    return value;
  }

  Future<void> _load(String address) async {
    final response = await http.get(
      _baseUri.replace(queryParameters: {'address': address}),
    );

    if (response.statusCode != 200) {
      throw SteriaBaseException();
    }

    final data = convert.jsonDecode(response.body) as Map<String, dynamic>;
    _houseData.title = _replaceElseNull(data['r_name'].toString());
    _houseData.architect = _replaceElseNull(data['r_architect'].toString());
    _houseData.year = _replaceElseNull(data['r_years_string'].toString());
    _houseData.style = _replaceElseNull(data['r_style'].toString());
    _houseData.fullAddress = _replaceElseNull(data['r_adress'].toString());
  }

  Future<HouseData> load(String address) async {
    await _load(address);
    return _houseData;
  }
}

class HouseData {
  String title;
  String architect;
  String fullAddress;
  String style;
  String year;

  HouseData({
    this.title = '',
    this.architect = '',
    this.fullAddress = '',
    this.style = '',
    this.year = '',
  });
}
