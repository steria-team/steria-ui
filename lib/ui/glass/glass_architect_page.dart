import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';

import 'package:steriaf/ui/widgets/architect_detail_body.dart';
import 'package:steriaf/ui/widgets/building_sheet_controls.dart';
import 'package:steriaf/ui/widgets/route_escape_back.dart';

import 'glass_house_page.dart';
import 'glass_route.dart';

/// All buildings of one architect.
class GlassArchitectPage extends StatelessWidget {
  const GlassArchitectPage({
    super.key,
    required this.architect,
    this.house,
    this.origin,
    this.city = 'spb',
  });

  final String architect;
  final String city;

  /// Address of the building that the page was opened from.
  final String? house;
  final HouseData? origin;

  static Future<void> open(
    BuildContext context,
    String architect, {
    String? house,
    HouseData? origin,
    String city = 'spb',
  }) => Navigator.of(context).push(
    GlassRoute(
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      builder: (_) => GlassArchitectPage(
        architect: architect,
        house: house,
        city: city,
        origin: origin,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => RouteEscapeBack(
    child: Scaffold(
      backgroundColor: BuildingSheetMetrics.page(context),
      body: Column(
        children: [
          BuildingDetailHeader(
            title: 'Архитектор',
            backLabel: 'Назад к зданию',
            onBack: () => Navigator.maybePop(context),
          ),
          Expanded(
            child: ArchitectDetailBody(
              architect: architect,
              city: city,
              house: house,
              origin: origin,
              onChoose: (work) => GlassHousePage.open(context, work),
            ),
          ),
        ],
      ),
    ),
  );
}
