import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/widgets/city_controls.dart';
import 'package:steriaf/ui/widgets/city_map_page.dart';
import 'package:steriaf/ui/widgets/samui_feed.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';
import 'package:steriaf/ui/widgets/house_image.dart';

import 'frosted_photo.dart';
import 'glass_house_page.dart';
import 'glass_house_morph.dart';
import 'glass_search_bar.dart';
import 'glass_theme.dart';
import 'glass_surface.dart';
import 'glass_widgets.dart';

class GlassHomePage extends StatelessWidget {
  const GlassHomePage({super.key});

  /// Cards that come in with an animation; the others are scrolled to.
  static const _onFirstScreen = 3;

  static Widget _card(int i, HouseData house) => RepaintBoundary(
    child: _HouseCard(
      house: house,
      photo: house.photo!,
      heroTag: houseMorphIdentity(house),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return BlocListener<HouseBloc, HouseState>(
      listener: (context, state) {
        final house = state.houseData;
        if (context.read<NavigatorBloc>().state == SteriaDestination.search &&
            state is SetHouseState &&
            house != null &&
            context.read<CityCubit>().state.id == house.cityId) {
          if (house.cityId != 'spb') {
            openCitySearchResult(context, house, (value) async {
              final cities = context.read<CityCubit>();
              await GlassHousePage.open(context, value);
              cities.notifyFeedChanged();
            });
          } else {
            GlassHousePage.open(context, house);
          }
        }
      },
      child: Stack(
        children: [
          Positioned.fill(child: _houses(context)),
          const Positioned.fill(child: GlassSearchBar()),
        ],
      ),
    );
  }

  Widget _houses(BuildContext context) => GlassPage(
    title: 'Поиск',
    bottomSpace: GlassSearchBar.height + GlassSearchBar.gap,
    children: [
      const CityControls(),
      if (context.watch<CityCubit>().state.id != 'spb')
        const Text('Выберите объект на карте или воспользуйтесь поиском.')
      else
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Semantics(
            header: true,
            child: Text(
              'Здания Петербурга',
              style: TextStyle(
                color: GlassColors.of(context).label,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      if (context.watch<CityCubit>().state.id != 'spb')
        SamuiFeed(
          key: ValueKey('feed-${context.watch<CityCubit>().state.id}'),
          cityId: context.watch<CityCubit>().state.id,
          card: (context, house) => _HouseCard(
            house: house,
            photo: house.photo,
            heroTag: houseMorphIdentity(house),
            key: ValueKey(house.featureId),
          ),
        ),
      if (context.watch<CityCubit>().state.id == 'spb')
        for (final (i, house) in featuredHouses.indexed)
          if (i < _onFirstScreen)
            Appear(order: i, child: _card(i, house))
          else
            _card(i, house),
    ],
  );
}

class _HouseCard extends StatelessWidget {
  const _HouseCard({
    super.key,
    required this.house,
    required this.photo,
    required this.heroTag,
  });

  final HouseData house;
  final HousePhoto? photo;
  final String? heroTag;

  static const _maxPhotoHeight = 320.0;
  static const _inset = 10.0;
  static const _minTint = 0.25;

  // The current server is authoritative. Legacy dataset rows continue to
  // display their stored year, but never synthesize one from a map label.
  String get _year {
    final year = house.year?.trim() ?? '';
    if (year.isEmpty || !house.hasCanonicalFacts) return year;
    final fact = house.accuracy('years')!;
    return fact.value != null &&
            const {
              BuildingFactConfidence.verified,
              BuildingFactConfidence.sourceReported,
              BuildingFactConfidence.aiFound,
            }.contains(fact.confidence)
        ? year
        : '';
  }

  Widget? _factStatus(BuildContext context) {
    if (house.buildingFacts.values.any((fact) => fact.conflict)) {
      return Text(
        'Есть разночтения в сведениях',
        style: TextStyle(
          color: GlassColors.of(context).secondaryLabel,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      );
    }
    if (house.hasAiFound) return const AiFoundBadge();
    if (house.hasSourceReported) return const SourceReportedBadge();
    return null;
  }

  Future<void> _open(BuildContext context) async {
    final cities = context.read<CityCubit>();
    await GlassHousePage.open(
      context,
      house,
      heroTag: photo != null ? heroTag : null,
    );
    if (house.cityId != 'spb') cities.notifyFeedChanged();
  }

  Widget _metadata(BuildContext context, {required bool stacked}) {
    final colors = GlassColors.of(context);
    final title = GlassHouseMorphText(
      identity: heroTag,
      part: 'title',
      text: house.name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: colors.label,
        fontSize: 19,
        fontWeight: FontWeight.w700,
      ),
    );
    final date = GlassHouseMorphText(
      identity: heroTag,
      part: 'year',
      text: _year,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: colors.label,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
    );
    final lines = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title,
        if (house.address.isNotEmpty) ...[
          const SizedBox(height: 2),
          GlassHouseMorphReveal(
            identity: heroTag,
            source: true,
            child: Text(
              house.address,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colors.label, fontSize: 15),
            ),
          ),
        ],
        if (stacked && _year.isNotEmpty) ...[const SizedBox(height: 4), date],
      ],
    );
    return stacked
        ? lines
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: lines),
              if (_year.isNotEmpty) ...[
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 94),
                  child: date,
                ),
              ],
            ],
          );
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    final factStatus = _factStatus(context);
    final semanticLabel = [
      house.name,
      if (house.address.isNotEmpty && house.address != house.name)
        house.address,
      if (_year.isNotEmpty) _year,
      if (photo == null) 'Фото пока нет',
    ].join(', ');
    if (photo == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Pressable(
          label: semanticLabel,
          onTap: () => _open(context),
          child: GlassSurface(
            radius: 24,
            minTint: .55,
            blur: false,
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    CupertinoIcons.building_2_fill,
                    color: colors.accent,
                    size: 30,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _metadata(context, stacked: true),
                      const SizedBox(height: 6),
                      Text(
                        'Фото пока нет',
                        style: TextStyle(
                          color: colors.secondaryLabel,
                          fontSize: 12,
                        ),
                      ),
                      if (factStatus != null) ...[
                        const SizedBox(height: 4),
                        factStatus,
                      ],
                    ],
                  ),
                ),
                Icon(
                  CupertinoIcons.chevron_right,
                  color: colors.secondaryLabel,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      );
    }
    final morphIdentity = heroTag;
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: HouseImage(photo: photo),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Pressable(
        label: semanticLabel,
        onTap: () => _open(context),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final photoHeight = math.min(
              _maxPhotoHeight,
              constraints.maxWidth * .75,
            );
            // With accessibility text scaling, do not cover the entire photo
            // with four text lines. Keep the same sibling morph endpoints.
            final separate = MediaQuery.textScalerOf(context).scale(19) > 25;
            final photoView = morphIdentity != null
                ? GlassHousePhotoHero(
                    identity: morphIdentity,
                    photo: photo!,
                    radius: BorderRadius.circular(32),
                  )
                : image;
            final panel = GlassHouseMorphPanel(
              identity: morphIdentity,
              radius: 24,
              shadow: false,
              minTint: separate ? .78 : _minTint,
              blur: false,
              backdrop: separate
                  ? null
                  : FrostedPhoto(
                      image: houseImage(photo!),
                      photoHeight: photoHeight,
                      inset: _inset,
                      minTint: _minTint,
                    ),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: _metadata(context, stacked: separate),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  key: const ValueKey('discover-card-photo'),
                  height: photoHeight,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      photoView,
                      if (!separate)
                        Positioned(
                          left: _inset,
                          right: _inset,
                          bottom: _inset,
                          child: panel,
                        ),
                    ],
                  ),
                ),
                if (separate)
                  Padding(padding: const EdgeInsets.only(top: 6), child: panel),
                if (factStatus != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 5, 10, 0),
                    child: GlassHouseMorphReveal(
                      identity: morphIdentity,
                      source: true,
                      child: factStatus,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
