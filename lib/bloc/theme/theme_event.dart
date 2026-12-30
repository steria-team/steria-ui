import 'package:equatable/equatable.dart';

import 'theme_data.dart';

abstract class ThemeEvent extends Equatable {
  final Theme newTheme;

  const ThemeEvent(this.newTheme);

  @override
  List<Object?> get props => [];
}

class ChangeThemeEvent extends ThemeEvent {
  const ChangeThemeEvent(Theme newTheme) : super(newTheme);
}
