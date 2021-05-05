import 'dart:async';

import 'package:steriaf/bloc/navigator/navigator.dart';

import 'navigator_event.dart';

import 'package:bloc/bloc.dart';


class NavigatorBloc extends Bloc<NavigatorEvent, int>{
  NavigatorBloc():
        super(0);

  @override
  Stream<int> mapEventToState(NavigatorEvent event) async*{
    if (event is NavigatorChangePageByIndex){
      yield event.index;
    }
  }

}
