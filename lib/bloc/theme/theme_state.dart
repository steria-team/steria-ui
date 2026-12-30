import 'package:equatable/equatable.dart';

import 'theme_data.dart';

abstract class ThemeState extends Equatable {
  final Theme theme;

  const ThemeState(this.theme);

  @override
  List<Object?> get props => [theme];
}

class ThemeSelectedState extends ThemeState {
  const ThemeSelectedState(Theme theme) : super(theme);

  @override
  String toString() => 'Current  theme ${theme.name}';
}
