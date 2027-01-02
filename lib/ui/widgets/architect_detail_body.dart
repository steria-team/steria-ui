import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

import 'architect_biography.dart';
import 'architect_works.dart';
import 'press_feedback.dart';

/// The architect's content is identical in a page and an internal building
/// step. The host owns navigation and can observe this list's controller.
class ArchitectDetailBody extends StatelessWidget {
  const ArchitectDetailBody({
    super.key,
    required this.architect,
    required this.onChoose,
    this.city = 'spb',
    this.house,
    this.origin,
    this.scrollController,
    this.readGate,
  });

  final String architect, city;
  final String? house;
  final HouseData? origin;
  final ScrollController? scrollController;
  final ValueListenable<bool>? readGate;
  final ValueChanged<HouseData> onChoose;

  bool _isOrigin(HouseData work) {
    final from = origin;
    if (from == null || from.cityId != work.cityId) return false;
    if (from.featureId != null && work.featureId != null) {
      return from.featureId == work.featureId;
    }
    return from.legacyId != null && from.legacyId == work.legacyId;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = theme.extension<GlassColors>();
    final label = glass?.label ?? theme.colorScheme.onSurface;
    final muted = glass?.secondaryLabel ?? theme.colorScheme.onSurfaceVariant;
    final accent = glass?.accent ?? theme.colorScheme.primary;
    final separator = glass?.separator ?? theme.colorScheme.outlineVariant;
    final cities = context.watch<CityCubit?>();
    final cityName =
        cities?.cities.where((it) => it.id == city).firstOrNull?.name ??
        (city == 'spb' ? City.spb.name : '');
    final horizontal = MediaQuery.sizeOf(context).width <= 360 ? 18.0 : 20.0;
    final note = TextStyle(color: muted, fontSize: 13, height: 1.4);

    return ArchitectWorksLoader(
      key: ValueKey((city, architect)),
      architect: architect,
      city: city,
      builder: (context, snapshot, retry) {
        final loading = snapshot.connectionState != ConnectionState.done;
        final works = snapshot.data ?? const <HouseData>[];
        return ListView.builder(
          key: PageStorageKey(('architect', city, architect)),
          controller: scrollController,
          padding: EdgeInsets.fromLTRB(
            horizontal,
            12,
            horizontal,
            MediaQuery.paddingOf(context).bottom + 30,
          ),
          itemCount: 2 + (loading || snapshot.hasError ? 0 : works.length),
          itemBuilder: (context, index) {
            if (index == 0) {
              if (city == 'spb') {
                return ArchitectBiography(
                  architect: architect,
                  house: house ?? origin?.fullAddress,
                  detailPresentation: true,
                  readGate: readGate,
                  eyebrow: cityName,
                  frame: (child) => child,
                  color: label,
                  secondary: muted,
                  accent: accent,
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ArchitectDetailHeading(
                    name: architect,
                    city: cityName,
                    color: label,
                    secondary: muted,
                  ),
                  const SizedBox(height: 27),
                  Text(
                    sourceArchitectWarning,
                    style: note.copyWith(fontSize: 15),
                  ),
                ],
              );
            }
            if (index == 1) {
              return Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Divider(height: 1, thickness: .5, color: separator),
                    const SizedBox(height: 23),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            'Работы',
                            style: TextStyle(
                              color: label,
                              fontSize: 21,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -.3,
                            ),
                          ),
                        ),
                        if (!loading && !snapshot.hasError && works.isNotEmpty)
                          Text(
                            city == 'spb'
                                ? 'Зданий в базе: ${works.length}'
                                : 'Зданий с таким указанием: ${works.length}',
                            style: note,
                          ),
                      ],
                    ),
                    if (cityName.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(cityName, style: note),
                      ),
                    if (loading)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Row(
                          children: [
                            CupertinoActivityIndicator(color: muted),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text('Загружаем работы', style: note),
                            ),
                          ],
                        ),
                      )
                    else if (snapshot.hasError)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: retry,
                            style: TextButton.styleFrom(
                              foregroundColor: accent,
                              minimumSize: const Size(44, 44),
                            ),
                            child: const Text(
                              'Не удалось загрузить работы. Повторить',
                            ),
                          ),
                        ),
                      )
                    else if (works.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          city == 'spb'
                              ? 'Других работ в базе пока нет'
                              : 'Совпадений в источниках пока нет',
                          style: note.copyWith(fontSize: 15),
                        ),
                      ),
                  ],
                ),
              );
            }
            final work = works[index - 2];
            return SteriaPressable(
              key: ValueKey((
                'architect-work',
                work.cityId,
                work.featureId ?? work.legacyId,
                index,
              )),
              onTap: () => onChoose(work),
              scale: 1,
              highlight: true,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 16),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: separator, width: .5),
                  ),
                ),
                child: Row(
                  children: [
                    HouseThumbnail(
                      photo: work.photo,
                      radius: 15,
                      width: MediaQuery.textScalerOf(context).scale(16) >= 24
                          ? 65
                          : 76,
                      height: MediaQuery.textScalerOf(context).scale(16) >= 24
                          ? 82
                          : 94,
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            workTitle(work),
                            style: TextStyle(
                              color: label,
                              fontSize: 16,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (workSubtitle(
                                work,
                                accuracy: cities?.accuracy,
                                separator: '\n',
                              )
                              case final subtitle when subtitle.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(subtitle, style: note),
                            ),
                          if (_isOrigin(work))
                            Padding(
                              padding: const EdgeInsets.only(top: 7),
                              child: Text(
                                'Исходное здание',
                                style: note.copyWith(
                                  color: accent,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      CupertinoIcons.chevron_forward,
                      size: 17,
                      color: muted,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
