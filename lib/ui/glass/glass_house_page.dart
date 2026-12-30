import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';

import 'glass_surface.dart';
import 'glass_surroundings.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';

class GlassHousePage extends StatelessWidget {
  const GlassHousePage({super.key, required this.house, this.heroTag});

  final HouseData house;

  /// Set when the photo flies in from a card.
  final String? heroTag;

  static Future<void> open(
    BuildContext context,
    HouseData house, {
    String? heroTag,
  }) {
    return Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => GlassHousePage(house: house, heroTag: heroTag),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    final insets = MediaQuery.paddingOf(context);
    // Without a photo there is less to look at.
    final photoHeight = MediaQuery.sizeOf(context).height *
        (HousePicture.offered(house) ? 0.42 : 0.3);
    final rows = [
      (CupertinoIcons.map_pin_ellipse, 'Адрес', house.fullAddress),
      (CupertinoIcons.person_2, 'Архитекторы', house.architect ?? ''),
      (CupertinoIcons.calendar, 'Год постройки', house.year ?? ''),
      (CupertinoIcons.building_2_fill, 'Стиль', house.style ?? ''),
    ].where((row) => row.$3.isNotEmpty).toList();

    Widget photo() {
      final image = ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(36)),
        child: HousePicture(
          house: house,
          height: photoHeight,
          // In line with the button on the left.
          labelTop: insets.top + 22,
        ),
      );
      final tag = heroTag;
      return tag == null
          ? image
          : Hero(tag: tag, transitionOnUserGestures: true, child: image);
    }

    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            ListView(
              padding: EdgeInsets.only(bottom: insets.bottom + 32),
              children: [
                Stack(
                  children: [
                    photo(),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        16 + insets.left,
                        // The panel overlaps the photo so the glass shows it.
                        photoHeight - 64,
                        16 + insets.right,
                        0,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints:
                              const BoxConstraints(maxWidth: glassContentWidth),
                          child: GlassSurface(
                            radius: 32,
                            minTint: 0.3,
                            padding: const EdgeInsets.fromLTRB(22, 20, 22, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Semantics(
                                  header: true,
                                  child: Text(
                                    house.name,
                                    style: TextStyle(
                                      color: colors.label,
                                      fontSize: 28,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                for (final (i, row) in rows.indexed)
                                  Appear(
                                    order: i + 1,
                                    child: _DetailRow(
                                      icon: row.$1,
                                      title: row.$2,
                                      value: row.$3,
                                    ),
                                  ),
                                if (house.photo case final photo?)
                                  Appear(
                                    order: rows.length + 1,
                                    child: Pressable(
                                      onTap: () => launchUrl(photo.page),
                                      child: _DetailRow(
                                        icon: CupertinoIcons.camera,
                                        title: 'Фото',
                                        value: photo.credit,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                      16 + insets.left, 0, 16 + insets.right, 0),
                  child: Center(
                    child: ConstrainedBox(
                      constraints:
                          const BoxConstraints(maxWidth: glassContentWidth),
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
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 22, color: colors.accent),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style:
                        TextStyle(color: colors.secondaryLabel, fontSize: 13),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: TextStyle(color: colors.label, fontSize: 17),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
