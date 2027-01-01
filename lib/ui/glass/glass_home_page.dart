import 'package:steriaf/api/owner_http.dart' show publicGuest;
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
import 'package:steriaf/ui/widgets/discovery_metadata.dart';
import 'package:steriaf/ui/widgets/featured_houses_sliver.dart';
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
              await GlassHousePage.open(context, value, allowEntry: state.allowEntry);
            });
          } else {
            GlassHousePage.open(context, house, allowEntry: state.allowEntry);
          }
        }
      },
      child: GlassSearchBar(background: _houses(context)),
    );
  }

  Widget _houses(BuildContext context) => GlassPage(
    key: PageStorageKey('glass-search-catalogue-${context.watch<CityCubit>().state.id}'),
    title: 'Поиск',
    tabDestination: SteriaDestination.search,
    bottomSpace: GlassSearchBar.fieldHeight(context) + GlassSearchBar.gap,
    children: [
      const CityControls(),
      if ((publicGuest || context.watch<CityCubit>().state.id != 'spb'))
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
    ],
    contentSlivers: [
      if (publicGuest || context.watch<CityCubit>().state.id != 'spb')
        SamuiFeed(
          maxWidth: glassContentWidth,
          key: ValueKey('feed-${context.watch<CityCubit>().state.id}'),
          cityId: context.watch<CityCubit>().state.id,
          card: (context, house) => _HouseCard(
            house: house,
            photo: house.photo,
            heroTag: houseMorphIdentity(house),
            key: ValueKey(house.featureId ?? house.legacyId),
          ),
        )
      else if (!publicGuest)
        FeaturedHousesSliver(
          houses: featuredHouses,
          card: (i, house) => Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: glassContentWidth),
              child: SizedBox(
                width: double.infinity,
                child: i < _onFirstScreen
                    ? Appear(order: i, child: _card(i, house))
                    : _card(i, house),
              ),
            ),
          ),
        ),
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

  static const _inset = 10.0;
  static const _minTint = 0.25;

  Future<void> _open(BuildContext context) async {
    await GlassHousePage.open(
      context,
      house,
      heroTag: photo != null ? heroTag : null,
      allowEntry: true,
    );
  }

  Widget _metadata(BuildContext context, {required bool stacked,required String year}) {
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
      text: year,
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
        if (stacked && year.isNotEmpty) ...[const SizedBox(height: 4), date],
      ],
    );
    return stacked
        ? lines
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: lines),
              if (year.isNotEmpty) ...[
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
    final year = discoveryYear(house,accuracy:context.watch<CityCubit>().accuracy);
    final semanticLabel = [
      house.name,
      if (house.address.isNotEmpty && house.address != house.name)
        house.address,
      if (year.isNotEmpty) year,
      if (photo == null) publicGuest ? 'Фото пока не опубликовано' : 'Фото пока нет',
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
                      _metadata(context, stacked: true,year:year),
                      const SizedBox(height: 6),
                      Text(
                        publicGuest ? 'Фото пока не опубликовано' : 'Фото пока нет',
                        style: TextStyle(
                          color: colors.secondaryLabel,
                          fontSize: 12,
                        ),
                      ),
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
            final photoHeight = discoveryPhotoHeight(constraints.maxWidth);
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
              child: _metadata(context, stacked: separate,year:year),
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
              ],
            );
          },
        ),
      ),
    );
  }
}
