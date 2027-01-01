import 'package:steriaf/api/owner_http.dart' show publicGuest,accessEpoch,accessEpochIsCurrent;
import 'steria_motion.dart';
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
import 'catalogue_loading.dart';
import 'steria_feedback.dart';

/// The shared read-only catalogue. Rows are built by the very same card
/// widgets as Saint Petersburg; a city with no verified records has examples,
/// not invented history. A failed refresh retains the last confirmed page.
class SamuiFeed extends StatefulWidget {
  const SamuiFeed({super.key, required this.card, this.cityId = 'samui', this.maxWidth});
  final String cityId;
  final double? maxWidth;
  final Widget Function(BuildContext, HouseData) card;

  Widget _bounded(Widget child) => maxWidth == null
      ? child
      : Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth!),
            child: SizedBox(width: double.infinity, child: child),
          ),
        );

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

ValueKey<String> _rowKey(HouseData house) =>
    ValueKey('feed-house-${house.cityId}-${house.featureId ?? house.legacyId}');

/// One index serves both first-wins deduplication and sliver key lookup.
/// Pages only append. A refresh replaces the whole window, even at equal size.
class _FeedRows {
  final items = <HouseData>[];
  final indices = <Key, int>{};

  void addAll(Iterable<HouseData> houses) {
    for (final house in houses) {
      final key = _rowKey(house);
      if (indices.containsKey(key)) continue;
      indices[key] = items.length;
      items.add(house);
    }
  }
}

class _SamuiFeedState extends State<SamuiFeed> with SingleTickerProviderStateMixin {
  // Metadata only; the rows remain in the existing owner-scoped CityCubit.
  // A new owner scope has a new cubit and cannot access this view state.
  static final _viewState = Expando<Map<String, ({
    int pages, int? next, int? total, bool showCatalogue, _FeedFilter filter,
  })>>();
  final _repository = CityFeatureRepository();
  final _scopeEpoch=accessEpoch;
  late final StreamSubscription<void> _changes;
  late final StreamSubscription<({String city, String id, String revision})> _facts;
  bool _refreshPending = false;
  Timer? _refreshTimer;
  int _loadedPages = 0;
  int _loadingOffset = 0;
  late final AnimationController _filterFade;
  _FeedRows? _catalogue;
  _FeedRows? _filtered;
  (_FeedRows, int, SamuiFeed)? _listInputs;
  late SliverList _list;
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
    _filterFade = AnimationController(
      vsync: this,
      value: 1,
      duration: SteriaMotion.reducedFade,
    );
    final city = context.read<CityCubit>();
    final cached = city.feedCache(widget.cityId);
    if (cached != null) _catalogue = _FeedRows()..addAll(cached);
    _featuredIds = city.featuredFeedCache(widget.cityId);
    final saved = _viewState[city]?[widget.cityId];
    if (cached != null && saved != null) {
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
    _filterFade.dispose();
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

  void _chooseFilter(_FeedFilter value) {
    if (_filter == value) return;
    setState(() {
      _filter = value;
      _filtered = null;
      _rememberView();
    });
    // Retain only the new local projection, never keep stale actionable rows.
    // One short opacity transition for the current viewport, no idle ticker.
    if (MediaQuery.disableAnimationsOf(context)) {
      _filterFade.value = 1;
    } else {
      _filterFade.forward(from: 0);
    }
  }

  Future<void> _fetch({int offset = 0}) async {
    if (!mounted || !accessEpochIsCurrent(_scopeEpoch)) return;
    final city = context.read<CityCubit>();
    if (!city.enabled || city.state.id != widget.cityId) return;
    final generation = ++_generation;
    _loadingOffset = offset;
    if (!_busy)
      setState(() {
        _busy = true;
        _failedOffset = null;
      });
    try {
      final limit = publicGuest && widget.cityId == 'spb' ? 6 : 20;
      var page = await _repository.houses(widget.cityId, offset: offset, limit: limit);
      if (!mounted || !accessEpochIsCurrent(_scopeEpoch) || generation != _generation ||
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
          page = await _repository.houses(widget.cityId, offset: page.nextOffset!, limit: limit);
          if (!mounted || !accessEpochIsCurrent(_scopeEpoch) || generation != _generation ||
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
          _catalogue = _FeedRows()..addAll(first.featured);
          _filtered = null;
        }
        final catalogue = _catalogue!;
        final start = catalogue.items.length;
        catalogue.addAll(ordinary);
        // Only filter genuinely new rows. A duplicate must never replace a
        // curated photo or introduce a previously excluded card.
        _filtered?.addAll(catalogue.items.skip(start).where(_matches));
        city.storeFeed(widget.cityId, catalogue.items, featuredIds: _featuredIds);
        _loadedPages = offset == 0 ? loaded : _loadedPages + 1;
        _next = page.nextOffset;
        _total = first.total;
        _busy = false;
        _failedOffset = null;
        _rememberView();
      });
    } catch (_) {
      if (!mounted || !accessEpochIsCurrent(_scopeEpoch) ||
          generation != _generation ||
          city.state.id != widget.cityId)
        return;
      setState(() {
        _busy = false;
        _failedOffset = offset;
      });
    } finally {
      if (mounted && accessEpochIsCurrent(_scopeEpoch) && generation == _generation && _refreshPending) {
        _refreshPending = false;
        _markDirty();
      }
    }
  }

  bool get _curatedOnly => _featuredIds.isNotEmpty && !_showCatalogue;

  bool _matches(HouseData house) {
    if (_curatedOnly && !_featuredIds.contains(house.featureId)) return false;
    return switch (_filter) {
      _FeedFilter.all => true,
      _FeedFilter.photo => house.photo != null,
      _FeedFilter.facts => _hasDetails(house),
    };
  }

