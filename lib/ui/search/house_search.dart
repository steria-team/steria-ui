import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/suggest/suggest.dart';

const searchHint = 'Название улицы и номер дома';
const searchLoadingText = 'Ищем дом…';
const searchErrorText = 'Упс. Попробуйте другой адрес.';

/// What the panel above the search field shows.
enum SearchPanel { none, loading, suggestions, searching, error }

/// The behaviour of the search field, the same in both designs.
mixin HouseSearch<T extends StatefulWidget> on State<T> {
  final text = TextEditingController();
  final focus = FocusNode();
  final suggest = SuggestCubit();

  /// The text of the last search: its error goes away once the text changes.
  String? _searched;
  String _city = 'spb';
  bool _osm = false;
  bool _pressingSuggestion = false;
  String get currentSearchHint =>
      _city == 'spb' ? searchHint : 'Название места или адрес';
  String get currentSearchError => _city == 'spb'
      ? searchErrorText
      : 'Место не найдено. Выберите подсказку или найдите его на карте.';

  @override
  void initState() {
    super.initState();
    text.addListener(_onText);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cubit = context.watch<CityCubit>();
    final city = cubit.state.id;
    final osm =
        cubit.enabled &&
        ((cubit.hiddenTreasures && city == 'samui') ||
            (cubit.metropolises && city == 'bangkok'));
    if (city != _city || osm != _osm) {
      _osm = osm;
      _city = city;
      _pressingSuggestion = false;
      suggest.changeCity(city, osm: osm);
      _searched = null;
      // Clear text after the current build to avoid rebuilding listeners in it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || city != _city || osm != _osm) return;
        text.clear();
        focus.unfocus();
      });
    }
  }

  @override
  void dispose() {
    text.dispose();
    focus.dispose();
    suggest.close();
    super.dispose();
  }

  void _onText() {
    // A found house is written into the field; it needs no suggestions.
    if (text.text != _searched) suggest.type(text.text);
  }

  void _search(String shown, String query) {
    _searched = shown;
    text.text = shown;
    suggest.type('');
    focus.unfocus();
    context.read<HouseBloc>().add(SearchHouseEvent(query, city: _city));
  }

  void submit() {
    final typed = text.text.trim();
    if (typed.isEmpty) {
      focus.requestFocus();
      return;
    }
    // Without a number it cannot be an address, but may be a name or a street.
    final state = suggest.state;
    if (_city == 'spb' &&
        !typed.contains(RegExp('[0-9]')) &&
        state.text == text.text &&
        state.items.isNotEmpty) {
      pick(state.items.first);
      return;
    }
    if (_city != 'spb' &&
        state.text == text.text &&
        state.items.length == 1 &&
        state.items.single.featureId != null) {
      pick(state.items.single);
      return;
    }
    _search(typed, typed);
  }

  // Web mouse presses can transfer focus out of an editable field before
  // the suggestion's tap recognizer receives the pointer-up event. Keep
  // the panel alive across that gesture, without selecting on pointer-down
  // (a scroll/cancel must not open an object).
  Widget retainSuggestionDuringPress({required Widget child}) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (_) => _pressingSuggestion = true,
    onPointerUp: (_) => _releaseSuggestion(),
    onPointerCancel: (_) => _releaseSuggestion(),
    child: child,
  );

  void _releaseSuggestion() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pressingSuggestion)
        setState(() => _pressingSuggestion = false);
    });
  }

  void pick(Suggestion item) {
    _pressingSuggestion = false;
    if (item.osmScope != null && !_osm) return;
    if (item.type == SuggestionType.house) {
      if (_city != 'spb' &&
          item.cityId == _city &&
          item.featureId?.isNotEmpty == true) {
        _searched = item.title;
        text.text = item.title;
        suggest.type('');
        focus.unfocus();
        context.read<HouseBloc>().add(
          OpenFeatureEvent(
            city: _city,
            id: item.featureId!,
            name: item.osmScope != null ? 'Здание без названия' : item.title,
            address: item.osmScope != null ? '' : item.subtitle,
          ),
        );
      } else {
        _search(item.title, item.query);
      }
      return;
    }
    text.value = TextEditingValue(
      text: item.query,
      selection: TextSelection.collapsed(offset: item.query.length),
    );
    focus.requestFocus();
  }

  void clear() {
    text.clear();
    focus.requestFocus();
  }

  /// Rebuilds with the text, the focus, the suggestions and the search.
  Widget buildSearch(
    Widget Function(
      BuildContext context,
      SearchPanel panel,
      List<Suggestion> items,
    )
    builder,
  ) {
    return BlocBuilder<HouseBloc, HouseState>(
      builder: (context, house) => BlocBuilder<SuggestCubit, SuggestState>(
        bloc: suggest,
        builder: (context, state) => ListenableBuilder(
          listenable: Listenable.merge([text, focus]),
          builder: (context, _) =>
              builder(context, _panel(house, state), state.items),
        ),
      ),
    );
  }

  SearchPanel _panel(HouseState house, SuggestState state) {
    if (house is HouseSearchLoading) return SearchPanel.searching;
    if (house is HouseSearchError && text.text == _searched) {
      return SearchPanel.error;
    }
    if (!focus.hasFocus && !_pressingSuggestion) return SearchPanel.none;
    if (state.items.isNotEmpty) return SearchPanel.suggestions;
    return state.loading ? SearchPanel.loading : SearchPanel.none;
  }
}
