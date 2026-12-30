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

  @override
  void initState() {
    super.initState();
    text.addListener(_onText);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final city = context.watch<CityCubit>().state.id;
    if (city != _city) {
      _city = city;
      suggest.changeCity(city);
      _searched = null;
      // Clear text after the current build to avoid rebuilding listeners in it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || city != _city) return;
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
    _search(typed, typed);
  }

  void pick(Suggestion item) {
    if (item.type == SuggestionType.house) {
      _search(item.title, item.query);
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
    if (!focus.hasFocus) return SearchPanel.none;
    if (state.items.isNotEmpty) return SearchPanel.suggestions;
    return state.loading ? SearchPanel.loading : SearchPanel.none;
  }
}
