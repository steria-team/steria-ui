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
  });
  final List<NearbyHouse> nearby;
  final ValueChanged<HouseData> onOpen;
  final double topSpace;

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
