import 'package:flutter_bloc/flutter_bloc.dart';

import 'navigator_event.dart';

class NavigatorBloc extends Bloc<NavigatorEvent, int> {
  NavigatorBloc() : super(0) {
    on<NavigatorChangePageByIndex>(
      (event, emit) => emit(event.index),
    );
  }
}
