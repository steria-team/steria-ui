import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/suggest/suggest.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/search/house_search.dart';
import 'package:steriaf/ui/widgets/catalogue_loading.dart';
import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:steriaf/ui/widgets/steria_feedback.dart';
import 'package:steriaf/ui/widgets/steria_motion.dart';

import 'map_home_art.dart';
import 'map_home_landmarks.dart';

/// The map stays mounted under the floating field, even while typing or while
/// a building/city sheet temporarily owns the bottom of the screen.
class MapHomeSearch extends StatelessWidget {
  const MapHomeSearch({
    super.key,
    required this.onFilters,
    required this.onSelected,
    required this.child,
    this.visible = true,
    this.onSearchFocus,
  });

  final VoidCallback onFilters;
  final ValueChanged<HouseData> onSelected;
  final Widget child;
  final bool visible;
  final VoidCallback? onSearchFocus;

  static double barHeight(BuildContext context) =>
      math.max(54, MediaQuery.textScalerOf(context).scale(22) + 20);

  static double bottomInset(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return keyboard > 0
        ? keyboard + 10
        : math.max(32, MediaQuery.paddingOf(context).bottom);
  }

  @override
  Widget build(BuildContext context) {
    // Discard the entire query, suggestion cache and recents on sign-out or
    // session replacement. No account tokens or searches are persisted.
    final session = context.select((AccountCubit c) => c.state.session);
    return _SearchLayer(session: session, home: this);
  }
}

class _SearchLayer extends StatefulWidget {
  _SearchLayer({required this.session, required this.home})
    : super(key: ObjectKey(session));
  final String? session;
  final MapHomeSearch home;

  @override
  State<_SearchLayer> createState() => _SearchLayerState();
}

