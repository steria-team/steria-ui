import 'package:flutter_bloc/flutter_bloc.dart';

import 'house_data.dart';
import 'house_event.dart';
import 'house_state.dart';
import 'house_repository.dart';

class HouseBloc extends Bloc<HouseEvent, HouseState> {
  final HouseRepository _repository = HouseRepository();

  HouseBloc() : super(EmptyHouseState()) {
    on<ChangeActiveHouseEvent>(
      (event, emit) => emit(SetHouseState(event.houseData)),
    );
    on<SearchHouseEvent>((event, emit) async {
      emit(HouseSearchLoading());
      try {
        final house = await _repository.search(event.address);
        emit(SetHouseState(house));
      } catch (_) {
        emit(HouseSearchError());
      }
    });
  }
}
