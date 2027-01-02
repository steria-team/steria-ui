import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/building_detail_page.dart';
import 'package:steriaf/ui/widgets/building_sheet_card_presentation.dart';
import 'glass_house_morph.dart';
import 'glass_house_morph_route.dart';
import 'glass_route.dart';

class GlassHousePage extends StatelessWidget {
  const GlassHousePage({
    super.key,
    required this.house,
    this.heroTag,
    this.drawingFirst = false,
    this.approximateFirst = false,
    this.allowEntry = false,
    this.sheet,
  });

  final HouseData house;

  /// Set when the photo flies in from a card.
  final String? heroTag;

  /// Starts with the drawing even if there is a photo.
  final bool drawingFirst, approximateFirst, allowEntry;
  final BuildingSheetCardPresentation? sheet;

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
  Widget build(BuildContext context)=>BuildingDetailPage(house:house,heroTag:heroTag,
    drawingFirst:drawingFirst,approximateFirst:approximateFirst,allowEntry:allowEntry,sheet:sheet);
}
