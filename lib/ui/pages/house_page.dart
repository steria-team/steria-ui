import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/pages/architect_page.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';
import 'package:steriaf/ui/widgets/copy_address.dart';
import 'package:steriaf/ui/widgets/classic_house_detail_row.dart';
import 'package:steriaf/ui/widgets/classic_nearby_list.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/house_map.dart';
import 'package:steriaf/ui/widgets/house_purpose.dart';
import 'package:steriaf/ui/widgets/feature_house_loader.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';
import 'package:steriaf/ui/widgets/metropolis_house_loader.dart';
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

  @override
  Widget build(BuildContext context) {
    if (houseData.metropolis && houseData.featureId != null) {
      return MetropolisHouseLoader(
        seed: houseData,
        builder: (context, data, panel) => _content(context, data, panel),
      );
    }
    if (houseData.cityId == 'samui' && houseData.featureId != null) {
      return FeatureHouseLoader(
        seed: houseData,
        builder: (context, data, panel) => _content(context, data, panel),
      );
    }
    return _content(context, houseData, null);
  }

  Widget _content(BuildContext context, HouseData houseData, Widget? research) {
    final samui = houseData.cityId != 'spb';
    final metroColor = Theme.of(context).colorScheme.onSurface;
    String? show(String? value) => value?.isNotEmpty == true
        ? value
        : samui
        ? 'Пока неизвестно'
        : value;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(title: Text(houseData.name)),
      body: ListView(
        padding: EdgeInsets.all(20),
        children: [
          if (houseData.metropolis && !HousePicture.offered(houseData))
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Фото с подтверждённой лицензией пока нет.'),
            )
          else
            HousePicture(
              house: houseData,
              height: HousePicture.offered(houseData) ? 260 : 160,
              drawingFirst: drawingFirst,
              allowDrawings:
                  houseData.cityId == 'spb' ||
                  (context.watch<CityCubit>().state.id == houseData.cityId &&
                      (houseData.metropolis
                          ? context
                                    .watch<CityCubit>()
                                    .state
                                    .illustrationEnabled ==
                                true
                          : context
                                    .watch<CityCubit>()
                                    .state
                                    .illustrationEnabled !=
                                false)),
            ),
          SizedBox(height: 10),
          Text(
            houseData.name,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          if (houseData.fact('name')?.needsLabel == true)
            ResearchProvenance(fact: houseData.fact('name')),
          SizedBox(height: 20),
          if (houseData.metropolis)
            ClassicHouseDetailRow(
              title: 'Назначение:',
              value: show(houseData.purpose?.now),
              provenance: houseData.fact('purpose'),
            )
          else if (samui &&
              (houseData.purpose == null ||
                  (houseData.purpose!.now.isEmpty &&
                      houseData.purpose!.was.isEmpty)))
            const ClassicHouseDetailRow(
              title: 'Назначение:',
              value: 'Пока неизвестно',
            )
          else
            HousePurposeView(
              house: houseData,
              style: TextStyle(
                color: houseData.metropolis ? metroColor : Colors.black,
                fontSize: 16,
              ),
              noteStyle: TextStyle(color: Colors.black54, fontSize: 14),
              accent: houseData.metropolis ? metroColor : Colors.black,
              row: (content) => ClassicHouseDetailRow(
                title: 'Назначение:',
                value: '-',
                provenance: houseData.fact('purpose'),
                content: content,
              ),
            ),
          if (houseData.metropolis && houseData.purpose?.was.isNotEmpty == true)
            ClassicHouseDetailRow(
              title: 'Первоначальное назначение:',
              value: houseData.purpose!.was,
              provenance: houseData.fact('original_purpose'),
            ),
          if (houseData.fullAddress case final address when address.isNotEmpty)
            InkWell(
              onTap: () => copyAddress(context, address),
              child: ClassicHouseDetailRow(
                title: 'Адрес:',
                value: address,
                provenance: houseData.fact('address'),
                content: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        address,
                        style: TextStyle(
                          color: houseData.metropolis
                              ? metroColor
                              : Colors.black,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    SizedBox(width: 8),
                    Icon(Icons.copy, size: 18, color: Colors.black54),
                  ],
                ),
              ),
            ),
          if (samui && houseData.fullAddress.isEmpty)
            const ClassicHouseDetailRow(
              title: 'Адрес:',
              value: 'Пока неизвестно',
            ),
          ClassicHouseDetailRow(
            title: 'Архитекторы:',
            value: show(houseData.architect),
            provenance: houseData.fact('architect'),
            content: houseData.architect?.isNotEmpty != true
                ? null
                : ArchitectNames(
                    interactive: houseData.cityId == 'spb',
                    architects: houseData.architect ?? '',
                    style: TextStyle(
                      color: houseData.metropolis ? metroColor : Colors.black,
                      fontSize: 16,
                    ),
                    // The colours of the themes are hard to read on the grey page.
                    accent: houseData.metropolis ? metroColor : Colors.black,
                    onOpen: (name) => ArchitectPage.open(
                      context,
                      name,
                      house: houseData.fullAddress,
                    ),
                  ),
          ),
          ClassicHouseDetailRow(
            title: 'Год постройки:',
            value: show(houseData.year),
            provenance: houseData.fact('years'),
          ),
          ClassicHouseDetailRow(
            title: 'Стиль:',
            value: show(houseData.style),
            provenance: houseData.fact('style'),
          ),
          if (houseData.photo case final photo?)
            InkWell(
              onTap: () => launchUrl(photo.page),
              child: ClassicHouseDetailRow(title: 'Фото:', value: photo.credit),
            ),
          if (research != null) research,
          if (houseData.cityId == 'spb' || houseData.featureId != null)
            _Surroundings(house: houseData),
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
    void open(HouseData house) => Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => HousePage(houseData: house)));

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
            if (nearby.isNotEmpty)
              ClassicNearbyList(nearby: nearby, onOpen: open),
          ],
        );
      },
    );
  }
}
