import 'package:equatable/equatable.dart';

import 'house_data.dart';

abstract class HouseState extends Equatable {
  final HouseData? houseData;

  const HouseState(this.houseData);

  @override
  List<Object?> get props => [houseData];
}

class SetHouseState extends HouseState {
  SetHouseState(HouseData houseData, {this.allowEntry = false}) : super(houseData);
  final bool allowEntry;
  @override
  List<Object?> get props => [...super.props, allowEntry];
}

class EmptyHouseState extends HouseState {
  EmptyHouseState() : super(null);
}

class HouseSearchLoading extends HouseState {
  HouseSearchLoading() : super(null);
}

class HouseSearchError extends HouseState {
  HouseSearchError() : super(null);
}
