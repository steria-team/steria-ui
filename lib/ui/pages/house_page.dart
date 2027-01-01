import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/pages/architect_page.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/building_card_header.dart';
import 'package:steriaf/ui/widgets/building_card_loader.dart';
import 'package:steriaf/ui/widgets/building_sheet_card_presentation.dart';
import 'package:steriaf/ui/widgets/copy_address.dart';
import 'package:steriaf/ui/widgets/classic_house_detail_row.dart';
import 'package:steriaf/ui/widgets/classic_nearby_list.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/osm_evidence_panel.dart';
import 'package:steriaf/ui/widgets/house_section_scroll.dart';
import 'package:steriaf/ui/widgets/photo_attribution.dart';
import 'package:steriaf/ui/widgets/photo_reference_panel.dart';
import 'package:steriaf/ui/widgets/house_map.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';
import 'package:steriaf/ui/widgets/house_surroundings.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';

class HousePage extends StatefulWidget {
  const HousePage({
    Key? key,
    required this.houseData,
    this.drawingFirst = false,
    this.approximateFirst = false,
    this.allowEntry = false,
    this.sheet,
  }) : super(key: key);

  final HouseData houseData;

  /// Starts with the drawing even if there is a photo.
  final bool drawingFirst, approximateFirst, allowEntry;
  final BuildingSheetCardPresentation? sheet;

  @override
  State<HousePage> createState() => _HousePageState();
}

class _HousePageState extends State<HousePage> {
  // Cache belongs to this exact route; the lazy map can unmount while the
  // sticky anchor is aligning without repeating its GET.
  HouseSurroundingsMemo _nearbyMemo = HouseSurroundingsMemo();
  final _sheetNearbyAnchor=GlobalKey();

