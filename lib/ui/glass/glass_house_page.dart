import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/building_card_header.dart';
import 'package:steriaf/ui/widgets/building_card_loader.dart';
import 'package:steriaf/ui/widgets/copy_address.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/osm_evidence_panel.dart';
import 'package:steriaf/ui/widgets/house_section_scroll.dart';
import 'package:steriaf/ui/widgets/photo_attribution.dart';
import 'package:steriaf/ui/widgets/photo_reference_panel.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';

import 'glass_architect_page.dart';
import 'glass_house_detail_row.dart';
import 'glass_house_morph.dart';
import 'glass_house_morph_route.dart';
import 'glass_surroundings.dart';
import 'glass_surface.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';
import 'glass_route.dart';

class GlassHousePage extends StatelessWidget {
  const GlassHousePage({
    super.key,
    required this.house,
    this.heroTag,
    this.drawingFirst = false,
    this.approximateFirst = false,
    this.allowEntry = false,
  });

  final HouseData house;

  /// Set when the photo flies in from a card.
  final String? heroTag;

  /// Starts with the drawing even if there is a photo.
  final bool drawingFirst, approximateFirst, allowEntry;

  /// The panel overlaps the picture so the glass shows it.
  static const _overlap = 64.0;

  static IconData _icon(String field) => switch (field) {
    'original_purpose' => CupertinoIcons.clock,
    'address' => CupertinoIcons.map_pin_ellipse,
    'architect' => CupertinoIcons.person_2,
    'years' => CupertinoIcons.calendar,
    'style' => CupertinoIcons.building_2_fill,
    _ => CupertinoIcons.info,
  };

  static Future<void> open(
    BuildContext context,
    HouseData house, {
    String? heroTag,
    bool drawingFirst = false,
    bool approximateFirst = false,
    bool allowEntry = true,
  }) {
    final sharedPhoto =
        house.photo != null &&
        !drawingFirst &&
        heroTag == houseMorphIdentity(house) &&
        houseMorphEnabled(context, heroTag);
    final morph = sharedPhoto;
    Widget page(BuildContext context) => GlassHousePage(
      house: house,
      heroTag: sharedPhoto ? heroTag : null,
      drawingFirst: drawingFirst,
      approximateFirst: approximateFirst,
      allowEntry: allowEntry,
    );
    return Navigator.of(context).push(
      morph
          ? GlassHouseMorphRoute(builder: page)
          : GlassRoute(
              reduceMotion: MediaQuery.disableAnimationsOf(context),
              builder: page,
            ),
    );
  }

