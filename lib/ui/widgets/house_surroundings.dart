import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/data/featured_houses.dart';

typedef SurroundingsBuilder = Widget Function(
  BuildContext context,
  AsyncSnapshot<HouseSurroundings> snapshot,
  VoidCallback retry,
);

/// Loads the neighbours of [house] for the pages of both designs.
class HouseSurroundingsLoader extends StatefulWidget {
  const HouseSurroundingsLoader({
    super.key,
    required this.house,
    required this.builder,
  });

  final HouseData house;
  final SurroundingsBuilder builder;

  @override
  State<HouseSurroundingsLoader> createState() =>
      _HouseSurroundingsLoaderState();
}

class _HouseSurroundingsLoaderState extends State<HouseSurroundingsLoader>
    with AutomaticKeepAliveClientMixin<HouseSurroundingsLoader> {
  late Future<HouseSurroundings> _future = _load();

  // A compact card may briefly lay out this lazy section while aligning a
  // sticky jump. Keep its exact request and scroll result for this card,
  // rather than discarding the future and issuing a second read.
  @override
  bool get wantKeepAlive => true;

  Future<HouseSurroundings> _load() async {
    final found = await HouseRepository().surroundings(widget.house);
    return HouseSurroundings(
      house: found.house,
      nearby: [
        for (final item in found.nearby)
          NearbyHouse(house: withPhoto(item.house), distance: item.distance),
      ],
    );
  }

  void _retry() => setState(() {
    _future = _load();
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder(
      future: _future,
      builder: (context, snapshot) => widget.builder(context, snapshot, _retry),
    );
  }
}

/// Where the building is: from the page itself or from the backend.
HouseData? locatedHouse(HouseData house, HouseSurroundings? found) => [
  house,
  ?found?.house,
].where((it) => it.lat != null && it.lon != null).firstOrNull;

/// «Малая Конюшенная улица, 14 · 42 м»
String nearbySubtitle(NearbyHouse item) {
  final distance = item.distance < 1000
      ? '${item.distance} м'
      : '${(item.distance / 1000).toStringAsFixed(1).replaceFirst('.', ',')} км';
  final unnamed = item.house.name == item.house.address;
  return unnamed || item.house.shortAddress.isEmpty
      ? distance
      : '${item.house.shortAddress} · $distance';
}

String nearbyTitle(NearbyHouse item) => item.house.name == item.house.address
    ? item.house.shortAddress
    : item.house.name;
