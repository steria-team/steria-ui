import 'dart:math' as math;

/// Smallest exposed map gutter around a floating sheet. Full-screen detail
/// pages use the default zero full inset to keep their edge-to-edge transition.
const mapSheetGutter = 8.0;

/// Position indexes describe the top edge's travel, not a fixed percentage
/// of the viewport. Compact/medium follow content and safe-area geometry.
enum SteriaSheetDetent {
  closed, compact, medium, full;
  // Compatibility while map card migration is a separate release.
  static const half = medium;
}

class SteriaSheetLayout {
  const SteriaSheetLayout({
    required this.available,
    required this.compactHeight,
    required this.mediumHeight,
    required this.compactBottom,
    this.partialBottom = 8,
    this.mediumInset = mapSheetGutter,
    this.fullInset = 0,
    this.fullBottom = 0,
    this.mediumLimit = .56,
    this.includeCompact = true,
    this.includeMedium = true,
    this.includeFull = true,
  });

  final double available, compactHeight, mediumHeight, compactBottom, partialBottom;
  /// Distance from the sides of the screen in the middle position.
  final double mediumInset;
  final double fullInset, fullBottom;
  final double mediumLimit;
  final bool includeCompact, includeMedium, includeFull;

  double get _extent => math.max(1.0, available);
  double get compactEdge => (compactHeight + compactBottom).clamp(0.0, _extent).toDouble();
  double get mediumEdge {
    // Compact occupies extra travel above the bottom tabs. A short city
    // catalogue must still have a distinct medium position, when space allows.
    final minEdge = includeCompact ? compactEdge + 24.0 : 0.0;
    final maximum = available * mediumLimit + partialBottom;
    return math.min(maximum, math.max(minEdge, mediumHeight + partialBottom))
        .clamp(0.0, _extent).toDouble();
  }

  List<SteriaSheetDetent> get positions => [
    SteriaSheetDetent.closed,
    if (includeCompact && compactEdge < _extent && compactEdge > 0) SteriaSheetDetent.compact,
    if (includeMedium && available >= 480 &&
        mediumEdge > (includeCompact ? compactEdge : 0) && mediumEdge < _extent)
      SteriaSheetDetent.medium,
    if (includeFull) SteriaSheetDetent.full,
  ];

  SteriaSheetDetent resolve(SteriaSheetDetent requested) {
    final allowed = positions;
    if (allowed.contains(requested)) return requested;
    // No medium in landscape: go to the next allowed position, never create
    // a forbidden full detent for a subset/overlap sheet.
    if (requested == SteriaSheetDetent.medium && allowed.contains(SteriaSheetDetent.full)) {
      return SteriaSheetDetent.full;
    }
    return allowed.last;
  }

  double fraction(SteriaSheetDetent requested) => switch (resolve(requested)) {
    SteriaSheetDetent.closed => 0,
    SteriaSheetDetent.compact => compactEdge / _extent,
    SteriaSheetDetent.medium => mediumEdge / _extent,
    SteriaSheetDetent.full => 1,
  };

  SteriaSheetDetent cycle(SteriaSheetDetent current) {
    final open = positions.skip(1).toList(growable: false);
    if (open.isEmpty || open.length==1 && current==open.single) return SteriaSheetDetent.closed;
    return open[(open.indexOf(resolve(current)) + 1) % open.length];
  }

  /// Same position-plus-velocity projection as the existing tab/sheet physics.
  /// One downward gesture from settled full can collapse, but never close.
  SteriaSheetDetent destination(
    double position, double velocity, SteriaSheetDetent startedAt,
  ) {
    final projected = position + velocity.clamp(-8.0, 8.0).toDouble() * .17;
    final all = positions;
    final allowed = startedAt == SteriaSheetDetent.full && all.length > 2
      ? all.skip(1) : all;
    return allowed.reduce((a,b) =>
        (fraction(a)-projected).abs() <= (fraction(b)-projected).abs() ? a : b);
  }

  double _progress(double extent, double a, double b) =>
      b <= a ? (extent >= b ? 1 : 0) : ((extent - a) / (b - a)).clamp(0.0, 1.0).toDouble();
  double _mix(double from, double to, double t) => from + (to-from)*t;
  double get _compact => positions.contains(SteriaSheetDetent.compact) ? fraction(SteriaSheetDetent.compact) : 0;
  double get _medium => positions.contains(SteriaSheetDetent.medium) ? fraction(SteriaSheetDetent.medium) : 1;

  double tabVisibility(double extent) => 1 - _progress(extent, _compact, _medium);

  double bottom(double extent) {
    if (extent <= _compact) return compactBottom;
    if (!positions.contains(SteriaSheetDetent.medium)) {
      return _mix(compactBottom, fullBottom, _progress(extent, _compact, 1));
    }
    if (extent <= _medium) return _mix(compactBottom, partialBottom, _progress(extent, _compact, _medium));
    return _mix(partialBottom, fullBottom, _progress(extent, _medium, 1));
  }

  double visibleHeight(double extent) =>
      math.max(0.0, extent.clamp(0.0,1.0).toDouble()*available-bottom(extent));

  double horizontalInset(double extent) {
    if (!positions.contains(SteriaSheetDetent.medium)) return _mix(20, fullInset, _progress(extent, _compact, 1));
    return extent <= _medium
        ? _mix(20, mediumInset, _progress(extent, _compact, _medium))
        : _mix(mediumInset, fullInset, _progress(extent, _medium, 1));
  }
  double fullProgress(double extent) => _progress(extent,
    positions.contains(SteriaSheetDetent.medium) ? _medium : _compact, 1);
}
