import 'city_controls.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

import 'samui_examples.dart';

/// The shared read-only catalogue. Rows are built by the very same card
/// widgets as Saint Petersburg; a city with no verified records has examples,
/// not invented history. A failed refresh retains the last confirmed page.
class SamuiFeed extends StatefulWidget {
  const SamuiFeed({super.key, required this.card, this.cityId = 'samui', this.maxWidth});
  final String cityId;
  final double? maxWidth;
  final Widget Function(BuildContext, HouseData) card;
  @override
  State<SamuiFeed> createState() => _SamuiFeedState();
}

enum _FeedFilter {
  all('Все'),
  photo('С фото'),
  facts('Есть сведения');

  const _FeedFilter(this.label);
  final String label;
}

bool _hasDetails(HouseData house) {
  const fields = ['years', 'purpose', 'original_purpose', 'architect', 'style'];
  if (house.hasCanonicalFacts) {
    return fields.any((field) {
      final fact = house.accuracy(field);
      return fact?.value?.trim().isNotEmpty == true &&
          fact!.confidence != BuildingFactConfidence.unknown &&
          fact.confidence != BuildingFactConfidence.conflict;
    });
  }
  // Old server rows already contain stored fields. Never call this verified.
  return [
    house.year,
    house.purpose?.now,
    house.purpose?.was,
    house.architect,
    house.style,
  ].any((it) => it?.trim().isNotEmpty == true);
}

class _SamuiFeedState extends State<SamuiFeed> {
  // Metadata only; the rows remain in the existing owner-scoped CityCubit.
  // A new owner scope has a new cubit and cannot access this view state.
  static final _viewState = Expando<Map<String, ({
    int pages, int? next, int? total, bool showCatalogue, _FeedFilter filter,
  })>>();
  final _repository = CityFeatureRepository();
  late final StreamSubscription<void> _changes;
  late final StreamSubscription<({String city, String id, String revision})> _facts;
  bool _refreshPending = false;
  Timer? _refreshTimer;
  int _loadedPages = 0;
  List<HouseData>? _houses;
  Set<String> _featuredIds = const {};
  bool _showCatalogue = false;
  int? _next, _total;
  bool _busy = true;
  int? _failedOffset;
  int _generation = 0;
  _FeedFilter _filter = _FeedFilter.all;
  @override
  void initState() {
    super.initState();
    final city = context.read<CityCubit>();
    _houses = city.feedCache(widget.cityId);
    _featuredIds = city.featuredFeedCache(widget.cityId);
    final saved = _viewState[city]?[widget.cityId];
    if (_houses != null && saved != null) {
      _loadedPages = saved.pages;
      _next = saved.next;
      _total = saved.total;
      _showCatalogue = saved.showCatalogue;
      _filter = saved.filter;
    }
    _changes = city.feedChanges.listen((_) {
      _markDirty();
    });
    _facts = city.committedBuildingFacts.listen((event) {
      if (event.city == widget.cityId) _markDirty();
    });
    _fetch();
  }