class _SearchLayerState extends State<_SearchLayer>
    with HouseSearch<_SearchLayer> {
  @override
  final searchBloc = HouseBloc();

  // Keep only successful selections. Separate accuracy modes and OSM scopes
  // so a previously shown name cannot reappear through a narrower filter.
  // CityMapPage itself is keyed by city. Attach the bounded in-memory
  // selection history to the verified account snapshot so a round trip to
  // another city does not discard it. No global strong reference to a user.
  static final _history =
      Expando<Map<(String, ResearchAccuracy), List<HouseData>>>();
  late final Map<(String, ResearchAccuracy), List<HouseData>> _recent;

  @override
  void initState() {
    super.initState();
    focus.addListener(() {
      if (focus.hasFocus) widget.home.onSearchFocus?.call();
    });
    final account = context.read<AccountCubit>().state;
    _recent = account.signedIn ? (_history[account] ??= {}) : {};
  }

  List<HouseData> get _current =>
      _recent[(searchScope, context.read<CityCubit>().accuracy)] ?? const [];

  @override
  void didUpdateWidget(_SearchLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.home.visible && !widget.home.visible) cancelSearch();
  }

  @override
  void dispose() {
    searchBloc.close();
    super.dispose();
  }

  String _title(HouseData house) =>
      house.name.trim().isEmpty ? house.shortAddress : house.name;

  void _selected(HouseData house) {
    if (!widget.home.visible ||
        house.cityId != context.read<CityCubit>().state.id ||
        !identical(
          widget.session,
          context.read<AccountCubit>().state.session,
        )) {
      return;
    }
    final id = house.featureId ?? house.legacyId;
    if (id != null && _title(house).isNotEmpty) {
      final rows = _recent.putIfAbsent((
        searchScope,
        context.read<CityCubit>().accuracy,
      ), () => []);
      rows.removeWhere((row) => (row.featureId ?? row.legacyId) == id);
      rows.insert(0, house);
      if (rows.length > 4) rows.removeLast();
    }
    widget.home.onSelected(house);
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final margin = MediaQuery.sizeOf(context).width <= 304 ? 10.0 : 16.0;
    final height = MapHomeSearch.barHeight(context);
    final bottom = MapHomeSearch.bottomInset(context);
    return buildSearch((context, panel, items) {
      final active = widget.home.visible && searchActive;
      return withSearchDismissal(
        Stack(
          fit: StackFit.expand,
          children: [
            SearchModeBackdrop(
              active: active,
              tint: const Color(0x21122337),
              onCancel: cancelSearch,
              child: widget.home.child,
            ),
            if (widget.home.visible)
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    safe.left + margin,
                    safe.top + 8,
                    safe.right + margin,
                    bottom,
                  ),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final available = constraints.maxHeight - height - 10;
                          return TextFieldTapRegion(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (active && available >= 60)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxHeight: math.min(available, 360),
                                      ),
                                      child: searchPanelFocus(
                                        _reveal(_results(panel, items)),
                                      ),
                                    ),
                                  ),
                                Flexible(child: _bar(active, height)),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }, onSelected: _selected);
  }

  // The reveal belongs to the focus session. Changes to a query or its
  // network status do not restart motion or retain the previous choices.
  Widget _reveal(Widget panel) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: SteriaMotion.movement(context, const Duration(milliseconds: 200)),
    curve: Curves.easeOut,
    builder: (context, value, child) => Transform.translate(
      offset: Offset(0, 9 * (1 - value)),
      child: Opacity(opacity: value, child: child),
    ),
    child: panel,
  );

  Widget _bar(bool active, double height) {
    final theme = Theme.of(context);
    final colors = theme.extension<GlassColors>();
    final ink = colors?.label ?? theme.colorScheme.onSurface;
    final quiet = colors?.secondaryLabel ?? theme.colorScheme.onSurfaceVariant;
    final tint = colors?.accent ?? theme.colorScheme.primary;
    final compact = MediaQuery.sizeOf(context).width <= 350;
    final compactCancel = MediaQuery.textScalerOf(context).scale(17) > 24;
    final bar = SizedBox(
      key: const ValueKey('map-home-search'),
      height: height,
      child: Row(
        children: [
          Expanded(
            child: searchFieldFocus(
              Row(
                children: [
                  SteriaPressable(
                    onTap: submit,
                    label: 'Найти',
                    child: SizedBox(
                      width: compact ? 44 : 47,
                      height: 44,
                      child: Icon(
                        CupertinoIcons.search,
                        size: 22,
                        color: quiet,
                      ),
                    ),
                  ),
                  Expanded(
                    child: CupertinoTextField(
                      key: const ValueKey('map-home-search-input'),
                      controller: text,
                      focusNode: focus,
                      onSubmitted: (_) => submit(),
                      textInputAction: TextInputAction.search,
                      autocorrect: false,
                      cursorOpacityAnimates: false,
                      decoration: null,
                      cursorColor: tint,
                      keyboardAppearance: theme.brightness,
                      placeholder: 'Адрес или название',
                      placeholderStyle: TextStyle(
                        fontSize: 17,
                        height: 22 / 17,
                        color: quiet,
                      ),
                      style: TextStyle(
                        fontSize: 17,
                        height: 22 / 17,
                        color: ink,
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                  ),
                  if (text.text.isNotEmpty)
                    SteriaPressable(
                      label: 'Очистить',
                      onTap: clear,
                      child: SizedBox.square(
                        dimension: 44,
                        child: Icon(
                          CupertinoIcons.clear_circled_solid,
                          size: 20,
                          color: quiet,
                        ),
                      ),
                    ),
                  if (active)
                    SteriaPressable(
                      key: const ValueKey('search-cancel'),
                      onTap: cancelSearch,
                      label: 'Отмена',
                      child: compactCancel
                          ? SizedBox.square(
                              dimension: 44,
                              child: Icon(
                                CupertinoIcons.chevron_down,
                                color: tint,
                              ),
                            )
                          : Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: compact ? 6 : 10,
                              ),
                              child: Center(
                                child: Text(
                                  'Отмена',
                                  style: TextStyle(
                                    fontSize: 17,
                                    height: 22 / 17,
                                    color: tint,
                                  ),
                                ),
                              ),
                            ),
                    ),
                ],
              ),
            ),
          ),
          if (!active) ...[
            SizedBox(
              height: 23,
              width: 1,
              child: ColoredBox(color: colors?.separator ?? theme.dividerColor),
            ),
            SteriaPressable(
              key: const ValueKey('map-home-filters'),
              label: 'Фильтры карты',
              onTap: widget.home.onFilters,
              child: SizedBox(
                width: 46,
                height: 44,
                child: Icon(
                  CupertinoIcons.slider_horizontal_3,
                  color: ink,
                  size: 22,
                ),
              ),
            ),
          ],
          const SizedBox(width: 5),
        ],
      ),
    );
    return colors == null
        ? Material(
            color: theme.colorScheme.surface,
            elevation: 4,
            borderRadius: BorderRadius.circular(height / 2),
            child: bar,
          )
        : GlassSurface(radius: height / 2, minTint: .91, child: bar);
  }

  Widget _results(SearchPanel panel, List<Suggestion> items) {
    final theme = Theme.of(context);
    final colors = theme.extension<GlassColors>();
    final ink = colors?.label ?? theme.colorScheme.onSurface;
    final quiet = colors?.secondaryLabel ?? theme.colorScheme.onSurfaceVariant;
    final recent = _current;
    final showingRecent = panel == SearchPanel.none;
    Widget message(String title) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Semantics(
        liveRegion: true,
        child: Text(
          title,
          style: TextStyle(fontSize: 15, height: 20 / 15, color: quiet),
        ),
      ),
    );
    final divider = Divider(
      height: 1,
      thickness: .5,
      color: colors?.separator ?? theme.dividerColor,
    );
    return Material(
      key: const ValueKey('map-search-results'),
      color: colors?.glass ?? theme.colorScheme.surface,
      elevation: 5,
      shadowColor: colors?.shadow,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        key: ValueKey((searchScope, text.text)),
        padding: const EdgeInsets.fromLTRB(17, 0, 17, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              onVerticalDragEnd: (event) {
                if ((event.primaryVelocity ?? 0) > 0) cancelSearch();
              },
              child: SteriaPressable(
                label: 'Свернуть поиск',
                onTap: cancelSearch,
                child: SizedBox(
                  height: 44,
                  child: Center(
                    child: Container(
                      width: 37,
                      height: 5,
                      decoration: BoxDecoration(
                        color: quiet.withValues(alpha: .33),
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Semantics(
              header: true,
              child: Text(
                showingRecent ? 'Недавние' : 'На карте',
                style: TextStyle(
                  fontSize: 17,
                  height: 22 / 17,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
            ),
            const SizedBox(height: 9),
            ...switch (panel) {
              SearchPanel.none => [
                if (recent.isEmpty)
                  message('Введите адрес или название здания.'),
                for (final (index, house) in recent.indexed) ...[
                  if (index > 0) divider,
                  _row(
                    id: 'recent-${house.featureId ?? house.legacyId}',
                    title: _title(house),
                    detail: house.shortAddress,
                    icon: CupertinoIcons.clock,
                    landmark: mapHomeLandmark(
                      house.cityId,
                      house.featureId ?? '',
                    ),
                    onTap: () {
                      if (_current.contains(house))
                        pickRecent(house, _title(house));
                    },
                  ),
                ],
              ],
              SearchPanel.loading => [
                const DelayedStaticLoading(
                  child: StaticLoadingLabel('Загружаю подсказки…'),
                ),
              ],
              SearchPanel.searching => [message(searchLoadingText)],
              SearchPanel.error => [message(currentSearchError)],
              SearchPanel.empty => [
                message('Подсказок нет. Попробуйте другое название или адрес.'),
              ],
              SearchPanel.unavailable => [
                SteriaInlineNotice(
                  message: 'Не удалось получить подсказки.',
                  retry: retrySuggestions,
                ),
              ],
              SearchPanel.suggestions => [
                if (suggestionsIncomplete) message('Не все источники доступны'),
                for (final (index, item) in items.indexed) ...[
                  if (index > 0) divider,
                  _row(
                    id: 'suggestion-${item.featureId ?? item.query}',
                    title: item.title,
                    detail: item.subtitle,
                    landmark: mapHomeLandmark(
                      item.cityId ?? '',
                      item.featureId ?? '',
                    ),
                    icon: item.type == SuggestionType.street
                        ? CupertinoIcons.map
                        : CupertinoIcons.building_2_fill,
                    onTap: () => pick(item),
                  ),
                ],
              ],
            },
          ],
        ),
      ),
    );
  }

  Widget _row({
    required String id,
    required String title,
    required String detail,
    required IconData icon,
    MapHomeLandmark? landmark,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final colors = theme.extension<GlassColors>();
    final tint = colors?.accent ?? theme.colorScheme.primary;
    return retainSuggestionDuringPress(
      child: SteriaPressable(
        key: ValueKey(id),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colors?.fill ?? theme.colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: landmark == null
                    ? Icon(icon, color: tint, size: 20)
                    : FittedBox(child: MapHomeDrawing(landmark.art)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w500,
                          height: 22 / 17,
                          color: colors?.label ?? theme.colorScheme.onSurface,
                        ),
                      ),
                      if (detail.isNotEmpty && detail != title)
                        Text(
                          detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 18 / 13,
                            color:
                                colors?.secondaryLabel ??
                                theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Icon(CupertinoIcons.chevron_forward, size: 18, color: tint),
            ],
          ),
        ),
      ),
    );
  }
}
