import 'package:equatable/equatable.dart';

import 'house_data.dart';


abstract class HouseEvent extends Equatable{
  final HouseData houseData;

  const HouseEvent(this.houseData);

  @override
  List<Object> get props => [];
}



class ChangeActiveHouseEvent extends HouseEvent{
  ChangeActiveHouseEvent(HouseData houseData) : super(houseData);
}
