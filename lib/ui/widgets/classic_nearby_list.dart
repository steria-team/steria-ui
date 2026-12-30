import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/house_map.dart';
import 'package:steriaf/ui/widgets/house_surroundings.dart';

/// The actual classic list of nearest buildings; no fetch or navigation here.
class ClassicNearbyList extends StatelessWidget {
  const ClassicNearbyList({
    super.key,
    required this.nearby,
    required this.onOpen,
    this.topSpace = 24,
    this.showDistanceNote = false,
  });
  final List<NearbyHouse> nearby;
  final ValueChanged<HouseData> onOpen;
  final double topSpace;
  final bool showDistanceNote;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: topSpace),
        const Text(
          'Рядом',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        if (showDistanceNote)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: Text(
              'Расстояния по прямой',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ),
        for (final (i, item) in nearby.indexed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: HouseNumber(i + 1, color: accent),
            title: Text(
              nearbyTitle(item),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(nearbySubtitle(item)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => onOpen(item.house),
          ),
      ],
    );
  }
}
