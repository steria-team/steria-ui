import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/data/featured_houses.dart';

typedef SurroundingsBuilder = Widget Function(
  BuildContext context,
  AsyncSnapshot<HouseSurroundings> snapshot,
  VoidCallback retry,
);

/// A lazy map's one GET is retained by the owning route, not global state.
/// Retrying is an explicit user action that replaces the memoized request.
class HouseSurroundingsMemo {
  Future<HouseSurroundings>? _future;

  Future<HouseSurroundings> read(Future<HouseSurroundings> Function() load) =>
      _future ??= load();

  Future<HouseSurroundings> retry(Future<HouseSurroundings> Function() load) =>
      _future = load();
}

/// Loads the neighbours of [house] for the pages of both designs.
class HouseSurroundingsLoader extends StatefulWidget {
  const HouseSurroundingsLoader({
    super.key,
    required this.house,
    required this.builder,
    this.memo,this.readGate,
  });

  final HouseData house;
  final SurroundingsBuilder builder;
  final HouseSurroundingsMemo? memo;
  final ValueListenable<bool>? readGate;

  @override
  State<HouseSurroundingsLoader> createState() =>
      _HouseSurroundingsLoaderState();
}

class _HouseSurroundingsLoaderState extends State<HouseSurroundingsLoader> {
  Future<HouseSurroundings>? _future;
  @override void initState(){
    super.initState();widget.readGate?.addListener(_gateChanged);
    _readIfAllowed();
  }
  void _readIfAllowed(){
    if(widget.readGate?.value != false && _future==null){
      final future=widget.memo?.read(_load)??_load();
      // A gate listener may start before FutureBuilder attaches next frame.
      // Handle early failure while retaining the original error for the UI.
      future.ignore();_future=future;
    }
  }
  void _gateChanged(){
    if(widget.readGate?.value != false && _future==null && mounted) setState(_readIfAllowed);
  }
  @override void dispose(){widget.readGate?.removeListener(_gateChanged);super.dispose();}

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

  @override
  void didUpdateWidget(covariant HouseSurroundingsLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(oldWidget.readGate!=widget.readGate){
      oldWidget.readGate?.removeListener(_gateChanged);widget.readGate?.addListener(_gateChanged);
    }
    if(oldWidget.memo!=widget.memo)_future=null;
    _readIfAllowed();
  }

  void _retry(){
    if(widget.readGate?.value==false)return;
    setState((){final future=widget.memo?.retry(_load)??_load();future.ignore();_future=future;});
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _future,
    builder: (context, snapshot) => widget.builder(context, snapshot, _retry),
  );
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
