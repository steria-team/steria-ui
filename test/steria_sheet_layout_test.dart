import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/ui/widgets/steria_sheet_layout.dart';

void main() {
  const layout = SteriaSheetLayout(available: 800, compactHeight: 80,
    mediumHeight: 480, compactBottom: 90);
  test('floating panels keep their gutters from medium through full', () {
    const floating = SteriaSheetLayout(available: 680, compactHeight: 100,
      mediumHeight: 320, compactBottom: 0, includeCompact: false,
      fullInset: mapSheetGutter, fullBottom: mapSheetGutter);
    for (final extent in [floating.fraction(SteriaSheetDetent.medium), .8, 1.0]) {
      expect(floating.horizontalInset(extent), 8);
      expect(floating.bottom(extent), 8);
      expect(floating.visibleHeight(extent), closeTo(extent * 680 - 8, .01));
    }
    const anchored = SteriaSheetLayout(available: 484, compactHeight: 100,
      mediumHeight: 320, compactBottom: 0, includeCompact: false,
      includeMedium: false, fullInset: 16);
    expect(anchored.horizontalInset(1), 16);
    expect(anchored.bottom(1), 0);
  });
  test('actual content, 56 percent cap and top-edge geometry', () {
    expect(layout.positions, SteriaSheetDetent.values);
    expect(layout.compactEdge, 170);
    expect(layout.mediumEdge, closeTo(456, .001));
    expect(layout.fraction(SteriaSheetDetent.closed), 0);
    expect(layout.fraction(SteriaSheetDetent.full), 1);
    final c = layout.fraction(SteriaSheetDetent.compact);
    final m = layout.fraction(SteriaSheetDetent.medium);
    expect(layout.visibleHeight(c), closeTo(80, .001));
    expect(layout.visibleHeight(m), closeTo(448, .001));
    expect(layout.visibleHeight(1), 800);
    expect(layout.visibleHeight(-1), 0);
    expect(layout.visibleHeight(2), 800);
    expect(layout.bottom(0), 90);
    expect(layout.bottom(m), closeTo(8, .001));
    expect(layout.bottom(1), 0);
    expect(layout.tabVisibility(c), 1);
    expect(layout.tabVisibility(m), 0);
    expect(layout.tabVisibility((c+m)/2), closeTo(.5, .001));
    expect(layout.horizontalInset(c), 20);
    expect(layout.horizontalInset(m), 8);
    expect(layout.horizontalInset(1), 0);
    expect(layout.fullProgress(m), 0);
    expect(layout.fullProgress(1), 1);
  });
  test('content can be short and compact grows for larger text', () {
    const short = SteriaSheetLayout(available: 900, compactHeight: 105,
      mediumHeight: 300, compactBottom: 94, partialBottom: 40);
    expect(short.visibleHeight(short.fraction(SteriaSheetDetent.compact)), closeTo(105, .001));
    expect(short.visibleHeight(short.fraction(SteriaSheetDetent.medium)), closeTo(300, .001));
    expect(short.bottom(short.fraction(SteriaSheetDetent.medium)), closeTo(40, .001));
  });
  test('handle cycles and strong down swipe from full cannot close', () {
    var current = SteriaSheetDetent.closed;
    for (final expected in [
      SteriaSheetDetent.compact, SteriaSheetDetent.medium, SteriaSheetDetent.full,
      SteriaSheetDetent.compact,
    ]) {
      current = layout.cycle(current);
      expect(current, expected);
    }
    expect(layout.destination(.01,-20,SteriaSheetDetent.full), SteriaSheetDetent.compact);
    expect(layout.destination(.01,-20,SteriaSheetDetent.medium), SteriaSheetDetent.closed);
    expect(layout.destination(.5,20,SteriaSheetDetent.medium), SteriaSheetDetent.full);
    expect(layout.destination(layout.fraction(SteriaSheetDetent.medium),0,SteriaSheetDetent.medium),
      SteriaSheetDetent.medium);
  });
  test('height below 480 skips medium and stays interruptible', () {
    const landscape = SteriaSheetLayout(available: 390, compactHeight: 80,
      mediumHeight: 320, compactBottom: 50);
    expect(landscape.positions, [SteriaSheetDetent.closed, SteriaSheetDetent.compact, SteriaSheetDetent.full]);
    expect(landscape.resolve(SteriaSheetDetent.medium), SteriaSheetDetent.full);
    expect(landscape.cycle(SteriaSheetDetent.compact), SteriaSheetDetent.full);
    expect(landscape.cycle(SteriaSheetDetent.full), SteriaSheetDetent.compact);
    expect(landscape.bottom(1), 0);
    expect(landscape.horizontalInset(1), 0);
    expect(landscape.fullProgress(1), 1);
    expect(landscape.destination(0,-8,SteriaSheetDetent.full), SteriaSheetDetent.compact);
  });
  test('overlap excludes full and filter can omit compact', () {
    const overlap = SteriaSheetLayout(available: 800, compactHeight: 80,
      mediumHeight: 310, compactBottom: 90, includeFull: false);
    expect(overlap.positions, [SteriaSheetDetent.closed,SteriaSheetDetent.compact,SteriaSheetDetent.medium]);
    expect(overlap.resolve(SteriaSheetDetent.full), SteriaSheetDetent.medium);
    expect(overlap.cycle(SteriaSheetDetent.medium), SteriaSheetDetent.compact);
    const filter = SteriaSheetLayout(available: 800, compactHeight: 80,
      mediumHeight: 310, compactBottom: 90, includeCompact: false);
    expect(filter.positions,[SteriaSheetDetent.closed,SteriaSheetDetent.medium,SteriaSheetDetent.full]);
    expect(filter.cycle(SteriaSheetDetent.closed),SteriaSheetDetent.medium);
    expect(filter.tabVisibility(0), 1);
  });
  test('landscape filter with one open detent can close from the grip and downward drag',(){
    const filter=SteriaSheetLayout(available:460,compactHeight:140,mediumHeight:340,
      compactBottom:100,includeCompact:false);
    expect(filter.positions,[SteriaSheetDetent.closed,SteriaSheetDetent.full]);
    expect(filter.resolve(SteriaSheetDetent.medium),SteriaSheetDetent.full);
    expect(filter.cycle(SteriaSheetDetent.closed),SteriaSheetDetent.full);
    expect(filter.cycle(SteriaSheetDetent.full),SteriaSheetDetent.closed);
    expect(filter.destination(.25,-3,SteriaSheetDetent.full),SteriaSheetDetent.closed);
    expect(filter.destination(.85,0,SteriaSheetDetent.full),SteriaSheetDetent.full);
  });
  test('degenerate constraints cannot create a forbidden position', () {
    const closed = SteriaSheetLayout(available: 0, compactHeight: 0,
      mediumHeight: 0, compactBottom: 0, includeMedium: false, includeFull: false);
    expect(closed.positions,[SteriaSheetDetent.closed]);
    expect(closed.cycle(SteriaSheetDetent.closed),SteriaSheetDetent.closed);
    expect(closed.destination(0,0,SteriaSheetDetent.full),SteriaSheetDetent.closed);
    expect(closed.resolve(SteriaSheetDetent.full),SteriaSheetDetent.closed);
    expect(closed.visibleHeight(0), 0);
    expect(closed.fullProgress(0), 0);
  });
}
