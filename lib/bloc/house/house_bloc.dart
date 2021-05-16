import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'house_data.dart';
import 'house_event.dart';
import 'house_state.dart';


class HouseBloc extends Bloc<HouseEvent, HouseState>{
  HouseBloc(): super(EmptyHouseState());

  @override
  Stream<HouseState> mapEventToState(HouseEvent event) async* {
    if (event is ChangeActiveHouseEvent){
      yield SetHouseState(event.houseData);
    }else{
      throw Exception('Not set house info');
    }
  }

}