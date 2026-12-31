import 'package:equatable/equatable.dart';

import 'house_data.dart';

abstract class HouseEvent extends Equatable {
  const HouseEvent();

  @override
  List<Object?> get props => [];
}

class SearchHouseEvent extends HouseEvent {
  final String address;
  final String city;
  SearchHouseEvent(this.address, {this.city = 'spb'});
  @override
  List<Object?> get props => [address, city];
}

class ResetHouseSearch extends HouseEvent {
  const ResetHouseSearch();
}

/// A city-scoped result found by the backend with a stable feature identity.
/// The detail sheet performs the GET; no address lookup or AI work is needed.
class OpenFeatureEvent extends HouseEvent {
  const OpenFeatureEvent({
    required this.city,
    required this.id,
    required this.name,
    required this.address,
  });
  final String city, id, name, address;
  @override
  List<Object?> get props => [city, id, name, address];
}

/// A read-only already verified house, e.g. exact shared return from sign-in.
class OpenResolvedHouseEvent extends HouseEvent {
  const OpenResolvedHouseEvent(this.house);
  final HouseData house;
  @override
  List<Object?> get props => [house];
}
