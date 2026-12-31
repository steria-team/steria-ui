import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';

import 'building_card_facts.dart';
import 'card_completion.dart';
import 'feature_house_loader.dart';
import 'house_purpose.dart';
import 'metropolis_house_loader.dart';
import 'photo_lookup_scope.dart';

/// What a page needs to draw the card of a building in any city.
class BuildingCard {
  const BuildingCard({
    required this.house,
    required this.facts,
    required this.loading,
    this.completion,
  });

  final HouseData house;
  final List<CardFact> facts;

  /// The details are on their way. The page keeps a line for it.
  final bool loading;

  /// What can still be found out, and how far a search has got.
  final Widget? completion;
}

typedef BuildingCardBuilder = Widget Function(
  BuildContext context,
  BuildingCard card,
);

/// The only place where the cities part: each has its own source of details.
/// The page above it is one for all, with St Petersburg as the model.
class BuildingCardLoader extends StatelessWidget {
  const BuildingCardLoader({
    super.key,
    required this.house,
    required this.builder,
    this.deferInitialLoad = false,
  });

  final HouseData house;
  final BuildingCardBuilder builder;
  final bool deferInitialLoad;

  @override
  Widget build(BuildContext context) {
    Widget city(
      BuildContext context,
      HouseData house,
      Widget completion,
      bool loading,
    ) => builder(
      context,
      BuildingCard(
        house: house,
        facts: buildingCardFacts(house, house.purpose),
        loading: loading,
        completion: completion,
      ),
    );
    if (house.metropolis && house.featureId != null)
      return MetropolisHouseLoader(
        seed: house,
        deferInitialLoad: deferInitialLoad,
        builder: city,
      );
    if (house.cityId == 'samui' && house.featureId != null)
      return FeatureHouseLoader(
        seed: house,
        deferInitialLoad: deferInitialLoad,
        builder: city,
      );
    return HousePurposeLoader(
      house: house,
      builder: (context, purpose, controls) => builder(
        context,
        BuildingCard(
          house: house,
          facts: buildingCardFacts(house, purpose),
          loading: false,
          completion: controls == null
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [const CardCompletionTitle(), controls],
                ),
        ),
      ),
    );
  }
}

/// Whether the picture may offer drawings by a photo in the city of the
/// [house]. The server announces it for every city but St Petersburg.
bool cardAllowsDrawings(BuildContext context, HouseData house) {
  if (house.cityId == 'spb') return true;
  final city = context.watch<CityCubit>().state;
  return city.id == house.cityId &&
      (city.illustrationEnabled ?? !house.metropolis);
}

bool cardAllowsApproximate(BuildContext context, HouseData house) {
  if (house.cityId == 'spb') return true;
  final city = context.watch<CityCubit>().state;
  return city.id == house.cityId &&
      (house.cityId != 'nyc' || city.illustrationEnabled == true);
}

/// The cat that looks for a photo takes the place of the missing one.
bool cardLooksForPhoto(BuildContext context, HouseData house) =>
    PhotoLookupScope.of(context)?.showHeader == true && house.photo == null;

/// One line under the title in every city, so that nothing jumps while the
/// details are being read.
class CardReadStatus extends StatelessWidget {
  const CardReadStatus({super.key, required this.loading});

  final bool loading;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: loading,
    child: Text(
      loading ? 'Загружаю сведения…' : '',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}
