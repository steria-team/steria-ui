import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/city/city_identity.dart';
import 'package:steriaf/bloc/suggest/suggest.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';

const searchHint = 'Название улицы и номер дома';
const searchLoadingText = 'Ищем дом…';
const searchErrorText = 'Упс. Попробуйте другой адрес.';

/// What the panel above the search field shows.
enum SearchPanel {
  none,
  loading,
  suggestions,
  empty,
  unavailable,
  searching,
  error,
}

/// The behaviour of the search field, the same in both designs.
mixin HouseSearch<T extends StatefulWidget> on State<T> {
  final text = TextEditingController();
  final focus = FocusNode();
  final _panelFocus = FocusNode(skipTraversal: true, canRequestFocus: false);
  final _fieldControlsFocus = FocusNode(skipTraversal: true, canRequestFocus: false);
  final suggest = SuggestCubit();

  // An embedded search can own a separate lookup without changing the
  // app-wide page navigator or the HouseBloc inherited by the map.
  HouseBloc get searchBloc => context.read<HouseBloc>();

  /// The text of the last search: its error goes away once the text changes.
  String? _searched;
  String _city = 'spb';
  bool _osm = false;
  bool _pressingSuggestion = false;
  bool _pendingSearch = false;
  int _queryRevision = 0;
  int? _pressRevision;
  String get searchScope => '$_city|$_osm';
  String get currentSearchHint => switch (_city) {
    'spb' => searchHint,
    'nyc' => 'Название или адрес (350 5th Ave)',
    _ => 'Название места или адрес',
  };
  String get currentSearchError => switch (_city) {
    'spb' => searchErrorText,
    'nyc' => 'Здание не найдено на Манхэттене. Уточните адрес или найдите его на карте.',
    _ => 'Место не найдено. Выберите подсказку или найдите его на карте.',
  };

  @override
  void initState() {
    super.initState();
    text.addListener(_onText);
    focus.addListener(_onFocus);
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
      _queryRevision++;
      _osm = osm;
      _city = city;
      _pressingSuggestion = false;
      suggest.changeCity(city, osm: osm);
      if (_pendingSearch)
        searchBloc.add(const ResetHouseSearch());
      _pendingSearch = false;
      _searched = null;
      // Clear text after the current build to avoid rebuilding listeners in it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || city != _city || osm != _osm) return;
        text.clear();
        _unfocusSearch();
      });
    }
  }

  @override
  void dispose() {
    text.removeListener(_onText);
    focus.removeListener(_onFocus);
    text.dispose();
    focus.dispose();
    _panelFocus.dispose();
    _fieldControlsFocus.dispose();
    suggest.close();
    super.dispose();
  }

  void _onFocus() {
    // Cancelled drafts remain in the field. Refocusing them requests the
    // current query again; a selected address needs no automatic lookup.
    if (mounted && focus.hasFocus && text.text != _searched) {
      suggest.type(text.text);
    }
  }

  void _invalidateSubmitted() {
    if (_pendingSearch ||
        (_searched != null &&
            searchBloc.state is HouseSearchError)) {
      searchBloc.add(const ResetHouseSearch());
    }
    _pendingSearch = false;
    _searched = null;
  }

  void _onText() {
    // A found house is written into the field; it needs no suggestions.
    if (text.text == _searched) return;
    _queryRevision++;
    if (_searched != null || _pendingSearch) _invalidateSubmitted();
    suggest.type(text.text);
  }

  void _search(String shown, String query) {
    _searched = shown;
    _pendingSearch = true;
    text.text = shown;
    suggest.type('');
    _unfocusSearch();
    searchBloc.add(SearchHouseEvent(query, city: _city));
  }

  bool get searchActive {
    final house = searchBloc.state;
    return _searchInteractionFocused ||
        _pressingSuggestion ||
        (_searched != null &&
            text.text == _searched &&
            (_pendingSearch ||
                house is HouseSearchLoading ||
                house is HouseSearchError));
  }

  bool get suggestionsIncomplete => suggest.state.incomplete;

  /// Dismiss search mode, not the page. Retain an editable draft, but cancel
  /// pending lookups so their late responses cannot navigate or reappear.
  void cancelSearch() {
    if (!mounted) return;
    setState(() {
      _queryRevision++;
      if (_pendingSearch || searchBloc.state is HouseSearchError)
        _invalidateSubmitted();
      _pressingSuggestion = false;
      suggest.type('');
      _unfocusSearch();
    });
  }

  void retrySuggestions() {
    if (!_searchInteractionFocused || text.text.trim().isEmpty) return;
    focus.requestFocus();
    suggest.type('');
    suggest.type(text.text);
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
        !state.loading &&
        state.text == text.text &&
        state.items.isNotEmpty) {
      pick(state.items.first);
      return;
    }
    if (_city != 'spb' &&
        !state.loading &&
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
    onPointerDown: (_) {
      _pressingSuggestion = true;
      _pressRevision = _queryRevision;
    },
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
    final state = suggest.state;
    final wasPressing = _pressingSuggestion;
    _pressingSuggestion = false;
    // Even if a mouse gesture started on an old row, the pointer-up event
    // may occur after editing the query. Never act on a retained stale list.
    if ((wasPressing && _pressRevision != _queryRevision) ||
        state.loading ||
        state.text != text.text ||
        !state.items.contains(item) ||
        (item.cityId != null && item.cityId != _city) ||
        (item.osmScope != null && !_osm)) {
      if (wasPressing && mounted) setState(() {});
      return;
    }
    if (item.type == SuggestionType.house) {
      if (_city != 'spb' &&
          item.cityId == _city &&
          CityIdentity.acceptsFeature(_city, item.featureId)) {
        _searched = item.title;
        _pendingSearch = true;
        text.text = item.title;
        suggest.type('');
        _unfocusSearch();
        searchBloc.add(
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

  /// A recent row already holds the previously selected identity. Reopening it
  /// must not resolve a potentially ambiguous address a second time.
  void pickRecent(HouseData house, String title) {
    if (house.cityId != _city ||
        (_pressingSuggestion && _pressRevision != _queryRevision)) return;
    _pressingSuggestion = false;
    _searched = title;
    _pendingSearch = true;
    text.text = title;
    suggest.type('');
    _unfocusSearch();
    searchBloc.add(OpenResolvedHouseEvent(house));
  }

  void clear() {
    if (_searched != null || _pendingSearch) _invalidateSubmitted();
    text.clear();
    suggest.type('');
    focus.requestFocus();
  }

  bool get _searchInteractionFocused =>
      focus.hasFocus || _panelFocus.hasFocus || _fieldControlsFocus.hasFocus;

  void _unfocusSearch() {
    _panelFocus.unfocus();
    _fieldControlsFocus.unfocus();
    focus.unfocus();
  }

  // The text field, Cancel/retry and suggestion rows form one keyboard flow.
  // A focus transfer from the editor to a genuine result must not close it.
  Widget searchFieldFocus(Widget child) => FocusTraversalOrder(
    order: const NumericFocusOrder(1),
    child: Focus(focusNode: _fieldControlsFocus, child: child),
  );

  Widget searchPanelFocus(Widget child) => FocusTraversalOrder(
    order: const NumericFocusOrder(2),
    child: Focus(focusNode: _panelFocus, child: child),
  );

  Widget withSearchDismissal(Widget child) => PopScope(
    canPop: !searchActive,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && searchActive) cancelSearch();
    },
    child: CallbackShortcuts(
      bindings: {
        if (searchActive)
          const SingleActivator(LogicalKeyboardKey.escape): cancelSearch,
      },
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: child,
      ),
    ),
  );

  /// Rebuilds with the text, the focus, the suggestions and the search.
  Widget buildSearch(
    Widget Function(
      BuildContext context,
      SearchPanel panel,
      List<Suggestion> items,
    )
    builder, {
    bool retainLoadingSuggestions = false,
    ValueChanged<HouseData>? onSelected,
  }) {
    final search = BlocConsumer<HouseBloc, HouseState>(
      bloc: searchBloc,
      listener: (context, house) {
        final pending = _pendingSearch;
        if (house is SetHouseState || house is HouseSearchError) {
          _pendingSearch = false;
        }
        if (pending && house is SetHouseState && house.houseData!.cityId == _city) {
          onSelected?.call(house.houseData!);
        }
      },
      builder: (context, house) => BlocBuilder<SuggestCubit, SuggestState>(
        bloc: suggest,
        builder: (context, _) => ListenableBuilder(
          listenable: Listenable.merge([text, focus, _panelFocus, _fieldControlsFocus]),
          builder: (context, _) {
            // BlocBuilder may still hold an emitted old snapshot for the
            // current frame; city/type reset is synchronous in the Cubit.
            final current = suggest.state;
            final panel = _panel(house, current);
            return builder(
              context,
              panel,
              panel == SearchPanel.suggestions ||
                      (retainLoadingSuggestions && panel == SearchPanel.loading)
                  ? current.items
                  : const [],
            );
          },
        ),
      ),
    );
    if (onSelected != null) return search;
    return BlocListener<NavigatorBloc, int>(
      listenWhen: (previous, current) =>
          previous == SteriaDestination.search &&
          current != SteriaDestination.search,
      listener: (context, _) {
        if (searchActive ||
            _pendingSearch ||
            suggest.state.loading ||
            (text.text.trim().isNotEmpty && text.text != _searched)) {
          cancelSearch();
        }
      },
      child: search,
    );
  }

  SearchPanel _panel(HouseState house, SuggestState state) {
    if (_searched != null && text.text == _searched) {
      if (_pendingSearch || house is HouseSearchLoading)
        return SearchPanel.searching;
      if (house is HouseSearchError) return SearchPanel.error;
    }
    if (!_searchInteractionFocused && !_pressingSuggestion) return SearchPanel.none;
    if (text.text.trim().isEmpty || text.text == _searched)
      return SearchPanel.none;
    if (state.loading || state.text != text.text) return SearchPanel.loading;
    if (state.items.isNotEmpty) return SearchPanel.suggestions;
    return state.incomplete ? SearchPanel.unavailable : SearchPanel.empty;
  }
}

/// The catalogue remains mounted and cached during search, but a pointer or
/// keyboard action cannot accidentally open an underlying result. The first
/// outside tap dismisses search; the next tap may open a normal card.
class SearchModeBackdrop extends StatelessWidget {
  const SearchModeBackdrop({
    super.key,
    required this.active,
    required this.child,
    required this.onCancel,
    required this.tint,
  });

  final bool active;
  final Widget child;
  final VoidCallback onCancel;
  final Color tint;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ExcludeFocus(
        excluding: active,
        child: ExcludeSemantics(
          excluding: active,
          child: IgnorePointer(ignoring: active, child: child),
        ),
      ),
      if (active)
        Semantics(
          button: true,
          label: 'Закрыть поиск',
          onTap: onCancel,
          child: GestureDetector(
            key: const ValueKey('search-backdrop'),
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: onCancel,
            child: ColoredBox(color: tint),
          ),
        ),
    ],
  );
}
