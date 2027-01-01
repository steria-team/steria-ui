import 'package:steriaf/api/owner_http.dart' show publicGuest, ownerActionsAllowed;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/map/city_features.dart' show FeatureDetail;

import 'building_card_facts.dart';
import 'building_search_result.dart';
import 'card_completion.dart';
import 'external_sites.dart';
import 'feature_house_loader.dart';
import 'house_purpose.dart';
import 'metropolis_house_loader.dart';
import 'unified_building_research.dart';

/// What a page needs to draw the card of a building in any city.
class BuildingCard {
  const BuildingCard({
    required this.house,
    required this.facts,
    required this.loading,
    this.completion,
    this.accuracy,
    this.filteredFields = const {},
    this.searchResult,
  });

  final HouseData house;
  final ResearchAccuracy? accuracy;
  final Set<String> filteredFields;
  final CardSearchResultBuilder? searchResult;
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
    this.allowEntry = true,
    this.settledEntry,
    this.initialFeatureDetail,
  });

  final HouseData house;
  final BuildingCardBuilder builder;
  final bool deferInitialLoad, allowEntry;
  final ValueListenable<bool>? settledEntry;
  final FeatureDetail? initialFeatureDetail;

  @override
  Widget build(BuildContext context) {
    final cities = context.watch<CityCubit>();
    final capability =
        cities.enabled &&
        cities.cities.any(
          (c) => c.id == house.cityId && c.buildingResearchEnabled == true,
        );
    if (!capability && !publicGuest) return _content(context, null, null);
    final identity = BuildingResearchIdentity.of(house);
    if (identity == null) {
      // The new capability is authoritative. Do not open a legacy paid
      // action or even read another building via a guessed media ID.
      return _content(
        context,
        null,
        (house, facts, filtered, history) => BuildingSearchResult(
          missing: SearchMissingFacts(facts, filtered),
          outcome: const SearchOutcome(SearchResultState.unidentified,
            'Не можем точно определить здание',
            ['Чтобы не перепутать его с соседним, поиск не запускаем.'],
            SearchResultAction.none),
          history: publicGuest ? null : history,
        ),
        identityUnavailable: true,
      );
    }
    return UnifiedBuildingResearch(
      key: ValueKey(identity.key),
      house: house,
      identity: identity,
      allowEntry: ownerActionsAllowed && allowEntry && !house.openedFromShare,
      deferEntry: deferInitialLoad,
      settledEntry: settledEntry,
      builder: _content,
    );
  }

  Widget _content(
    BuildContext context,
    BuildingResearchAnswer? answer,
    UnifiedResultBuilder? unifiedControls, {
    bool identityUnavailable = false,
  }) {
    final house =
        UnifiedResearchScope.of(context)?.refreshedLegacy ?? this.house;
    Widget finish(
      BuildContext context,
      HouseData house,
      HousePurpose? legacyPurpose,
      Widget? completion,
      bool loading, [Widget? history]
    ) {
      // A stored display preference applies to every card, even when an
      // old backend/city has no research-admission capability.
      final accuracy = context.watch<CityCubit>().accuracy;
      final strict = accuracy == ResearchAccuracy.strict;
      final balanced = accuracy == ResearchAccuracy.balanced;
      final incoming = answer?.facts ?? const <String, BuildingFact>{};
      final serverFiltered = answer?.filtered.toSet() ?? const <String>{};
      final filtered = filteredResearchFields(house, incoming,
          strict: strict, balanced: balanced, serverFiltered: serverFiltered, legacyPurpose: legacyPurpose);
      final updated = applyBuildingResearch(
        house,
        legacyPurpose,
        incoming,
        strict: strict,
        balanced: balanced,
        serverFiltered: serverFiltered,
      );
      final purpose = identical(updated, house)
          ? legacyPurpose
          : updated.purpose;
      final sites = publicGuest ? const <({String title, Uri url})>[] : externalSites(house);
      return builder(
        context,
        BuildingCard(
          house: updated,
          facts: buildingCardFacts(updated, purpose),
          accuracy: accuracy,
          filteredFields: filtered,
          loading: loading,
          searchResult: unifiedControls == null ? null :
            (shown, facts, filtered) => unifiedControls(shown, facts, filtered, publicGuest ? null : history),
          completion: sites.isEmpty
              ? completion
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ?completion,
                    if (sites.isNotEmpty) ExternalSitesPanel(sites: sites),
                  ],
                ),
        ),
      );
    }

    if (identityUnavailable) {
      return finish(context, house, house.purpose, null, false);
    }

    Widget city(
      BuildContext context,
      HouseData house,
      Widget completion,
      bool loading,
      Widget? history,
    ) => finish(context, house, house.purpose, completion, loading, history);
    if (house.metropolis && house.featureId != null)
      return MetropolisHouseLoader(
        seed: house,
        deferInitialLoad: deferInitialLoad,
        initialDetail: initialFeatureDetail,settledEntry:settledEntry,
        builder: city,
      );
    if (house.cityId == 'samui' && house.featureId != null)
      return FeatureHouseLoader(
        seed: house,
        deferInitialLoad: deferInitialLoad,
        initialDetail: initialFeatureDetail,settledEntry:settledEntry,
        builder: city,
      );
    return HousePurposeLoader(
      house: house,settledEntry:settledEntry,
      builder: (context, purpose, controls) => finish(
        context,
        house,
        purpose,
        controls == null
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (unifiedControls == null) const CardCompletionTitle(),
                  controls,
                ],
              ),
        false,
      ),
    );
  }
}

/// Whether the picture may offer drawings by a photo in the city of the
/// [house]. The server announces it for every city but St Petersburg.
bool cardAllowsDrawings(BuildContext context, HouseData house) {
  if (publicGuest) return house.illustration != null || house.illustrationBeta != null;
  if (house.cityId == 'spb') return true;
  final city = context.watch<CityCubit>().state;
  return city.id == house.cityId &&
      (city.illustrationEnabled ?? !house.metropolis);
}

bool cardAllowsApproximate(BuildContext context, HouseData house) {
  if (publicGuest) return house.illustrationApproximate != null;
  if (house.cityId == 'spb') return true;
  final city = context.watch<CityCubit>().state;
  return city.id == house.cityId &&
      (house.cityId != 'nyc' || city.illustrationEnabled == true ||
          house.illustrationApproximate != null);
}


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
