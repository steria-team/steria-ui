import 'package:equatable/equatable.dart';

import 'house_data.dart';


abstract class HouseState extends Equatable{
  final HouseData houseData;

  const HouseState(this.houseData);

  @override
  List<Object> get props => [houseData];

}



class SetHouseState extends HouseState{
  SetHouseState(HouseData houseData) : super(houseData);
}

class EmptyHouseState extends HouseState{
  EmptyHouseState(): super(null);
}
