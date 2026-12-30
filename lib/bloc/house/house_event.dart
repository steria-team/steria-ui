import 'package:equatable/equatable.dart';

import 'house_data.dart';

abstract class HouseEvent extends Equatable {
  const HouseEvent();

  @override
  List<Object?> get props => [];
}

class ChangeActiveHouseEvent extends HouseEvent {
  final HouseData houseData;
  ChangeActiveHouseEvent(this.houseData);
}

class SearchHouseEvent extends HouseEvent {
  final String address;
  SearchHouseEvent(this.address);
}
