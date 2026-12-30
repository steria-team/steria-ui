import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/house_image.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';

class HousePage extends StatelessWidget {
  const HousePage({Key? key, required this.houseData}) : super(key: key);

  final HouseData houseData;

  Widget _row(String title, String? value) {
    if (value == null || value.isEmpty) return SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(title,
                style: TextStyle(color: Colors.black54, fontSize: 14)),
          ),
          SizedBox(width: 10),
          Expanded(
            child: Text(value,
                style: TextStyle(color: Colors.black, fontSize: 16)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(title: Text(houseData.name)),
      body: ListView(
        padding: EdgeInsets.all(20),
        children: [
          if (houseData.photo case final photo?)
            HouseImage(photo: photo, height: 260),
          SizedBox(height: 10),
          Text(
            houseData.name,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 20),
          _row('Адрес:', houseData.fullAddress),
          _row('Архитекторы:', houseData.architect),
          _row('Год постройки:', houseData.year),
          _row('Стиль:', houseData.style),
          if (houseData.photo case final photo?)
            InkWell(
              onTap: () => launchUrl(photo.page),
              child: _row('Фото:', photo.credit),
            ),
          SizedBox(height: 30),
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text('Закрыть', style: TextStyle(fontSize: 18)),
            ),
          ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      bottomNavigationBar: SteriaBottomAppBar(
        fabLocation: FloatingActionButtonLocation.miniCenterFloat,
        shape: CircularNotchedRectangle(),
      ),
    );
  }
}
