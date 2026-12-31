import 'package:flutter_bloc/flutter_bloc.dart';

import 'house_event.dart';
import 'house_data.dart';
import 'house_state.dart';
import 'house_repository.dart';

class HouseBloc extends Bloc<HouseEvent, HouseState> {
  final HouseRepository _repository = HouseRepository();

  int _generation = 0;

  HouseBloc() : super(EmptyHouseState()) {
    on<ResetHouseSearch>((event, emit) {
      _generation++;
      emit(EmptyHouseState());
    });
    on<OpenResolvedHouseEvent>((event, emit) {
      _generation++;
      emit(EmptyHouseState());
      emit(SetHouseState(event.house));
    });
    on<OpenFeatureEvent>((event, emit) {
      _generation++;
      emit(EmptyHouseState());
      emit(
        SetHouseState(
          HouseData(
            name: event.name,
            address: event.address,
            cityId: event.city,
            featureId: event.id,
          ),
          allowEntry: event.allowEntry,
        ),
      );
    });
    on<SearchHouseEvent>((event, emit) async {
      final generation = ++_generation;
      emit(HouseSearchLoading());
      try {
        final house = await _repository.search(event.address, city: event.city);
        if (generation == _generation) emit(SetHouseState(house, allowEntry: event.allowEntry));
      } catch (_) {
        if (generation == _generation) emit(HouseSearchError());
      }
    });
  }
}
