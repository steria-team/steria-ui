import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';

import 'house_map.dart';
import 'house_surroundings.dart';
import 'sheet_fact_group.dart';

/// The heading over the map in the full building card.
class SheetNearbyTitle extends StatelessWidget {
  const SheetNearbyTitle({super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 12),
    child: Semantics(header: true, child: const Text('На карте и рядом',
      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))));
}

/// The nearest buildings as rows of the same list as the facts.
class SheetNearbyList extends StatelessWidget {
  const SheetNearbyList({super.key, required this.nearby, required this.accent, required this.onOpen});
  final List<NearbyHouse> nearby;
  final Color accent;
  final ValueChanged<HouseData> onOpen;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SheetFactGroup(children: [
        for (final (index, item) in nearby.indexed) ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 2),
          leading: HouseNumber(index + 1, color: accent),
          title: Text(nearbyTitle(item), maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(nearbySubtitle(item)),
          trailing: const Icon(Icons.chevron_right, size: 20),
          onTap: () => onOpen(item.house)),
      ]),
      Padding(padding: const EdgeInsets.only(top: 6), child: Text('Расстояния по прямой',
        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant))),
    ]));
}
