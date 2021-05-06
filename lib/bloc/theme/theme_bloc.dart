import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'theme_event.dart';
import 'theme_data.dart';
import 'theme_state.dart';


class ThemeBloc extends Bloc<ThemeEvent, ThemeState>{

  ThemeBloc(): super(ThemeSelectedState(ThemeBlack()));

  @override
  Stream<ThemeState> mapEventToState(
    ThemeEvent event,
  ) async* {
    if (event is ChangeThemeEvent){
      yield ThemeSelectedState(event.newTheme);
    }else{
      throw Exception('Theme not supported');
    }
  }
}