  @override
  void dispose() {
    _generation++;
    _changes.cancel();
    _facts.cancel();
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _rememberView() {
    final city = context.read<CityCubit>();
    final states = _viewState[city] ??= {};
    states[widget.cityId] = (
      pages: _loadedPages, next: _next, total: _total,
      showCatalogue: _showCatalogue, filter: _filter,
    );
  }

  void _markDirty() {
    if (!mounted) return;
    if (_busy) {
      _refreshPending = true;
      return;
    }
    _refreshTimer ??= Timer(Duration.zero, () {
      _refreshTimer = null;
      if (!mounted) return;
      if (_busy) {
        _refreshPending = true;
      } else {
        _fetch();
      }
    });
  }

  Widget _bounded(Widget child) => widget.maxWidth == null
      ? child
      : Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.maxWidth!),
            child: SizedBox(width: double.infinity, child: child),
          ),
        );

  Future<void> _fetch({int offset = 0}) async {
    if (!mounted) return;
    final city = context.read<CityCubit>();
    if (!city.enabled || city.state.id != widget.cityId) return;
    final generation = ++_generation;
    if (!_busy)
      setState(() {
        _busy = true;
        _failedOffset = null;
      });
    try {
      var page = await _repository.houses(widget.cityId, offset: offset);
      if (!mounted || generation != _generation ||
          city.state.id != widget.cityId) return;
      final first = page;
      final ordinary = [...page.houses];
      var loaded = 1;
      if (offset == 0) {
        // An actual commit invalidates the loaded window, not the user's
        // pagination. Keep it visible and replace it atomically after reads.
        final seenOffsets = <int>{0};
        while (loaded < _loadedPages && page.nextOffset != null &&
            seenOffsets.add(page.nextOffset!)) {
          page = await _repository.houses(widget.cityId, offset: page.nextOffset!);
          if (!mounted || generation != _generation ||
              city.state.id != widget.cityId) return;
          ordinary.addAll(page.houses);
          loaded++;
        }
      }
      setState(() {
        if (offset == 0) {
          if (_featuredIds.isEmpty && first.featured.isNotEmpty && !_showCatalogue) {
            _filter = _FeedFilter.all;
          }
          _featuredIds = first.featured.map((house) => house.featureId!).toSet();
        }
        // Keep each published curated card first and exactly once.
        final items = <String?, HouseData>{};
        for (final house in [
          if (offset == 0) ...first.featured else ...?_houses,
          ...ordinary,
        ]) {
          items.putIfAbsent(house.featureId, () => house);
        }
        _houses = items.values.toList();
        city.storeFeed(widget.cityId, _houses!, featuredIds: _featuredIds);
        _loadedPages = offset == 0 ? loaded : _loadedPages + 1;
        _next = page.nextOffset;
        _total = first.total;
        _busy = false;
        _failedOffset = null;
        _rememberView();
      });
    } catch (_) {
      if (!mounted ||
          generation != _generation ||
          city.state.id != widget.cityId)
        return;
      setState(() {
        _busy = false;
        _failedOffset = offset;
      });
    } finally {
      if (mounted && generation == _generation && _refreshPending) {
        _refreshPending = false;
        _markDirty();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final houses = _houses;
    final failedOffset = _failedOffset;
    final curatedOnly = _featuredIds.isNotEmpty && !_showCatalogue;
    final displayed = curatedOnly
        ? houses?.where((house) => _featuredIds.contains(house.featureId)).toList()
        : houses;
    final visible =
        displayed
            ?.where(
              (house) => switch (_filter) {
                _FeedFilter.all => true,
                _FeedFilter.photo => house.photo != null,
                _FeedFilter.facts => _hasDetails(house),
              },
            )
            .toList() ??
        const <HouseData>[];
    final city = context.watch<CityCubit>().state;
    if (city.id != widget.cityId) return const SliverToBoxAdapter();
    final metro = city.metropolis;
    final heading = switch (widget.cityId) {
      'msk' => 'Здания Москвы',
      'bangkok' => 'Здания Бангкока',
      'nyc' => 'Здания Нью-Йорка',
      _ => 'Здания Самуи',
    };
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (metro)
          CityAdditionalInformation(cities: [city], total: _total, searchHome: true),
        if (houses?.isNotEmpty != true &&
            city.footprints &&
            context.watch<CityCubit>().enabled)
          Align(alignment: Alignment.centerLeft, child: _MapLink()),
        if (houses?.isNotEmpty == true) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    heading,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (city.footprints && context.watch<CityCubit>().enabled)
                  const _MapLink(),
              ],
            ),
          ),
          // A one-item first page has nothing to compare. Keep the existing
          // card visible on compact screens; reveal filters once they help,
          // or retain them when a selected filter is active.
          if (!curatedOnly &&
              (displayed!.length > 1 || _filter != _FeedFilter.all))
            _FeedFilters(
              selected: _filter,
              onChanged: (value) => setState(() {
                _filter = value;
                _rememberView();
              }),
              shown: visible.length,
              loaded: displayed!.length,
            ),
          if (visible.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'На загруженных страницах пока нет подходящих объектов.',
              ),
            ),
        ],
      ],
    );
    final footer = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_busy)
          const Padding(
            padding: EdgeInsets.all(12),
            child: LinearProgressIndicator(),
          ),
        if (failedOffset != null) ...[
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              houses?.isNotEmpty == true
                  ? 'Не удалось обновить базу. Показаны сохранённые сведения.'
                  : metro
                  ? 'Не удалось загрузить базу города. Попробуйте позже.'
                  : 'Не удалось загрузить базу Самуи. Попробуйте позже.',
            ),
          ),
          TextButton(
            onPressed: () => _fetch(offset: failedOffset),
            child: const Text('Повторить'),
          ),
        ] else if (houses != null && houses.isEmpty && !_busy)
          if (metro)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'В каталоге пока нет опубликованных карточек. Выберите контур на карте или попробуйте поиск по названию.',
              ),
            )
          else
            const SamuiExamples(),
        if (curatedOnly && (houses?.length ?? 0) > _featuredIds.length ||
            (!_busy && failedOffset == null && _next != null))
          TextButton(
            key: ValueKey('${widget.cityId}-more'),
            onPressed: _busy ? null : () {
              if (curatedOnly) {
                setState(() {
                  _showCatalogue = true;
                  _filter = _FeedFilter.all;
                  _rememberView();
                });
                if ((houses?.length ?? 0) == _featuredIds.length && _next != null) {
                  _fetch(offset: _next!);
                }
              } else {
                _fetch(offset: _next!);
              }
            },
            child: const Text('Показать ещё'),
          ),
      ],
    );
    final indices = {
      for (final (index, house) in visible.indexed)
        ValueKey('feed-house-${house.cityId}-${house.featureId}'): index,
    };
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: _bounded(header)),
        SliverList.builder(
          itemCount: visible.length,
          findChildIndexCallback: (key) => indices[key],
          itemBuilder: (context, index) {
            final house = visible[index];
            return KeyedSubtree(
              key: ValueKey('feed-house-${house.cityId}-${house.featureId}'),
              child: _bounded(widget.card(context, house)),
            );
          },
        ),
        SliverToBoxAdapter(child: _bounded(footer)),
      ],
    );
  }
}

