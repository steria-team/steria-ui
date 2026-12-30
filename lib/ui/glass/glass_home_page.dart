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

  static const _height = 280.0;
  static const _inset = 10.0;
  static const _minTint = 0.25;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    if (house.metropolis && photo == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Pressable(
          onTap: () => GlassHousePage.open(context, house),
          child: GlassSurface(
            radius: 24,
            minTint: .45,
            blur: false,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.building_2_fill,
                  color: colors.accent,
                  size: 30,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        house.name,
                        style: TextStyle(
                          color: colors.label,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (house.address.isNotEmpty)
                        Text(
                          house.address,
                          style: TextStyle(color: colors.secondaryLabel),
                        ),
                      if (house.year?.isNotEmpty == true)
                        Text(
                          house.year!,
                          style: TextStyle(
                            color: colors.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      const SourceReportedBadge(),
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
        onTap: () async {
          final cities = context.read<CityCubit>();
          await GlassHousePage.open(
            context,
            house,
            heroTag: photo != null ? heroTag : null,
          );
          if (house.cityId != 'spb') cities.notifyFeedChanged();
        },
        child: SizedBox(
          height: _height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (photo != null && morphIdentity != null)
                GlassHousePhotoHero(
                  identity: morphIdentity,
                  photo: photo!,
                  radius: BorderRadius.circular(32),
                )
              else
                image,
              Positioned(
                left: _inset,
                right: _inset,
                bottom: _inset,
                child: GlassHouseMorphPanel(
                  identity: morphIdentity,
                  radius: 24,
                  shadow: false,
                  minTint: _minTint,
                  blur: false,
                  backdrop: photo == null
                      ? null
                      : FrostedPhoto(
                          image: houseImage(photo!),
                          photoHeight: _height,
                          inset: _inset,
                          minTint: _minTint,
                        ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            GlassHouseMorphText(
                              identity: morphIdentity,
                              part: 'title',
                              text: house.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.label,
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            GlassHouseMorphReveal(
                              identity: morphIdentity,
                              source: true,
                              child: Text(
                                house.address,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.label,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            if (house.hasAiFound) const AiFoundBadge(),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      GlassHouseMorphText(
                        identity: morphIdentity,
                        part: 'year',
                        text: house.year ?? '',
                        style: TextStyle(
                          color: colors.label,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
