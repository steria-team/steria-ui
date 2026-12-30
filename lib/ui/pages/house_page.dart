import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/pages/architect_page.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';
import 'package:steriaf/ui/widgets/copy_address.dart';
import 'package:steriaf/ui/widgets/classic_house_detail_row.dart';
import 'package:steriaf/ui/widgets/classic_nearby_list.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/house_section_scroll.dart';
import 'package:steriaf/ui/widgets/photo_attribution.dart';
import 'package:steriaf/ui/widgets/photo_lookup_scope.dart';
import 'package:steriaf/ui/widgets/house_map.dart';
import 'package:steriaf/ui/widgets/house_purpose.dart';
import 'package:steriaf/ui/widgets/feature_house_loader.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';
import 'package:steriaf/ui/widgets/metropolis_house_loader.dart';
import 'package:steriaf/ui/widgets/house_surroundings.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';

class HousePage extends StatelessWidget {
  const HousePage({
    Key? key,
    required this.houseData,
    this.drawingFirst = false,
    this.approximateFirst = false,
  }) : super(key: key);

  final HouseData houseData;

  /// Starts with the drawing even if there is a photo.
  final bool drawingFirst, approximateFirst;

  @override
  Widget build(BuildContext context) {
    if (houseData.metropolis && houseData.featureId != null) {
      return MetropolisHouseLoader(
        seed: houseData,
        builder: (context, data, panel) => _content(context, data, panel),
      );
    }
    if (houseData.cityId == 'samui' && houseData.featureId != null) {
      return FeatureHouseLoader(seed: houseData, builder: _content);
    }
    return _content(context, houseData, null);
  }

  Widget _content(
    BuildContext context,
    HouseData houseData,
    Widget? research, [
    Widget? readStatus,
  ]) => HouseSectionScroll(
    builder: (context, scroll, nearbyAnchor, jump) => _scrollContent(
      context,
      houseData,
      research,
      readStatus,
      scroll,
      nearbyAnchor,
      jump,
    ),
  );

