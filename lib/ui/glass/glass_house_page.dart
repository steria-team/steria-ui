import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';
import 'package:steriaf/ui/widgets/copy_address.dart';
import 'package:steriaf/ui/widgets/house_illustration.dart';
import 'package:steriaf/ui/widgets/house_purpose.dart';

import 'glass_architect_page.dart';
import 'glass_surface.dart';
import 'glass_surroundings.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';

class GlassHousePage extends StatelessWidget {
  const GlassHousePage({super.key, required this.house, this.heroTag, this.drawingFirst = false});

  final HouseData house;

  /// Set when the photo flies in from a card.
  final String? heroTag;

  /// Starts with the drawing even if there is a photo.
  final bool drawingFirst;

  /// The panel overlaps the picture so the glass shows it.
  static const _overlap = 64.0;

  static const _addressIcon = CupertinoIcons.map_pin_ellipse;

  static Future<void> open(
    BuildContext context,
    HouseData house, {
    String? heroTag,
    bool drawingFirst = false,
  }) {
    return Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => GlassHousePage(
          house: house,
          heroTag: heroTag,
          drawingFirst: drawingFirst,
        ),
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
      (_addressIcon, 'Адрес', house.fullAddress, null),
      (
        CupertinoIcons.person_2,
        'Архитекторы',
        house.architect ?? '',
        ArchitectNames(
          interactive: house.cityId == 'spb',
          architects: house.architect ?? '',
          style: TextStyle(color: colors.label, fontSize: 17),
          accent: colors.accent,
          onOpen: (name) => GlassArchitectPage.open(
            context,
            name,
            house: house.fullAddress,
          ),
        ),
      ),
      (CupertinoIcons.calendar, 'Год постройки', house.year ?? '', null),
      (CupertinoIcons.building_2_fill, 'Стиль', house.style ?? '', null),
    ].where((row) => row.$3.isNotEmpty).toList();

    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            ListView(
              padding: EdgeInsets.only(bottom: insets.bottom + 32),
              children: [
                    HousePicture(
                      house: house,
                      height: photoHeight,
                      heroTag: heroTag,
                      radius: const BorderRadius.vertical(
                          bottom: Radius.circular(36)),
                      // In line with the button on the left.
                      topInset: insets.top + 15,
                      bottomInset: _overlap + 12,
                      overlap: _overlap,
                      drawingFirst: drawingFirst,
                      panel: Padding(
                      padding: EdgeInsets.fromLTRB(
                        16 + insets.left,
                        0,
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
                                HousePurposeView(
                                  house: house,
                                  style: TextStyle(
                                    color: colors.label,
                                    fontSize: 17,
                                  ),
                                  noteStyle: TextStyle(
                                    color: colors.secondaryLabel,
                                    fontSize: 14,
                                  ),
                                  accent: colors.accent,
                                  row: (content) => Appear(
                                    order: 1,
                                    child: _DetailRow(
                                      icon: CupertinoIcons.info,
                                      title: 'Назначение',
                                      value: '',
                                      content: content,
                                    ),
                                  ),
                                ),
                                for (final (i, row) in rows.indexed)
                                  Appear(
                                    order: i + 1,
                                    child: row.$1 == _addressIcon
                                        ? Pressable(
                                            onTap: () =>
                                                copyAddress(context, row.$3),
                                            child: _DetailRow(
                                              icon: row.$1,
                                              title: row.$2,
                                              value: row.$3,
                                              trailing: CupertinoIcons
                                                  .doc_on_doc,
                                            ),
                                          )
                                        : _DetailRow(
                                            icon: row.$1,
                                            title: row.$2,
                                            value: row.$3,
                                            content: row.$4,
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
                    ),
                if (house.cityId == 'spb')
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
    this.content,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String value;

  /// Shown instead of [value] when it has parts to tap.
  final Widget? content;

  /// Tells what a tap on the row does.
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    final row = Padding(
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
                content ??
                    Text(
                      value,
                      style: TextStyle(color: colors.label, fontSize: 17),
                    ),
              ],
            ),
          ),
          if (trailing case final trailing?) ...[
            const SizedBox(width: 12),
            Icon(trailing, size: 18, color: colors.secondaryLabel),
          ],
        ],
      ),
    );
    // The names to tap stay separate for screen readers.
    return content == null ? MergeSemantics(child: row) : row;
  }
}