  @override
  Widget build(BuildContext context) => BuildingCardLoader(
    house: house,
    allowEntry: allowEntry && !drawingFirst && !approximateFirst,
    deferInitialLoad: houseMorphEnabled(context, heroTag),
    builder: (context, card) => HouseSectionScroll(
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
    final house = card.house;
    final colors = GlassColors.of(context);
    final insets = MediaQuery.paddingOf(context);
    final morphIdentity = houseMorphEndpointsMatch(this.house, house)
        ? heroTag
        : null;
    final morph = houseMorphEnabled(context, morphIdentity);
    Widget reveal(int order, Widget child) => morph
        ? GlassHouseMorphReveal(
            identity: morphIdentity,
            revealStart: (.25 + .105 * order).clamp(.25, .90),
            child: child,
          )
        : Appear(order: order, child: child);
    Widget revealFact(int order, CardFact fact, Widget child) =>
        !morph && ['years', 'address'].contains(fact.field)
            ? child
            : reveal(order, child);
    final photoHeight = MediaQuery.sizeOf(context).height * 0.42;
    final valueStyle = TextStyle(color: colors.label, fontSize: 17);
    final nameAccuracy = house.accuracy('name');
     final hasNearby = house.cityId == 'spb' || house.featureId != null;
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            ListView(
              controller: scroll,
              padding: EdgeInsets.only(
                bottom: insets.bottom + (hasNearby ? 90 : 32),
              ),
              children: [
                HousePicture(
                  house: house,
                  height: photoHeight,
                  emptyHeight: insets.top + 15 + 160 + _overlap,
                  heroTag: morphIdentity,
                  morph: morph,
                  radius: const BorderRadius.vertical(
                    bottom: Radius.circular(36),
                  ),
                  // In line with the button on the left.
                  topInset: insets.top + 15,
                  bottomInset: _overlap + 12,
                  overlap: _overlap,
                  drawingFirst: drawingFirst,
                  approximateFirst: approximateFirst,
                  allowApproximate: cardAllowsApproximate(context, house),
                  allowDrawings: cardAllowsDrawings(context, house),
                  panel: Padding(
                    padding: EdgeInsets.fromLTRB(
                      16 + insets.left,
                      0,
                      16 + insets.right,
                      0,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: glassContentWidth,
                        ),
                        child: GlassHouseMorphPanel(
                          identity: morphIdentity,
                          radius: 32,
                          minTint: 0.3,
                          padding: const EdgeInsets.fromLTRB(22, 20, 22, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Semantics(
                                      header: true,
                                      child: GlassHouseMorphText(
                                        identity: morphIdentity,
                                        part: 'title',
                                        text: house.name,
                                        style: TextStyle(
                                          color: colors.label,
                                          fontSize: 28,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                 ],
                              ),
                              if (nameAccuracy != null)
                                FactStatusText(fact: nameAccuracy)
                              else if (house.fact('name')?.needsLabel == true)
                                ResearchProvenance(fact: house.fact('name')),
                              BuildingCardFacts(
                                house: house,
                                facts: card.facts,
                                mode: card.accuracy,
                                filteredFields: card.filteredFields,
                                afterPrimary: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    if (card.loading) const CardReadStatus(loading: true),
                                    const ReviewedPlaceSummary(),
                                    if (!card.loading) BuildingCardActions(house: house),
                                  ],
                                ),
                                row: (i, fact) => revealFact(
                                  i + 1,
                                  fact,
                                  GlassHouseDetailRow(
                                    icon: _icon(fact.field),
                                    title: fact.title,
                                    value: fact.value.isEmpty
                                        ? 'Пока неизвестно'
                                        : fact.value,
                                    provenance: fact.provenance,
                                    accuracy: fact.accuracy,
                                    showAccuracyBadge: false,
                                    content: fact.field == 'years'
                                        ? (primaryYearText(fact).isEmpty
                                            ? Text('Пока неизвестно', style: valueStyle)
                                            : GlassHouseMorphText(
                                                identity: morph ? morphIdentity : null,
                                                part: 'year',
                                                text: primaryYearText(fact),
                                                style: valueStyle.copyWith(fontSize: 26, fontWeight: FontWeight.w700),
                                              ))
                                        : fact.value.isEmpty
                                        ? null
                                        : switch (fact.field) {
                                            'address' => CopyAddressValue(
                                              address: fact.value,
                                              style: valueStyle,
                                              icon: CupertinoIcons.doc_on_doc,
                                              iconColor: colors.secondaryLabel,
                                            ),
                                            'architect' => ArchitectNames(
                                              interactive:
                                                  house.architectHasWorks,
                                              exactCredit:
                                                  house.cityId != 'spb',
                                              architects: fact.value,
                                              style: valueStyle,
                                              accent: colors.accent,
                                              onOpen: (name) =>
                                                  GlassArchitectPage.open(
                                                    context,
                                                    name,
                                                    house: house.fullAddress,
                                                    city: house.cityId,
                                                  ),
                                            ),
                                            'purpose' => CardFactText(
                                              fact: fact,
                                              style: valueStyle,
                                              noteStyle: TextStyle(
                                                color: colors.secondaryLabel,
                                                fontSize: 14,
                                              ),
                                              accent: colors.accent,
                                            ),
                                            _ => null,
                                          },
                                  ),
                                ),
                              ),
                              if (house.photo case final photo?)
                                reveal(
                                  card.facts.length + 1,
                                  GlassHouseDetailRow(
                                    icon: CupertinoIcons.camera,
                                    title: 'Фото',
                                    value: photo.credit,
                                    content: PhotoAttribution(
                                      photo: photo,
                                      style: TextStyle(
                                        color: colors.label,
                                        fontSize: 17,
                                      ),
                                    ),
                                  ),
                                ),
                              PhotoReferencePanel(house: house),
                              ?card.completion,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (hasNearby)
                  Padding(
                    key: nearbyAnchor,
                    padding: EdgeInsets.fromLTRB(
                      16 + insets.left,
                      0,
                      16 + insets.right,
                      0,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: glassContentWidth,
                        ),
                        child: GlassSurroundings(house: house),
                      ),
                    ),
                  ),
              ],
            ),
            Positioned(
              top: insets.top + 14,
              left: insets.left + 16,
              child: GlassIconButton(
                icon: CupertinoIcons.chevron_back,
                label: 'Закрыть',
                onTap: () => Navigator.maybePop(context),
              ),
            ),
            if (hasNearby)
              Positioned(
                bottom: insets.bottom + 12,
                right: insets.right + 16,
                child: Pressable(
                  key: const ValueKey('house-jump-nearby'),
                  label: 'На карте — перейти к карте и соседним зданиям',
                  onTap: jump,
                  child: GlassSurface(
                    radius: 24,
                    minTint: .90,
                    blur: false,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.map,
                          size: 20,
                          color: colors.accent,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          'К карте',
                          style: TextStyle(
                            color: colors.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
