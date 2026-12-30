import 'package:equatable/equatable.dart';

abstract class HouseEvent extends Equatable {
  const HouseEvent();

  @override
  List<Object?> get props => [];
}

class SearchHouseEvent extends HouseEvent {
  final String address;
  SearchHouseEvent(this.address);
}