  // Replacing a delegate for a footer update rebuilds every mounted row.
  // A new parent can supply a different card, width or captured state.
  SliverList _cards(_FeedRows rows) {
    final inputs = (rows, rows.items.length, widget);
    if (_listInputs != inputs) {
      _listInputs = inputs;
      _list = SliverList.builder(
        itemCount: rows.items.length,
        findChildIndexCallback: (key) => rows.indices[key],
        itemBuilder: (context, index) {
          final house = rows.items[index];
          return _FeedRow(
            key: _rowKey(house),
            feed: widget,
            house: house,
            fade: _filterFade,
          );
        },
      );
    }
    return _list;
  }

  @override
  Widget build(BuildContext context) {
    final houses = _catalogue?.items;
    final failedOffset = _failedOffset;
    final curatedOnly = _curatedOnly;
    final city = context.watch<CityCubit>().state;
    if (city.id != widget.cityId) return const SliverToBoxAdapter();
    final rows = !curatedOnly && _filter == _FeedFilter.all
        ? _catalogue ?? _FeedRows()
        : _filtered ??= (_FeedRows()..addAll(houses!.where(_matches)));
    final visible = rows.items;
    final metro = city.metropolis;
    final heading = switch (widget.cityId) {
      'spb' => 'Здания Петербурга',
      'msk' => 'Здания Москвы',
      'bangkok' => 'Здания Бангкока',
      'nyc' => 'Здания Нью-Йорка',
      _ => 'Здания Самуи',
    };
    final initialLoading = _busy && houses == null;
    final loadingMore = _busy && _loadingOffset > 0;
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (metro)
          CityAdditionalInformation(cities: [city], total: _total, searchHome: true),
        if (houses?.isNotEmpty != true && !initialLoading &&
            city.footprints &&
            context.watch<CityCubit>().enabled)
          Align(alignment: Alignment.centerLeft, child: _MapLink()),
        if (houses?.isNotEmpty == true || initialLoading)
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
        if (houses?.isNotEmpty == true) ...[
          // A one-item first page has nothing to compare. Keep the existing
          // card visible on compact screens; reveal filters once they help,
          // or retain them when a selected filter is active.
          if (!curatedOnly &&
              (houses!.length > 1 || _filter != _FeedFilter.all))
            _FeedFilters(
              selected: _filter,
              onChanged: _chooseFilter,
              shown: visible.length,
              loaded: houses.length,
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
        if (failedOffset != null)
          SteriaInlineNotice(
            key: const ValueKey('feed-error-notice'),
            message: publicGuest && widget.cityId == 'spb' && houses == null
                ? 'Каталог Петербурга пока недоступен. Воспользуйтесь поиском.'
                : houses?.isNotEmpty == true
                ? 'Не удалось обновить базу. Показаны сохранённые сведения.'
                : metro || publicGuest
                ? 'Не удалось загрузить базу города. Попробуйте позже.'
                : 'Не удалось загрузить базу Самуи. Попробуйте позже.',
            retry: () => _fetch(offset: failedOffset),
          )
        else if (houses != null && houses.isEmpty && !_busy)
          if (metro || publicGuest)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'В каталоге пока нет опубликованных карточек. Выберите контур на карте или попробуйте поиск по названию.',
              ),
            )
          else
            const SamuiExamples(),
        if (curatedOnly && (houses?.length ?? 0) > _featuredIds.length ||
            (failedOffset == null && _next != null && houses?.isNotEmpty == true))
          TextButton(
            key: ValueKey('${widget.cityId}-more'),
            onPressed: _busy ? null : () {
              if (curatedOnly) {
                setState(() {
                  _showCatalogue = true;
                  _filtered = null;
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
            child: Text(_busy ? (loadingMore ? 'Загружаю ещё…' : 'Обновляю…') : 'Показать ещё'),
          ),
        if (initialLoading || loadingMore)
          DelayedStaticLoading(
            key: ValueKey('feed-skeleton-$_generation'),
            reserveSpace: true,
            child: const CatalogueSkeletonCards(),
          )
        else if (_busy)
          DelayedStaticLoading(
            key: ValueKey('feed-revalidate-$_generation'),
            child: const StaticLoadingLabel('Обновляю сохранённые карточки…'),
          ),
      ],
    );
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: widget._bounded(header)),
        _cards(rows),
        SliverToBoxAdapter(child: widget._bounded(footer)),
      ],
    );
  }
}

/// Keep the built child only for the lifetime of this mounted sliver row.
/// An append revisits the existing indices, but their card inputs are intact.
class _FeedRow extends StatefulWidget {
  const _FeedRow({
    required super.key,
    required this.feed,
    required this.house,
    required this.fade,
  });

  final SamuiFeed feed;
  final HouseData house;
  final Animation<double> fade;

  @override
  State<_FeedRow> createState() => _FeedRowState();
}

class _FeedRowState extends State<_FeedRow> {
  Widget? _child;

  @override
  void didUpdateWidget(_FeedRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.feed != oldWidget.feed || widget.house != oldWidget.house) {
      _child = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _child = null;
  }

  @override
  Widget build(BuildContext context) => _child ??= AnimatedBuilder(
    animation: widget.fade,
    child: widget.feed._bounded(widget.feed.card(context, widget.house)),
    builder: (context, child) =>
        widget.fade.value == 1 || MediaQuery.disableAnimationsOf(context)
            ? child!
            : Opacity(opacity: .72 + .28 * widget.fade.value, child: child),
  );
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
          Semantics(
            liveRegion: true,
            child: Text(
              'Показано $shown из $loaded загруженных',
              key: const ValueKey('feed-filter-count'),
              style: TextStyle(
                color: colors?.secondaryLabel ?? Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