  @override
  void didUpdateWidget(covariant HousePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.houseData != widget.houseData)
      _nearbyMemo = HouseSurroundingsMemo();
  }

  @override
  Widget build(BuildContext context) => BuildingCardLoader(
    house: widget.houseData,
    allowEntry: widget.allowEntry && !widget.drawingFirst && !widget.approximateFirst,
    settledEntry:widget.sheet?.fullSettled,
    initialFeatureDetail:widget.sheet?.initialDetail,
    builder: (context, card) => widget.sheet != null
      ? _content(context,card,widget.sheet!.scroll,_sheetNearbyAnchor,(){})
      : HouseSectionScroll(
      builder: (context, scroll, nearbyAnchor, jump) =>
          _content(context, card, scroll, nearbyAnchor, jump),
    ),
  );

  Widget _content(
    BuildContext context,
    BuildingCard card,
    ScrollController scroll,
    GlobalKey nearbyAnchor,
    VoidCallback jump,
  ) {
    final houseData = card.house;
    final onPage = Theme.of(context).colorScheme.onSurface;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final valueStyle = TextStyle(color: onPage, fontSize: 16);
    final nameAccuracy = houseData.accuracy('name');
    final hasNearby = houseData.cityId == 'spb' || houseData.featureId != null;
    final content = ListView(
        controller: scroll,
        // Keep the last source/action reachable with comfortable clearance
        // above the Classic navigation bar and device bottom inset.
        padding: EdgeInsets.fromLTRB(20, widget.sheet==null?20:0, 20, 44 + MediaQuery.paddingOf(context).bottom),
        children: [
          // Mount the card's completion with the facts even on a short
          // screen. A running search can then reveal its real stage on reopen;
          // the following nearby/map section stays a separate lazy child.
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HousePicture(
                house: houseData,
                height: 260,
                emptyHeight: 180,
                drawingFirst: widget.drawingFirst,
                approximateFirst: widget.approximateFirst,
                allowApproximate: cardAllowsApproximate(context, houseData),
                allowDrawings: cardAllowsDrawings(context, houseData),
                sheetMode:widget.sheet!=null,
                sheetDrawRequest:widget.sheet?.drawRequest,
                sheetFullSettled:widget.sheet?.fullSettled,
              ),
              SizedBox(height: 10),
              Text(
                houseData.name,
                textAlign:widget.sheet==null?null:TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              if (nameAccuracy != null)
                FactStatusText(fact: nameAccuracy)
              else if (houseData.fact('name')?.needsLabel == true)
                ResearchProvenance(fact: houseData.fact('name')),
              BuildingCardFacts(
                house: houseData,
                facts: card.facts,
                mode: card.accuracy,
                filteredFields: card.filteredFields,
                searchResult: card.searchResult,
                centeredSheetYear:widget.sheet!=null,
                afterPrimary: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (card.loading) const CardReadStatus(loading: true),
                    const ReviewedPlaceSummary(),
                    if (!card.loading) BuildingCardActions(house: houseData),
                  ],
                ),
                row: (_, fact) => ClassicHouseDetailRow(
                  title: '${fact.title}:',
                  value: fact.value.isEmpty ? 'Пока неизвестно' : fact.value,
                  stacked: fact.field == 'address' || fact.field == 'years',
                  provenance: fact.provenance,
                  accuracy: fact.accuracy,
                  showAccuracyBadge: false,
                  content: fact.field == 'years'
                      ? Text(
                          primaryYearText(fact).isEmpty ? 'Пока неизвестно' : primaryYearText(fact),
                          style: valueStyle.copyWith(
                            fontSize: primaryYearText(fact).isEmpty ? 16 : 26,
                            fontWeight: primaryYearText(fact).isEmpty ? FontWeight.w400 : FontWeight.w700,
                          ),
                        )
                      : fact.value.isEmpty
                      ? null
                      : switch (fact.field) {
                          'address' => CopyAddressValue(
                            address: fact.value,
                            style: valueStyle,
                            icon: Icons.copy,
                            iconColor: muted,
                          ),
                          'architect' => ArchitectNames(
                            interactive: houseData.architectHasWorks,
                            exactCredit: houseData.cityId != 'spb',
                            architects: fact.value,
                            style: valueStyle,
                            // The colours of the themes are hard to read on the
                            // grey page.
                            accent: onPage,
                            onOpen: (name) {
                              final sheet=widget.sheet;
                              if(sheet!=null) {sheet.openArchitect(context,name,houseData);}
                              else {ArchitectPage.open(context,name,house:houseData.fullAddress,city:houseData.cityId);}
                            },
                          ),
                          'purpose' => CardFactText(
                            fact: fact,
                            style: valueStyle,
                            noteStyle: TextStyle(color: muted, fontSize: 14),
                            accent: onPage,
                          ),
                          _ => null,
                        },
                ),
              ),
              if (houseData.photo case final photo?)
                ClassicHouseDetailRow(
                  title: 'Фото:',
                  value: photo.credit,
                  content: PhotoAttribution(photo: photo),
                ),
              PhotoReferencePanel(house: houseData),
              ?card.completion,
            ],
          ),
          if (hasNearby)
            KeyedSubtree(
              key: nearbyAnchor,
              child: _Surroundings(house: houseData, memo: _nearbyMemo,
                sheetOpen:widget.sheet?.openBuilding),
            ),
          SizedBox(height: 30),
          if(widget.sheet==null) OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text('Закрыть', style: TextStyle(fontSize: 18)),
            ),
          ),
        ],
    );
    if(widget.sheet!=null)return content;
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
      body: content,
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
  const _Surroundings({required this.house, required this.memo,this.sheetOpen});

  final HouseData house;
  final HouseSurroundingsMemo memo;
  final ValueChanged<HouseData>? sheetOpen;

  @override
  Widget build(BuildContext context) {
    const heading = TextStyle(fontSize: 18, fontWeight: FontWeight.bold);
    void open(HouseData house) {
      if(sheetOpen!=null){sheetOpen!(house);return;}
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => HousePage(houseData: house, allowEntry: true)));
    }

    return HouseSurroundingsLoader(
      house: house,
      memo: memo,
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
