import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/pages/architect_page.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';
import 'package:steriaf/ui/widgets/copy_address.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/house_map.dart';
import 'package:steriaf/ui/widgets/house_purpose.dart';
import 'package:steriaf/ui/widgets/house_surroundings.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';

class HousePage extends StatelessWidget {
  const HousePage({
    Key? key,
    required this.houseData,
    this.drawingFirst = false,
  }) : super(key: key);

  final HouseData houseData;

  /// Starts with the drawing even if there is a photo.
  final bool drawingFirst;

  Widget _row(String title, String? value, {Widget? content}) {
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
            child: content ??
                Text(value,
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
          HousePicture(
            house: houseData,
            height: HousePicture.offered(houseData) ? 260 : 160,
            drawingFirst: drawingFirst,
          ),
          SizedBox(height: 10),
          Text(
            houseData.name,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 20),
          HousePurposeView(
            house: houseData,
            style: TextStyle(color: Colors.black, fontSize: 16),
            noteStyle: TextStyle(color: Colors.black54, fontSize: 14),
            accent: Colors.black,
            row: (content) => _row('Назначение:', '-', content: content),
          ),
          if (houseData.fullAddress case final address when address.isNotEmpty)
            InkWell(
              onTap: () => copyAddress(context, address),
              child: _row(
                'Адрес:',
                address,
                content: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(address,
                          style: TextStyle(color: Colors.black, fontSize: 16)),
                    ),
                    SizedBox(width: 8),
                    Icon(Icons.copy, size: 18, color: Colors.black54),
                  ],
                ),
              ),
            ),
          _row(
            'Архитекторы:',
            houseData.architect,
            content: ArchitectNames(
              interactive: houseData.cityId == 'spb',
              architects: houseData.architect ?? '',
              style: TextStyle(color: Colors.black, fontSize: 16),
              // The colours of the themes are hard to read on the grey page.
              accent: Colors.black,
              onOpen: (name) => ArchitectPage.open(
                context,
                name,
                house: houseData.fullAddress,
              ),
            ),
          ),
          _row('Год постройки:', houseData.year),
          _row('Стиль:', houseData.style),
          if (houseData.photo case final photo?)
            InkWell(
              onTap: () => launchUrl(photo.page),
              child: _row('Фото:', photo.credit),
            ),
          if (houseData.cityId == 'spb') _Surroundings(house: houseData),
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

/// The map and the list of the nearest buildings.
class _Surroundings extends StatelessWidget {
  const _Surroundings({required this.house});

  final HouseData house;

  @override
  Widget build(BuildContext context) {
    const heading = TextStyle(fontSize: 18, fontWeight: FontWeight.bold);
    void open(HouseData house) => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => HousePage(houseData: house)),
        );

    return HouseSurroundingsLoader(
      house: house,
      builder: (context, snapshot, retry) {
        if (snapshot.connectionState != ConnectionState.done) {
          return SizedBox(
            height: HouseMap.height,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final located = locatedHouse(house, snapshot.data);
        final nearby = snapshot.data?.nearby ?? const <NearbyHouse>[];
        final accent = Theme.of(context).colorScheme.primary;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (located != null) ...[
              SizedBox(height: 10),
              Text('На карте', style: heading),
              SizedBox(height: 10),
              HouseMap(
                house: located,
                nearby: nearby,
                accent: accent,
                onOpen: open,
              ),
            ],
            if (snapshot.hasError)
              TextButton(
                onPressed: retry,
                child: Text('Не удалось загрузить соседние здания. Повторить'),
              ),
            if (nearby.isNotEmpty) ...[
              SizedBox(height: 24),
              Text('Рядом', style: heading),
              for (final (i, item) in nearby.indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: HouseNumber(i + 1, color: accent),
                  title: Text(nearbyTitle(item),
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(nearbySubtitle(item)),
                  trailing: Icon(Icons.chevron_right),
                  onTap: () => open(item.house),
                ),
            ],
          ],
        );
      },
    );
  }
}
