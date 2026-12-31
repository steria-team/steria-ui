import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'navigator_event.dart';

class NavigatorBloc extends Bloc<NavigatorEvent, int> {
  final _reselected = StreamController<int>.broadcast();
  Stream<int> get reselected => _reselected.stream;
  void reselect(int destination) {
    if (!isClosed && state == destination) _reselected.add(destination);
  }
  @override
  Future<void> close() async {
    await _reselected.close();
    await super.close();
  }
  NavigatorBloc({int initialDestination = 0}) : super(initialDestination) {
    on<NavigatorChangePageByIndex>((event, emit) => emit(event.index));
  }
}
