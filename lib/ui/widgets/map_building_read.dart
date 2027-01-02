import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:steriaf/bloc/city/city_identity.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/bloc/map/city_features.dart';

/// Partial positions may read exactly one canonical feature. The interface
/// has no write, photo, illustrated-media or card-entry method at all.
typedef MapFeatureRead = Future<FeatureDetail> Function(String city, String id);

enum MapBuildingReadStatus { idle, waiting, loading, ready, failed }

@immutable
class MapBuildingReadSnapshot {
  const MapBuildingReadSnapshot({
    this.seed,
    this.detail,
    this.status = MapBuildingReadStatus.idle,
    this.exactLegacyRecord=false,
  });

  final HouseData? seed;
  final FeatureDetail? detail;
  final MapBuildingReadStatus status;
  final bool exactLegacyRecord;

  /// The outer exact response is validated before this is constructed. SPb
  /// still needs the legacy ID from its precise detail envelope, not a hash
  /// guessed from the preview address or contour geometry.
  HouseData? get house {
    final original = seed;
    final result = detail;
    if (original == null || result == null) return original;
    if (original.cityId == 'spb') {
      final legacy = result.house;
      if (legacy != null) return legacy;
    }
    return result.displayHouse(original);
  }

  bool get waiting => status == MapBuildingReadStatus.waiting ||
      status == MapBuildingReadStatus.loading;
}

/// Exact JSON records, never decoded media. Lives for the active
/// city/account scope, including tab remounts. A committed facts revision
/// invalidates only that building; an authority change clears the scope.
class MapBuildingReadCache {
  final _details=<String,FeatureDetail>{};
  final _revisions=<String,String>{};
  int _epoch=0;

  /// The map can re-use the exact card metadata, without starting a read.
  HousePhoto? cachedPhoto(String city,String id) {
    final detail=_details[MapBuildingReadController.key(city,id)];
    if(detail==null||detail.json['city']!=city||detail.json['id']!=id)return null;
    return detail.house?.photo;
  }

  void invalidate(String city,String id,String revision){
    if(revision.isEmpty)return;
    final key=MapBuildingReadController.key(city,id);
    if(_revisions[key]==revision)return;
    _revisions[key]=revision;_details.remove(key);
  }
  void reset(){_epoch++;_details.clear();_revisions.clear();}
}

/// One coordinator per owner map lifetime. The selected exact identity is
/// immediately visible; only the last stable selection dispatches a read.
/// A result for a stale identity or revision cannot change the current card.
class MapBuildingReadController extends ChangeNotifier {
  MapBuildingReadController({required MapFeatureRead read,
    this.debounce = const Duration(milliseconds: 150),MapBuildingReadCache? cache})
      : _read = read,_cacheState=cache??MapBuildingReadCache(),_ownsCache=cache==null;

  final MapFeatureRead _read;
  final Duration debounce;
  final MapBuildingReadCache _cacheState;
  final bool _ownsCache;
  Map<String,FeatureDetail> get _cache=>_cacheState._details;
  Map<String,String> get _revisions=>_cacheState._revisions;
  final _observedRevisions=<String,String>{};
  final _inflight = <(String, String), Future<FeatureDetail>>{};
  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;
  MapBuildingReadSnapshot _snapshot = const MapBuildingReadSnapshot();
  MapBuildingReadSnapshot get snapshot => _snapshot;

  static String key(String city, String id) => '$city/$id';
  static String? identity(HouseData seed) {
    final id = seed.featureId;
    return CityIdentity.ids.contains(seed.cityId) &&
        CityIdentity.acceptsFeature(seed.cityId, id) ? key(seed.cityId, id!) : null;
  }

  void _emit(MapBuildingReadSnapshot value) {
    if (_disposed) return;
    _snapshot = value;
    notifyListeners();
  }

