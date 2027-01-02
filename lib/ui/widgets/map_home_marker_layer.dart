import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:steriaf/api/owner_backend_image.dart';
import 'package:steriaf/api/owner_http.dart' as access;
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house_data.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/map/map_filter_model.dart';

import 'house_image.dart';
import 'map_building_read.dart';
import 'map_home_art.dart';
import 'map_home_landmarks.dart';
import 'map_overview_landmarks.dart';
import 'press_feedback.dart';
import 'selected_building_pin.dart';

class MapHomeMarkerLayer extends StatefulWidget {
  const MapHomeMarkerLayer({
    super.key,
    required this.cityId,
    required this.features,
    required this.selection,
    required this.selectedId,
    this.selectedPoint,
    required this.onSelected,
    this.cache,
    this.overviewLandmarks = const [],
    this.onOverviewSelected,
    this.markerPadding = EdgeInsets.zero,
  });

  final String cityId;
  final List<CityFeature> features;
  final MapFilterSelection selection;
  final String? selectedId;
  final LatLng? selectedPoint;
  final ValueChanged<CityFeature> onSelected;
  final MapBuildingReadCache? cache;
  final List<MapOverviewLandmark> overviewLandmarks;
  final ValueChanged<MapOverviewLandmark>? onOverviewSelected;
  final EdgeInsets markerPadding;

  @override
  State<MapHomeMarkerLayer> createState() => _MapHomeMarkerLayerState();
}

/// Prefer the largest outer component of a split building. Holes, the
/// duplicated closing vertex and unevenly sampled walls do not bias the pin.
LatLng? mapHomeAnchor(CityFeature feature) {
  if (feature.point != null) return feature.point;
  LatLng? best;
  double area = -1;
  for (final part in feature.rings) {
    if (part.isEmpty || part.first.isEmpty) continue;
    double west = 180, east = -180, north = -90, south = 90;
    for (final p in part.first) {
      if (p.longitude < west) west = p.longitude;
      if (p.longitude > east) east = p.longitude;
      if (p.latitude > north) north = p.latitude;
      if (p.latitude < south) south = p.latitude;
    }
    final a = (east - west) * (north - south);
    if (a <= area) continue;
    area = a;
    best = LatLng((south + north) / 2, (west + east) / 2);
  }
  return best;
}

typedef _OverviewAnchor = ({MapOverviewLandmark place, Offset point});
typedef _OverviewPlacement = ({
  _OverviewAnchor anchor,
  Rect icon,
  Rect? label,
  double displacement,
});

typedef _Candidate = ({
  CityFeature feature,
  LatLng point,
  String title,
  MapHomeLandmark? landmark,
});

/// Photo thumbnails are a projection of existing images. The cache key must
/// match the current owner generation, and even eviction between build and
/// image resolution cannot dispatch a new media request.
class _CachedOnly extends ImageProvider<OwnerBackendImage> {
  const _CachedOnly(this.image);
  final OwnerBackendImage image;
  @override
  Future<OwnerBackendImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(image);
  @override
  ImageStreamCompleter loadImage(
    OwnerBackendImage key,
    ImageDecoderCallback decode,
  ) => throw StateError('Map thumbnail left the image cache');
}

ImageProvider? _availablePhoto(HousePhoto? photo) {
  if (photo == null) return null;
  final provider = houseImage(photo);
  if (photo.asset != null) return ResizeImage(provider, width: 112);
  if (provider is! OwnerBackendImage ||
      !provider.policy.isCurrent(provider.generation) ||
      !provider.policy.owns(provider.uri))
    return null;
  final status = PaintingBinding.instance.imageCache.statusForKey(provider);
  if (status.pending || !(status.live || status.keepAlive)) return null;
  return _CachedOnly(provider);
}

class _MapHomeMarkerLayerState extends State<MapHomeMarkerLayer> {
  final _anchors = Expando<LatLng>();
  List<_Candidate>? _candidates;
  Object? _lastLayout;
  Widget? _layer;

