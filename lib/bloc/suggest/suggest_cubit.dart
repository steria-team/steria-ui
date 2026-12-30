import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'suggest_repository.dart';
import 'suggestion.dart';

class SuggestState extends Equatable {
  const SuggestState({
    this.text = '',
    this.items = const [],
    this.loading = false,
  });

  /// What [items] were found for; while [loading], the text before that.
  final String text;
  final List<Suggestion> items;
  final bool loading;

  @override
  List<Object?> get props => [text, items, loading];
}

/// Looks for suggestions once the typing pauses.
class SuggestCubit extends Cubit<SuggestState> {
  SuggestCubit() : super(const SuggestState());

  static const pause = Duration(milliseconds: 180);

  static const _cacheLimit = 64;

  final _repository = SuggestRepository();
  final _cache = <String, List<Suggestion>>{};
  Timer? _timer;
  String _wanted = '';
  String _city = 'spb';
  bool _osm = false;
  int _generation = 0;

  void changeCity(String city, {bool osm = false}) {
    if (city == _city && osm == _osm) return;
    _generation++;
    _osm = osm;
    _city = city;
    _timer?.cancel();
    _wanted = '';
    emit(const SuggestState());
  }

  void type(String text) {
    if (text == _wanted) return;
    final generation = ++_generation;
    _wanted = text;
    _timer?.cancel();
    if (text.trim().isEmpty) {
      emit(const SuggestState());
      return;
    }
    if (_cache['$_city|$_osm|$text'] case final items?) {
      emit(SuggestState(text: text, items: items));
      return;
    }
    // The previous list stays until the new one comes, so nothing flickers.
    emit(SuggestState(text: state.text, items: state.items, loading: true));
    final city = _city;
    final osm = _osm;
    _timer = Timer(pause, () => _load(text, city, osm, generation));
  }

  Future<void> _load(String text, String city, bool osm, int generation) async {
    var items = const <Suggestion>[];
    try {
      items = osm && ['samui', 'bangkok'].contains(city)
          ? await _repository.suggestWithOsm(text, city: city)
          : await _repository.suggest(text, city: city);
      if (isClosed || generation != _generation) return;
      if (_cache.length >= _cacheLimit) _cache.remove(_cache.keys.first);
      _cache['$city|$osm|$text'] = items;
    } catch (_) {
      // Suggestions only help; the search itself reports its errors.
    }
    // An answer to an older text may come after a newer one.
    if (!isClosed && generation == _generation) {
      emit(SuggestState(text: text, items: items));
    }
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