class _MapLink extends StatelessWidget {
  const _MapLink();
  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: const ValueKey('feed-open-map'),
    onPressed: () => context.read<NavigatorBloc>().add(
      const NavigatorChangePageByIndex(SteriaDestination.map),
    ),
    icon: const Icon(CupertinoIcons.map, size: 20),
    label: const Text('На карте'),
  );
}

/// A local filter over already loaded rows. Changing the filter does not
/// refresh, alter pagination, or claim coverage outside the loaded list.
class _FeedFilters extends StatelessWidget {
  const _FeedFilters({
    required this.selected,
    required this.onChanged,
    required this.shown,
    required this.loaded,
  });
  final _FeedFilter selected;
  final ValueChanged<_FeedFilter> onChanged;
  final int shown, loaded;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final item in _FeedFilter.values) ...[
                  if (item != _FeedFilter.all) const SizedBox(width: 6),
                  if (colors == null)
                    ChoiceChip(
                      key: ValueKey('feed-filter-${item.name}'),
                      label: Text(item.label),
                      selected: selected == item,
                      onSelected: (_) => onChanged(item),
                    )
                  else
                    Semantics(
                      selected: selected == item,
                      child: Pressable(
                        key: ValueKey('feed-filter-${item.name}'),
                        onTap: () => onChanged(item),
                        child: GlassSurface(
                          radius: 22,
                          blur: false,
                          minTint: selected == item ? .88 : .55,
                          shadow: false,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 20),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (selected == item) ...[
                                  Icon(
                                    CupertinoIcons.check_mark,
                                    size: 15,
                                    color: colors.accent,
                                  ),
                                  const SizedBox(width: 5),
                                ],
                                Text(
                                  item.label,
                                  style: TextStyle(
                                    color: selected == item
                                        ? colors.accent
                                        : colors.label,
                                    fontWeight: selected == item
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Показано $shown из $loaded загруженных',
            key: const ValueKey('feed-filter-count'),
            style: TextStyle(
              color:
                  colors?.secondaryLabel ??
                  Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}
