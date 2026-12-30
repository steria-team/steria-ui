import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';
import 'package:steriaf/ui/widgets/copy_address.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/osm_evidence_panel.dart';
import 'package:steriaf/ui/widgets/house_section_scroll.dart';
import 'package:steriaf/ui/widgets/photo_attribution.dart';
import 'package:steriaf/ui/widgets/photo_lookup_scope.dart';
import 'package:steriaf/ui/widgets/house_purpose.dart';
import 'package:steriaf/ui/widgets/feature_house_loader.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';
import 'package:steriaf/ui/widgets/metropolis_house_loader.dart';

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
  });

  final HouseData house;

  /// Set when the photo flies in from a card.
  final String? heroTag;

  /// Starts with the drawing even if there is a photo.
  final bool drawingFirst, approximateFirst;

  /// The panel overlaps the picture so the glass shows it.
  static const _overlap = 64.0;

  static const _addressIcon = CupertinoIcons.map_pin_ellipse;

  static Future<void> open(
    BuildContext context,
    HouseData house, {
    String? heroTag,
    bool drawingFirst = false,
    bool approximateFirst = false,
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
  Widget build(BuildContext context) {
    if (house.metropolis && house.featureId != null) {
      return MetropolisHouseLoader(
        seed: house,
        deferInitialLoad: houseMorphEnabled(context, heroTag),
        builder: (context, data, panel) => _content(context, data, panel),
      );
    }
    if (house.cityId == 'samui' && house.featureId != null) {
      return FeatureHouseLoader(
        seed: house,
        deferInitialLoad: houseMorphEnabled(context, heroTag),
        builder: _content,
      );
    }
    return _content(context, house, null);
  }

  Widget _content(
    BuildContext context,
    HouseData house,
    Widget? research, [
    Widget? readStatus,
  ]) => HouseSectionScroll(
    builder: (context, scroll, nearbyAnchor, jump) => _scrollContent(
      context,
      house,
      research,
      readStatus,
      scroll,
      nearbyAnchor,
      jump,
    ),
  );

  Widget _scrollContent(
    BuildContext context,
    HouseData house,
    Widget? research,
    Widget? readStatus,
    ScrollController scroll,
    GlobalKey nearbyAnchor,
    VoidCallback jump,
  ) {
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
    // Without a photo there is less to look at.
    final photoLookup =
        PhotoLookupScope.of(context)?.showHeader == true && house.photo == null;
    final photoHeight = photoLookup
        ? 224.0 + _overlap + insets.top + 32
        : house.metropolis && !HousePicture.offered(house)
        ? 146.0
        : MediaQuery.sizeOf(context).height *
              (HousePicture.offered(house) ? 0.42 : 0.3);
    final samui = house.cityId != 'spb';
    String show(String? value) => value?.isNotEmpty == true
        ? value!
        : samui || house.hasCanonicalFacts
        ? 'Пока неизвестно'
        : '';
    final rows = [
      (_addressIcon, 'Адрес', show(house.fullAddress), null),
      (
        CupertinoIcons.person_2,
        'Архитекторы',
        show(house.architect),
        house.architect?.isNotEmpty != true
            ? null
            : ArchitectNames(
                interactive:
                    house.cityId == 'spb' || house.sourcedArchitectCredit,
                exactCredit: house.cityId != 'spb',
                architects: house.architect ?? '',
                style: TextStyle(color: colors.label, fontSize: 17),
                accent: colors.accent,
                onOpen: (name) => GlassArchitectPage.open(
                  context,
                  name,
                  house: house.fullAddress,
                  city: house.cityId,
                ),
              ),
      ),
      (CupertinoIcons.calendar, 'Год постройки', show(house.year), null),
      (CupertinoIcons.building_2_fill, 'Стиль', show(house.style), null),
    ].where((row) => row.$3.isNotEmpty).toList();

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
                  allowApproximate:
                      house.cityId == 'spb' ||
                      context.watch<CityCubit>().state.id == house.cityId,
                  allowDrawings:
                      house.cityId == 'spb' ||
                      (context.watch<CityCubit>().state.id == house.cityId &&
                          (house.metropolis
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
                              Semantics(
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
                              if (house.accuracy('name') case final accuracy?)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: FactAccuracyBadge(
                                    field: 'Название',
                                    fact: accuracy,
                                  ),
                                )
                              else if (house.fact('name')?.needsLabel == true)
                                ResearchProvenance(fact: house.fact('name')),
                              readStatus ?? const SizedBox(height: 14),
                              const ReviewedPlaceSummary(),
                              if (house.approximateAvailabilityNotice
                                  case final String notice)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  child: Text(notice),
                                ),
                              ...placeAwareBuildingRows(context, house, [
                                if (samui)
                                  GlassHouseDetailRow(
                                    icon: CupertinoIcons.info,
                                    title: 'Назначение',
                                    value: show(house.purpose?.now),
                                    provenance: house.fact('purpose'),
                                    accuracy: house.accuracy('purpose'),
                                  )
                                else
                                  HousePurposeView(
                                    house: house,
                                    style: TextStyle(
                                      color: colors.label,
                                      fontSize: 17,
                                    ),
                                    noteStyle: TextStyle(
                                      color: colors.secondaryLabel,
                                      fontSize: 14,
                                    ),
                                    accent: colors.accent,
                                    canonicalRow: (field, content, accuracy) =>
                                        reveal(
                                          1,
                                          GlassHouseDetailRow(
                                            icon: field == 'purpose'
                                                ? CupertinoIcons.info
                                                : CupertinoIcons.clock,
                                            title: field == 'purpose'
                                                ? 'Назначение'
                                                : 'Первоначальное назначение',
                                            value:
                                                accuracy.value ??
                                                'Пока неизвестно',
                                            content: content,
                                            accuracy: accuracy,
                                          ),
                                        ),
                                    row: (content) => reveal(
                                      1,
                                      GlassHouseDetailRow(
                                        icon: CupertinoIcons.info,
                                        title: 'Назначение',
                                        provenance: house.fact('purpose'),
                                        accuracy: house.accuracy('purpose'),
                                        value: '',
                                        content: content,
                                      ),
                                    ),
                                  ),
                                if (samui &&
                                    (house.hasCanonicalFacts ||
                                        house.purpose?.was.isNotEmpty == true ||
                                        context
                                                .watch<CityCubit>()
                                                .state
                                                .purposeSearchEnabled ==
                                            true))
                                  GlassHouseDetailRow(
                                    icon: CupertinoIcons.clock,
                                    title: 'Первоначальное назначение',
                                    value: show(house.purpose?.was),
                                    provenance: house.fact('original_purpose'),
                                    accuracy: house.accuracy(
                                      'original_purpose',
                                    ),
                                  ),
                                for (final (i, row) in rows.indexed)
                                  reveal(
                                    i + 1,
                                    row.$1 == _addressIcon &&
                                            house.fullAddress.isNotEmpty
                                        ? GlassHouseDetailRow(
                                            icon: row.$1,
                                            title: row.$2,
                                            value: row.$3,
                                            provenance: house.fact('address'),
                                            accuracy: house.accuracy('address'),
                                            content: CopyAddressValue(
                                              address: row.$3,
                                              style: TextStyle(
                                                color: colors.label,
                                                fontSize: 17,
                                              ),
                                              icon: CupertinoIcons.doc_on_doc,
                                              iconColor: colors.secondaryLabel,
                                            ),
                                          )
                                        : GlassHouseDetailRow(
                                            icon: row.$1,
                                            title: row.$2,
                                            value: row.$3,
                                            provenance: house.fact(
                                              switch (row.$2) {
                                                'Год постройки' => 'years',
                                                'Архитекторы' => 'architect',
                                                'Стиль' => 'style',
                                                'Адрес' => 'address',
                                                _ => '',
                                              },
                                            ),
                                            accuracy: house.accuracy(
                                              switch (row.$2) {
                                                'Год постройки' => 'years',
                                                'Архитекторы' => 'architect',
                                                'Стиль' => 'style',
                                                'Адрес' => 'address',
                                                _ => '',
                                              },
                                            ),
                                            content:
                                                morph &&
                                                    row.$2 == 'Год постройки' &&
                                                    house.year?.isNotEmpty ==
                                                        true
                                                ? GlassHouseMorphText(
                                                    identity: morphIdentity,
                                                    part: 'year',
                                                    text: row.$3,
                                                    style: TextStyle(
                                                      color: colors.label,
                                                      fontSize: 17,
                                                    ),
                                                  )
                                                : row.$4,
                                          ),
                                  ),
                              ]),
                              if (house.photo case final photo?)
                                reveal(
                                  rows.length + 1,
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
                              if (research != null) research,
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
