import 'package:equatable/equatable.dart';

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

class ResetHouseSearch extends HouseEvent { const ResetHouseSearch(); }
