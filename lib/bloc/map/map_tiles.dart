import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:steriaf/bloc/map/city_features.dart';

/// A fixed square of the world map (Web Mercator, as of the base map). The
/// outlines are the same at every zoom, so a square is loaded only once.
class MapTile {
  const MapTile(this.z, this.x, this.y);

  factory MapTile.at(int z, double longitude, double latitude) {
    final count = 1 << z;
    final sin = math.sin(latitude.clamp(-85.0, 85.0) * math.pi / 180);
    final x = (longitude + 180) / 360 * count;
    final y = (.5 - math.log((1 + sin) / (1 - sin)) / (4 * math.pi)) * count;
    return MapTile(z, x.floor().clamp(0, count - 1), y.floor().clamp(0, count - 1));
  }

  final int z, x, y;

  MapArea get area {
    final count = 1 << z;
    double lon(int x) => x / count * 360 - 180;
    double lat(int y) {
      final n = math.pi * (1 - 2 * y / count);
      return math.atan((math.exp(n) - math.exp(-n)) / 2) * 180 / math.pi;
    }

    return (west: lon(x), south: lat(y + 1), east: lon(x + 1), north: lat(y));
  }

  List<MapTile> get parts => [
    for (final dy in const [0, 1])
      for (final dx in const [0, 1]) MapTile(z + 1, x * 2 + dx, y * 2 + dy),
  ];

  bool touches(MapArea other) {
    final own = area;
    return own.west < other.east && own.east > other.west &&
        own.south < other.north && own.north > other.south;
  }

  @override
  bool operator ==(Object other) =>
      other is MapTile && other.z == z && other.x == x && other.y == y;
  @override
  int get hashCode => Object.hash(z, x, y);
}

class _Loaded {
  _Loaded(this.page);
  final FeaturePage page;
  bool stale = false;

  /// The server had more buildings than it sends at once: the quarters of this
  /// square are loaded too. Until then these buildings are shown.
  bool split = false;
}

/// The outlines of one city, kept by fixed squares.
///
/// [want] names the visible area and the area around it. Missing squares are
/// requested at once, the visible ones first; a square that is no longer
/// wanted is not requested, but an answer on its way is always kept.
class MapTileStore {
  MapTileStore({required this.load, required this.onChanged});

  final Future<FeaturePage> Function(MapTile tile) load;

  /// A square has arrived, failed or is asked for again.
  final void Function() onChanged;

  /// About 700 m in Moscow: a phone shows two to six of them at a usual zoom.
  static const tileZoom = 15;
  static const _deepestZoom = 17;
  static const _parallel = 6;
  static const _busyRetries = 3;

  /// Buildings kept in memory outside the wanted area.
  static const _keptFeatures = 6000;

  final _loaded = LinkedHashMap<MapTile, _Loaded>();
  final _running = <MapTile, Set<String>>{};
  final _failed = <MapTile>{};
  final _busy = <MapTile, int>{};
  final _timers = <Timer>{};
  MapArea? _visible;
  List<MapTile> _wanted = const [];
  FeaturePage? _page;
  List<_Loaded> _pageParts = const [];
  bool _disposed = false;

  static List<MapTile> _cover(MapArea area) {
    final from = MapTile.at(tileZoom, area.west, area.north);
    final to = MapTile.at(tileZoom, area.east, area.south);
    return [
      for (var y = from.y; y <= to.y; y++)
        for (var x = from.x; x <= to.x; x++) MapTile(tileZoom, x, y),
    ];
  }

  /// Returns whether other squares are wanted than before.
  bool want(MapArea visible, MapArea around) {
    final before = _visible;
    _visible = visible;
    // A square that failed unseen gets another attempt once it is on screen.
    _failed.removeWhere((tile) => tile.touches(visible) &&
        (before == null || !tile.touches(before)));
    final next = _cover(around);
    final same = next.length == _wanted.length && next.isNotEmpty &&
        next.first == _wanted.first && next.last == _wanted.last;
    if (!same) {
      // Going back to a place is a new, free attempt.
      _failed.removeWhere((tile) => !tile.touches(around));
      final middleX = (next.first.x + next.last.x) / 2;
      final middleY = (next.first.y + next.last.y) / 2;
      double distance(MapTile tile) =>
          math.pow(tile.x - middleX, 2) + math.pow(tile.y - middleY, 2).toDouble();
      _wanted = next;
      _order = [...next]..sort((a, b) => distance(a).compareTo(distance(b)));
      _trim();
    }
    _pump();
    return !same;
  }

  List<MapTile> _order = const [];

  void forget() {
    _wanted = _order = const [];
    _visible = null;
  }

  /// The squares to have now: a crowded square is replaced by its quarters.
  Iterable<MapTile> _leaves(Iterable<MapTile> tiles) sync* {
    for (final tile in tiles) {
      if (_loaded[tile]?.split == true) {
        yield* _leaves(tile.parts);
      } else {
        yield tile;
      }
    }
  }

  Iterable<MapTile> get _visibleLeaves sync* {
    final visible = _visible;
    if (visible == null) return;
    yield* _leaves(_order).where((tile) => tile.touches(visible));
  }

