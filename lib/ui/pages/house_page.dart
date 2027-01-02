import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/building_detail_page.dart';
import 'package:steriaf/ui/widgets/building_sheet_card_presentation.dart';

class HousePage extends StatelessWidget {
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
  Widget build(BuildContext context)=>BuildingDetailPage(house:houseData,
    drawingFirst:drawingFirst,approximateFirst:approximateFirst,allowEntry:allowEntry,sheet:sheet);
}