  Widget _scrollContent(
    BuildContext context,
    HouseData houseData,
    Widget? research,
    Widget? readStatus,
    ScrollController scroll,
    GlobalKey nearbyAnchor,
    VoidCallback jump,
  ) {
    final samui = houseData.cityId != 'spb';
    final metroColor = Theme.of(context).colorScheme.onSurface;
    final photoLookup =
        PhotoLookupScope.of(context)?.showHeader == true &&
        houseData.photo == null;
    String? show(String? value) => value?.isNotEmpty == true
        ? value
        : samui || houseData.hasCanonicalFacts
        ? 'Пока неизвестно'
        : value;
    final hasNearby = houseData.cityId == 'spb' || houseData.featureId != null;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(houseData.name),
        actions: [
          if (hasNearby)
            IconButton(
              key: const ValueKey('house-jump-nearby'),
              tooltip: 'На карте — перейти к карте и соседним зданиям',
              icon: const Icon(Icons.map_outlined),
              onPressed: jump,
            ),
        ],
      ),
      body: ListView(
        controller: scroll,
        padding: EdgeInsets.all(20),
        children: [
          if (houseData.metropolis &&
              !HousePicture.offered(houseData) &&
              !photoLookup)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Фото с подтверждённой лицензией пока нет.'),
            )
          else
            HousePicture(
              house: houseData,
              height: HousePicture.offered(houseData) || photoLookup
                  ? 260
                  : 160,
              drawingFirst: drawingFirst,
              approximateFirst: approximateFirst,
              allowApproximate:
                  houseData.cityId == 'spb' ||
                  context.watch<CityCubit>().state.id == houseData.cityId,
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
          if (houseData.approximateAvailabilityNotice case final String notice)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(notice),
            ),
          SizedBox(height: 10),
          Text(
            houseData.name,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          if (houseData.accuracy('name') case final accuracy?)
            Align(
              alignment: Alignment.centerLeft,
              child: FactAccuracyBadge(field: 'Название', fact: accuracy),
            )
          else if (houseData.fact('name')?.needsLabel == true)
            ResearchProvenance(fact: houseData.fact('name')),
          readStatus ?? const SizedBox(height: 20),
          if (samui)
            ClassicHouseDetailRow(
              title: 'Назначение:',
              value: show(houseData.purpose?.now),
              provenance: houseData.fact('purpose'),
              accuracy: houseData.accuracy('purpose'),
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
              canonicalRow: (field, content, accuracy) => ClassicHouseDetailRow(
                title: field == 'purpose'
                    ? 'Назначение:'
                    : 'Первоначальное назначение:',
                value: accuracy.value ?? 'Пока неизвестно',
                content: content,
                accuracy: accuracy,
              ),
              row: (content) => ClassicHouseDetailRow(
                title: 'Назначение:',
                value: '-',
                provenance: houseData.fact('purpose'),
                accuracy: houseData.accuracy('purpose'),
                content: content,
              ),
            ),
          if (samui &&
              (houseData.hasCanonicalFacts ||
                  houseData.purpose?.was.isNotEmpty == true ||
                  context.watch<CityCubit>().state.purposeSearchEnabled ==
                      true))
            ClassicHouseDetailRow(
              title: 'Первоначальное назначение:',
              value: show(houseData.purpose?.was),
              provenance: houseData.fact('original_purpose'),
              accuracy: houseData.accuracy('original_purpose'),
            ),
          if (houseData.fullAddress case final address when address.isNotEmpty)
            InkWell(
              onTap: () => copyAddress(context, address),
              child: ClassicHouseDetailRow(
                title: 'Адрес:',
                value: address,
                provenance: houseData.fact('address'),
                accuracy: houseData.accuracy('address'),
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
          if ((samui || houseData.hasCanonicalFacts) &&
              houseData.fullAddress.isEmpty)
            ClassicHouseDetailRow(
              title: 'Адрес:',
              value: 'Пока неизвестно',
              accuracy: houseData.accuracy('address'),
            ),
          ClassicHouseDetailRow(
            title: 'Архитекторы:',
            value: show(houseData.architect),
            provenance: houseData.fact('architect'),
            accuracy: houseData.accuracy('architect'),
            content: houseData.architect?.isNotEmpty != true
                ? null
                : ArchitectNames(
                    interactive:
                        houseData.cityId == 'spb' ||
                        houseData.sourcedArchitectCredit,
                    exactCredit: houseData.cityId != 'spb',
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
                      city: houseData.cityId,
                    ),
                  ),
          ),
          ClassicHouseDetailRow(
            title: 'Год постройки:',
            value: show(houseData.year),
            provenance: houseData.fact('years'),
            accuracy: houseData.accuracy('years'),
          ),
          ClassicHouseDetailRow(
            title: 'Стиль:',
            value: show(houseData.style),
            provenance: houseData.fact('style'),
            accuracy: houseData.accuracy('style'),
          ),
          if (houseData.photo case final photo?)
            ClassicHouseDetailRow(
              title: 'Фото:',
              value: photo.credit,
              content: PhotoAttribution(photo: photo),
            ),
          if (research != null) research,
          if (hasNearby)
            KeyedSubtree(
              key: nearbyAnchor,
              child: _Surroundings(house: houseData),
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
            ] else if (!snapshot.hasError) ...[
              const SizedBox(height: 10),
              const Text('На карте', style: heading),
              const SizedBox(height: 10),
              Text(
                'Местоположение пока неизвестно.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (snapshot.hasError)
              TextButton(
                onPressed: retry,
                child: Text('Не удалось загрузить соседние здания. Повторить'),
              ),
            if (nearby.isNotEmpty)
              ClassicNearbyList(
                nearby: nearby,
                onOpen: open,
                showDistanceNote: true,
              ),
          ],
        );
      },
    );
  }
}
