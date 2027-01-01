import 'package:steriaf/bloc/city/city.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/architect_biography.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';

import 'glass_house_page.dart';
import 'glass_surface.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';
import 'glass_route.dart';

/// All buildings of one architect.
class GlassArchitectPage extends StatelessWidget {
  const GlassArchitectPage({
    super.key,
    required this.architect,
    this.house,
    this.city = 'spb',
  });

  final String architect;
  final String city;

  /// Address of the building that the page was opened from.
  final String? house;

  static Future<void> open(
    BuildContext context,
    String architect, {
    String? house,
    String city = 'spb',
  }) => Navigator.of(context).push(
    GlassRoute(
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      builder: (_) =>
          GlassArchitectPage(architect: architect, house: house, city: city),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    Widget note(String text) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        text,
        style: TextStyle(color: colors.secondaryLabel, fontSize: 15),
      ),
    );

    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: ArchitectWorksLoader(
          architect: architect,
          city: city,
          builder: (context, snapshot, retry) {
            final loading = snapshot.connectionState != ConnectionState.done;
            final works = snapshot.data ?? const <HouseData>[];
            return GlassPage(
              title: architect,
              onBack: () => Navigator.maybePop(context),
              children: [
                if (city != 'spb')
                  note(sourceArchitectWarning)
                else
                  ArchitectBiography(
                    architect: architect,
                    house: house,
                    color: colors.label,
                    secondary: colors.secondaryLabel,
                    accent: colors.accent,
                    frame: (child) => Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: GlassSurface(
                        radius: 26,
                        blur: false,
                        shadow: false,
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                        child: SizedBox(width: double.infinity, child: child),
                      ),
                    ),
                  ),
                if (loading)
                  Padding(
                    padding: const EdgeInsets.only(top: 80),
                    child: CupertinoActivityIndicator(
                      radius: 14,
                      color: colors.label,
                    ),
                  )
                else if (snapshot.hasError)
                  Pressable(
                    onTap: retry,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'Не удалось загрузить работы. Повторить',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.accent, fontSize: 15),
                      ),
                    ),
                  )
                else if (works.isEmpty)
                  note(
                    city == 'spb'
                        ? 'Других работ в базе пока нет'
                        : 'Совпадений в источниках пока нет',
                  )
                else ...[
                  note(
                    city == 'spb'
                        ? 'Зданий в базе: ${works.length}'
                        : 'Зданий с таким указанием: ${works.length}',
                  ),
                  const SizedBox(height: 14),
                  for (final house in works) _WorkRow(house: house),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _WorkRow extends StatelessWidget {
  const _WorkRow({required this.house});

  final HouseData house;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        onTap: () => GlassHousePage.open(context, house),
        child: GlassSurface(
          radius: 26,
          blur: false,
          shadow: false,
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              HouseThumbnail(photo: house.photo),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      workTitle(house),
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
                      workSubtitle(house,accuracy:context.watch<CityCubit?>()?.accuracy),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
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
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}
