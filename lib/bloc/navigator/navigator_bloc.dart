import 'package:flutter_bloc/flutter_bloc.dart';

import 'navigator_event.dart';

class NavigatorBloc extends Bloc<NavigatorEvent, int> {
  NavigatorBloc({int initialDestination = 0}) : super(initialDestination) {
    on<NavigatorChangePageByIndex>((event, emit) => emit(event.index));
  }
}