  bool get visibleLoading => _visibleLeaves.any((tile) =>
      !_failed.contains(tile) &&
      (!_loaded.containsKey(tile) || _running.containsKey(tile)));
  bool get visibleFailed => _visibleLeaves.any(_failed.contains);
  bool get visibleTruncated =>
      _visibleLeaves.any((tile) => _loaded[tile]?.page.truncated == true);

  /// Everything loaded in the wanted squares, each building once. The same
  /// object while nothing changed. Null before the first answer.
  FeaturePage? get page {
    final parts = <_Loaded>[];
    void collect(MapTile tile) {
      final own = _loaded[tile];
      if (own == null) return;
      if (!own.split) {
        parts.add(own);
        return;
      }
      final quarters = tile.parts;
      // The incomplete answer stays until all the quarters are there.
      if (!quarters.every(_loaded.containsKey)) parts.add(own);
      quarters.forEach(collect);
    }

    _wanted.forEach(collect);
    if (parts.isEmpty) return null;
    final old = _pageParts;
    if (_page != null && old.length == parts.length &&
        Iterable<int>.generate(parts.length).every((i) => identical(old[i], parts[i]))) {
      return _page;
    }
    _pageParts = parts;
    final seen = <String>{};
    final features = [
      for (final part in parts)
        for (final feature in part.page.features)
          if (seen.add(feature.id)) feature,
    ];
    final truncated = parts.any((part) => part.page.truncated);
    // A new square without buildings is no reason to draw everything anew.
    if (_page case final same? when same.truncated == truncated && listEquals(same.features, features)) {
      return same;
    }
    return _page = FeaturePage(features, truncated);
  }

  void retry() {
    _failed.clear();
    _busy.clear();
    _pump(stale: true);
  }

  /// The facts of a building have changed. Returns whether [refresh] has
  /// something to load for the wanted area, now or after the running requests.
  bool invalidate(String id) {
    for (final ids in _running.values) {
      ids.add(id);
    }
    final wanted = _leaves(_wanted).toSet();
    _loaded.removeWhere((tile, part) {
      if (!part.page.features.any((it) => it.id == id)) return false;
      if (wanted.contains(tile)) {
        part.stale = true;
        return false;
      }
      return !part.split;
    });
    return _running.isNotEmpty || hasStale;
  }

  bool get running => _running.isNotEmpty;
  bool get hasStale => _leaves(_wanted).any((tile) => _loaded[tile]?.stale == true);

  void refresh() => _pump(stale: true);

  void _pump({bool stale = false}) {
    if (_disposed) return;
    final visible = _visible;
    if (visible == null) return;
    bool missing(MapTile tile) =>
        !_running.containsKey(tile) && !_failed.contains(tile) &&
        !_waiting.contains(tile) &&
        (!_loaded.containsKey(tile) || stale && _loaded[tile]!.stale);
    final leaves = _leaves(_order).where(missing).toList();
    for (final tile in [
      ...leaves.where((tile) => tile.touches(visible)),
      ...leaves.where((tile) => !tile.touches(visible)),
    ]) {
      if (_running.length >= _parallel) {
        // The rest of a refresh continues after an answer.
        _refreshing = stale || _refreshing;
        return;
      }
      unawaited(_fetch(tile));
    }
    if (stale) _refreshing = false;
  }

  bool _refreshing = false;
  final _waiting = <MapTile>{};

  Future<void> _fetch(MapTile tile) async {
    final changed = _running[tile] = {};
    try {
      final page = await load(tile);
      if (_disposed) return;
      // An overloaded server answers «incomplete» without a single building.
      if (page.truncated && page.features.isEmpty) {
        final attempt = _busy[tile] = (_busy[tile] ?? 0) + 1;
        if (attempt > _busyRetries) {
          _failed.add(tile);
          return;
        }
        _waiting.add(tile);
        late final Timer timer;
        timer = Timer(Duration(milliseconds: 400 * attempt), () {
          _timers.remove(timer);
          _waiting.remove(tile);
          _pump();
        });
        _timers.add(timer);
        return;
      }
      _busy.remove(tile);
      _loaded.remove(tile);
      _loaded[tile] = _Loaded(page)
        ..split = page.truncated && tile.z < _deepestZoom
        ..stale = page.features.any((it) => changed.contains(it.id));
      _trim();
    } catch (_) {
      if (!_disposed) _failed.add(tile);
    } finally {
      _running.remove(tile);
      if (!_disposed) {
        _pump(stale: _refreshing);
        onChanged();
      }
    }
  }

  void _trim() {
    bool inUse(MapTile tile) {
      var base = tile;
      while (base.z > tileZoom) {
        base = MapTile(base.z - 1, base.x ~/ 2, base.y ~/ 2);
      }
      return _wanted.contains(base);
    }

    final spare = [for (final tile in _loaded.keys) if (!inUse(tile)) tile];
    var count = 0;
    for (final tile in spare.reversed) {
      count += _loaded[tile]!.page.features.length + 1;
      if (count > _keptFeatures) _loaded.remove(tile);
    }
  }

  void dispose() {
    _disposed = true;
    for (final timer in _timers) {
      timer.cancel();
    }
  }
}