  @override
  void didUpdateWidget(MapHomeMarkerLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cityId != oldWidget.cityId ||
        !identical(widget.features, oldWidget.features)) {
      _candidates = null;
    }
    // A new exact detail may now be available, even for an unchanged viewport.
    _lastLayout = null;
  }

  List<_Candidate> _prepare() {
    final places = <_Candidate>[],
        named = <_Candidate>[],
        others = <_Candidate>[];
    for (final feature in widget.features) {
      // Existing point geometry has its own exact semantic target and pin.
      if (feature.rings.isEmpty || feature.point != null) continue;
      final landmark = mapHomeLandmark(widget.cityId, feature.id);
      final name = feature.name.trim();
      if (landmark == null &&
          name.isEmpty &&
          (feature.hasMeaningfulInfo != true || feature.address.trim().isEmpty))
        continue;
      final point = (_anchors[feature] ??= mapHomeAnchor(feature));
      if (point == null) continue;
      final title = name.isNotEmpty
          ? name
          : landmark?.title ?? feature.address.trim();
      final group = landmark != null
          ? places
          : feature.hasMeaningfulInfo == true && name.isNotEmpty
          ? named
          : others;
      group.add((
        feature: feature,
        point: point,
        title: title,
        landmark: landmark,
      ));
    }
    return [...places, ...named, ...others];
  }

  @override
  Widget build(BuildContext context) {
    final prefs =
        context.watch<AppearanceCubit?>()?.state ?? const AppearanceState();
    if (prefs.homeMarkers == MapHomeMarkers.none ||
        (widget.features.isEmpty && widget.overviewLandmarks.isEmpty))
      return const SizedBox.shrink();
    final camera = MapCamera.of(context);
    final size = camera.nonRotatedSize;
    if (size.isEmpty) return const SizedBox.shrink();
    final labelHeight = prefs.homeLabels
        ? MediaQuery.textScalerOf(context).scale(12) * 2.6 + 2
        : 0.0;
    // flutter_map translates the existing markers continuously. Only repeat
    // decluttering when the guard band is crossed or scale changes.
    final origin = camera.pixelOrigin;
    final key = (
      prefs,
      size,
      labelHeight,
      camera.zoom,
      camera.rotation,
      (origin.dx / 48).floor(),
      (origin.dy / 48).floor(),
      access.OwnerAccessTransport.active,
      access.accessEpoch,
    );
    if (key == _lastLayout) return _layer!;
    final candidates = _candidates ??= _prepare();
    final wantPhotos =
        prefs.homeMarkers == MapHomeMarkers.photos || prefs.homePhotosOnly;
    final feed = wantPhotos
        ? context.read<CityCubit?>()?.feedCache(widget.cityId)
        : null;
    final feedPhotos = {
      if (feed != null)
        for (final house in feed)
          if (house.cityId == widget.cityId &&
              house.featureId != null &&
              house.photo != null)
            house.featureId!: house.photo!,
    };
    final markers = <Marker>[], occupied = <Rect>[], identities = <String>{};
    // A Petersburg address may have an exact point but no footprint ID.
    // Reserve the pin's screen space without inferring a building identity.
    if (widget.selectedPoint case final target?) {
      final tip = camera.latLngToScreenOffset(target);
      const size = SelectedBuildingPin.size;
      occupied.add((tip - Offset(size.width / 2, size.height)) & size);
    }
    final width = prefs.homeLabels ? 120.0 : 56.0;
    final height = 44.0 + labelHeight;
    final viewport = widget.markerPadding.deflateRect(Offset.zero & size);
    // Overview places have their own identity/scope and do not acquire the
    // building's factual category. A category filter applies to buildings.
    // Explicit no-markers/only-photos preferences still apply to both layers.
    if (!prefs.homePhotosOnly && widget.onOverviewSelected != null) {
      final iconWidth = size.width < 360 ? 44.0 : 56.0;
      final anchors = <_OverviewAnchor>[];
      for (final place in widget.overviewLandmarks) {
        if (place.cityId != widget.cityId || !identities.add(place.id))
          continue;
        final point = camera.latLngToScreenOffset(place.point);
        // At the island overview let an anchor behind a status/bottom control
        // remain eligible for a displaced illustration. Its true point stays.
        if (!viewport.contains(point) &&
            !(camera.zoom < 15 &&
              point.dx >= viewport.left && point.dx <= viewport.right &&
              point.dy >= 0 && point.dy < size.height)) continue;
        anchors.add((place: place, point: point));
      }

      const normalShifts = [0.0, -56.0, 56.0, -112.0, 112.0];
      const extraShifts = [
        ...normalShifts, -28.0, 28.0, -84.0, 84.0, -140.0, 140.0,
        -168.0, 168.0, -196.0, 196.0, -224.0, 224.0,
      ];
      List<_OverviewPlacement> choices(_OverviewAnchor anchor, List<double> shifts) {
        final result = <_OverviewPlacement>[];
        for (final shift in shifts) {
          final icon = Rect.fromCenter(
            center: anchor.point + Offset(0, shift), width: iconWidth, height: 48,
          );
          if (!viewport.contains(icon.topLeft) || !viewport.contains(icon.bottomRight)) continue;
          if (!prefs.homeLabels) {
            result.add((anchor: anchor, icon: icon, label: null, displacement: shift));
            continue;
          }
          for (final offset in [
            Offset(0, 24 + labelHeight / 2),
            Offset(0, -24 - labelHeight / 2),
            Offset(-iconWidth / 2 - 64, 0),
            Offset(iconWidth / 2 + 64, 0),
          ]) {
            final label = Rect.fromCenter(center: icon.center + offset,
              width: 120, height: labelHeight);
            if (viewport.contains(label.topLeft) && viewport.contains(label.bottomRight)) {
              result.add((anchor: anchor, icon: icon, label: label, displacement: shift));
            }
          }
        }
        return result;
      }
      bool fits(_OverviewPlacement placement, List<Rect> used) =>
          !used.any(placement.icon.overlaps) &&
          (placement.label == null || !used.any(placement.label!.overlaps));
      void reserve(_OverviewPlacement placement, List<Rect> used) {
        used.add(placement.icon);
        if (placement.label != null) used.add(placement.label!.inflate(3));
      }

      // Retain the old placement order on a normal screen. Only when the
      // measured status/control area leaves too little room for an overview,
      // try a bounded non-greedy arrangement of the same real five points.
      var placements = <_OverviewPlacement>[];
      final greedyUsed = [...occupied];
      for (final anchor in anchors) {
        for (final placement in choices(anchor, normalShifts)) {
          if (!fits(placement, greedyUsed)) continue;
          placements.add(placement);
          reserve(placement, greedyUsed);
          break;
        }
      }
      if (camera.zoom < 15 && placements.length < anchors.length) {
        final candidates = [
          for (final anchor in anchors) choices(anchor, extraShifts),
        ];
        final used = [...occupied], alternative = <_OverviewPlacement>[];
        var budget = 50000;
        bool placeNext(List<List<_OverviewPlacement>> remaining) {
          if (remaining.isEmpty) return true;
          // Forward-check every unplaced anchor; choose the one with the
          // fewest currently viable options, never search a known dead end.
          final viable = <List<_OverviewPlacement>>[];
          for (final options in remaining) {
            final next = <_OverviewPlacement>[];
            for (final placement in options) {
              if (--budget < 0) return false;
              if (fits(placement, used)) next.add(placement);
            }
            if (next.isEmpty) return false;
            viable.add(next);
          }
          viable.sort((a, b) => a.length.compareTo(b.length));
          final options = viable.removeAt(0);
          for (final placement in options) {
            final before = used.length;
            alternative.add(placement);
            reserve(placement, used);
            if (placeNext(viable)) return true;
            alternative.removeLast();
            used.removeRange(before, used.length);
          }
          return false;
        }
        if (placeNext(candidates)) {
          placements = [
            for (final anchor in anchors)
              alternative.firstWhere((placement) => placement.anchor == anchor),
          ];
        }
      }
      for (final placement in placements) {
        final place = placement.anchor.place, point = placement.anchor.point;
        final labelRect = placement.label, displacement = placement.displacement;
        reserve(placement, occupied);
        void select() => widget.onOverviewSelected!(place);
        final markerHeight = 48 + 2 * labelHeight + 2 * math.max(112.0, displacement.abs());
        final middle = markerHeight / 2;
        const markerWidth = 304.0;
        const middleX = markerWidth / 2;
        markers.add(
          Marker(
            key: ValueKey('map-overview-marker-${place.id}'),
            point: place.point,
            width: markerWidth,
            height: markerHeight,
            child: Semantics(
              label: '${place.title}, ${place.kind}, место на карте',
              button: true,
              onTap: select,
              child: ExcludeSemantics(
                child: Stack(
                  children: [
                    if (displacement != 0) ...[
                      Positioned(
                        left: middleX - .5,
                        top:
                            middle + (displacement < 0 ? displacement + 24 : 0),
                        child: IgnorePointer(
                          child: Container(
                            width: 1,
                            height: displacement.abs() - 24,
                            color: const Color(0xff526674),
                          ),
                        ),
                      ),
                      Positioned(
                        left: middleX - 2.5,
                        top: middle - 2.5,
                        child: IgnorePointer(
                          child: Container(
                            width: 5,
                            height: 5,
                            decoration: const BoxDecoration(
                              color: Color(0xff526674),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ),
                    ],
                    Positioned(
                      left: middleX - iconWidth / 2,
                      top: middle + displacement - 24,
                      child: SteriaPressable(
                        key: ValueKey('map-overview-icon-${place.id}'),
                        onTap: select,
                        child: SizedBox(
                          width: iconWidth,
                          height: 48,
                          child: Center(
                            child: SizedBox(
                              width: iconWidth,
                              height: 44,
                              child: FittedBox(
                                child: MapHomeDrawing(place.art),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (labelRect != null)
                      Positioned(
                        left: middleX + labelRect.left - point.dx,
                        top: middle + labelRect.top - point.dy,
                        child: GestureDetector(
                          onTap: select,
                          behavior: HitTestBehavior.opaque,
                          child: SizedBox(
                            width: 120,
                            height: labelHeight,
                            child: Text(
                              place.title,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: _markerTextStyle,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
    }
    for (final item in candidates) {
      final feature = item.feature;
      if (feature.id == widget.selectedId ||
          !widget.selection.includes(feature) ||
          identities.contains(feature.id))
        continue;
      final point = camera.latLngToScreenOffset(item.point);
      if (!viewport.contains(point)) continue;
      final rect = Rect.fromCenter(
        center: point + Offset(0, labelHeight / 2),
        width: width + 12,
        height: height + 14,
      );
      if (occupied.any(rect.overlaps)) continue;
      final photo = wantPhotos
          ? item.landmark?.photo ??
                widget.cache?.cachedPhoto(widget.cityId, feature.id) ??
                feedPhotos[feature.id]
          : null;
      final provider = _availablePhoto(photo);
      if (prefs.homePhotosOnly && provider == null) continue;
      final thumbnail = prefs.homeMarkers == MapHomeMarkers.photos
          ? provider
          : null;
      occupied.add(rect);
      identities.add(feature.id);
      final art = MapHomeDrawing(item.landmark?.art ?? MapHomeArt.house);
      final category = MapInfoCategory.fromFlag(feature.hasMeaningfulInfo);
      final semantic = [
        item.title,
        if (feature.address.isNotEmpty && feature.address != item.title)
          feature.address,
        category.label,
        if (thumbnail != null) photo!.credit,
      ].join(', ');
      markers.add(
        Marker(
          key: ValueKey('map-home-marker-${widget.cityId}-${feature.id}'),
          point: item.point,
          width: width,
          height: height,
          alignment: Alignment(0, labelHeight / height),
          // Keep the blank space beside short labels available for contour taps.
          child: Align(
            alignment: Alignment.topCenter,
            child: SteriaPressable(
              label: semantic,
              onTap: () => widget.onSelected(feature),
              child: ExcludeSemantics(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 44,
                      width: 54,
                      child: Center(
                        child: thumbnail == null
                            ? art
                            : Tooltip(
                                message: photo!.credit,
                                child: DecoratedBox(
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Color(0x42000000),
                                        blurRadius: 5,
                                        offset: Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: ClipOval(
                                      child: Image(
                                        image: thumbnail,
                                        width: 40,
                                        height: 40,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) => art,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ),
                    if (prefs.homeLabels)
                      Flexible(
                        child: Text(
                          item.title,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: _markerTextStyle,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      if (markers.length >= 48) break;
    }
    _lastLayout = key;
    return _layer = MarkerLayer(markers: markers, rotate: true);
  }
}

const _markerTextStyle = TextStyle(
  fontSize: 12,
  height: 1.2,
  fontWeight: FontWeight.w600,
  color: Color(0xff232d38),
  shadows: [
    Shadow(color: Colors.white, blurRadius: 3),
    Shadow(color: Colors.white, blurRadius: 2),
    Shadow(color: Colors.white, blurRadius: 1),
  ],
);
