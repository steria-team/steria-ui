import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/house_map.dart';
import 'package:steriaf/ui/widgets/house_surroundings.dart';
import 'package:steriaf/ui/widgets/sheet_nearby_list.dart';

import 'glass_house_page.dart';
import 'glass_surface.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';

/// The map and the list of the nearest buildings on the page of a house.
class GlassSurroundings extends StatelessWidget {
  const GlassSurroundings({super.key, required this.house,this.sheetOpen,this.memo,this.readGate});

  final HouseData house;
  final ValueChanged<HouseData>? sheetOpen;
  final HouseSurroundingsMemo? memo;
  final ValueListenable<bool>? readGate;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    void open(HouseData house){
      if(sheetOpen!=null){sheetOpen!(house);return;}
      GlassHousePage.open(context,house);
    }

    return HouseSurroundingsLoader(
      house: house,
      memo:memo,readGate:readGate,
      builder: (context, snapshot, retry) {
        final loading = snapshot.connectionState != ConnectionState.done;
        final located = locatedHouse(house, snapshot.data);
        final nearby = snapshot.data?.nearby ?? const <NearbyHouse>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (loading || located != null) ...[
              if (sheetOpen != null) const SheetNearbyTitle() else const _Title('На карте'),
              GlassSurface(
                radius: 28,
                blur: false,
                child: loading
                    ? SizedBox(
                        height: HouseMap.height,
                        child: Center(
                          child: CupertinoActivityIndicator(
                            radius: 14,
                            color: colors.label,
                          ),
                        ),
                      )
                    : HouseMap(
                        house: located!,
                        nearby: nearby,
                        accent: colors.accent,
                        onOpen: open,
                        sheet: sheetOpen != null,
                      ),
              ),
            ] else if (!snapshot.hasError) ...[
              if (sheetOpen != null) const SheetNearbyTitle() else const _Title('На карте'),
              GlassSurface(
                radius: 24,
                blur: false,
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Местоположение пока неизвестно.',
                  style: TextStyle(color: colors.secondaryLabel, fontSize: 15),
                ),
              ),
            ],
            if (snapshot.hasError && !loading)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Pressable(
                  onTap: retry,
                  child: Text(
                    'Не удалось загрузить соседние здания. Повторить',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.accent, fontSize: 15),
                  ),
                ),
              ),
            if (nearby.isNotEmpty && sheetOpen != null)
              SheetNearbyList(nearby: nearby, accent: colors.accent, onOpen: open)
            else if (nearby.isNotEmpty)
              GlassNearbyList(
                nearby: nearby,
                onOpen: open,
                showDistanceNote: true,
              ),
          ],
        );
      },
    );
  }
}

/// Reuses the actual nearest-building rows in contexts with local data.
class GlassNearbyList extends StatelessWidget {
  const GlassNearbyList({
    super.key,
    required this.nearby,
    required this.onOpen,
    this.topSpace = 26,
    this.showDistanceNote = false,
  });
  final List<NearbyHouse> nearby;
  final ValueChanged<HouseData> onOpen;
  final double topSpace;
  final bool showDistanceNote;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Title('Рядом', topSpace: topSpace),
      if (showDistanceNote)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            'Расстояния по прямой',
            style: TextStyle(
              color: GlassColors.of(context).secondaryLabel,
              fontSize: 12,
            ),
          ),
        ),
      GlassSurface(
        radius: 28,
        blur: false,
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            for (final (i, item) in nearby.indexed)
              _NearbyRow(
                number: i + 1,
                item: item,
                onTap: () => onOpen(item.house),
              ),
          ],
        ),
      ),
    ],
  );
}

class _Title extends StatelessWidget {
  const _Title(this.text, {this.topSpace = 26});

  final String text;
  final double topSpace;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(4, topSpace, 4, 12),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: TextStyle(
          color: GlassColors.of(context).label,
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class _NearbyRow extends StatelessWidget {
  const _NearbyRow({
    required this.number,
    required this.item,
    required this.onTap,
  });

  final int number;
  final NearbyHouse item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return Pressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            HouseNumber(number, color: colors.accent),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    nearbyTitle(item),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.label,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    nearbySubtitle(item),
                    style: TextStyle(
                      color: colors.secondaryLabel,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              CupertinoIcons.chevron_forward,
              size: 18,
              color: colors.secondaryLabel,
            ),
          ],
        ),
      ),
    );
  }
}