  void select(HouseData seed) {
    if (_disposed) return;
    final selected = identity(seed);
    final previous = _snapshot.seed;
    if (selected != null && previous != null && identity(previous) == selected &&
        _snapshot.status != MapBuildingReadStatus.failed) return;
    _timer?.cancel();
    final generation = ++_generation;
    if (selected == null) {
      _emit(MapBuildingReadSnapshot(seed: seed, status: MapBuildingReadStatus.failed));
      return;
    }
    _observedRevisions[selected]=_revisions[selected]??'';
    final cached = _cache[selected];
    if (cached != null) {
      _emit(MapBuildingReadSnapshot(seed: seed, detail: cached,
        status: MapBuildingReadStatus.ready));
      return;
    }
    _emit(MapBuildingReadSnapshot(seed: seed, status: MapBuildingReadStatus.waiting));
    _timer = Timer(debounce, () => unawaited(_load(seed, selected, generation)));
  }

  /// Architect/nearby lists already supply an exact legacy Petersburg
  /// database record; never invent a contour ID to query another building.
  void selectLegacy(HouseData record){
    if(_disposed)return;
    _timer?.cancel();_generation++;
    final valid=record.cityId=='spb'&&BuildingShareTarget.forHouse(record)!=null;
    _emit(MapBuildingReadSnapshot(seed:record,status:valid?MapBuildingReadStatus.ready:MapBuildingReadStatus.failed,exactLegacyRecord:valid));
  }

  Future<void> _load(HouseData seed, String selected, int generation) async {
    if (_disposed || generation != _generation) return;
    final revision = _revisions[selected] ?? '';
    final scope=_cacheState._epoch;
    final requestKey = (selected, revision);
    _emit(MapBuildingReadSnapshot(seed: seed, status: MapBuildingReadStatus.loading));
    Future<FeatureDetail>? request;
    try {
      request = _inflight.putIfAbsent(requestKey, () async {
        final result = await _read(seed.cityId, seed.featureId!);
        if (result.json['city'] != seed.cityId || result.json['id'] != seed.featureId) {
          throw const FormatException('mismatched map feature identity');
        }
        return result;
      });
      final result = await request;
      if (_disposed || scope!=_cacheState._epoch ||
          revision != (_revisions[selected] ?? '')) return;
      // Exact read remains cached for the current city/account scope even if
      // a newer selection is visible. No stored media bytes or speculative GETs.
      _cache[selected] = result;
      if(generation!=_generation)return;
      _emit(MapBuildingReadSnapshot(seed: seed, detail: result,
        status: MapBuildingReadStatus.ready));
    } catch (_) {
      if (_disposed || generation != _generation) return;
      _emit(MapBuildingReadSnapshot(seed: seed, status: MapBuildingReadStatus.failed));
    } finally {
      if (request != null && identical(_inflight[requestKey], request)) _inflight.remove(requestKey);
    }
  }

  void retry() {
    final seed = _snapshot.seed;
    if (seed != null && _snapshot.status == MapBuildingReadStatus.failed) select(seed);
  }

  /// The server's committed facts event is the authority for cache expiry.
  /// A mode toggle only changes the local projection, not the feature GET.
  void invalidate(String city, String id, String revision) {
    if (_disposed || revision.isEmpty) return;
    final selected = key(city,id);
    if (_observedRevisions[selected] == revision) return;
    _observedRevisions[selected]=revision;
    _cacheState.invalidate(city,id,revision);
    final seed = _snapshot.seed;
    if (seed == null || identity(seed) != selected) return;
    clear();
    select(seed);
  }

  void clear() {
    if (_disposed) return;
    _timer?.cancel();
    _generation++;
    _emit(const MapBuildingReadSnapshot());
  }

  /// Owner/city transitions discard every exact record and invalidate any
  /// already-sent response that still has the previous authority.
  void resetScope(){
    if(_disposed)return;
    _cacheState.reset();_observedRevisions.clear();_inflight.clear();clear();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _generation++;
    if(_ownsCache)_cacheState.reset();
    _observedRevisions.clear();_inflight.clear();
    super.dispose();
  }
}
