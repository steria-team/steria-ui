import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/ui/glass/frosted_photo.dart';
import 'package:steriaf/ui/glass/glass_shadow.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_tab_bar.dart';
import 'package:steriaf/ui/widgets/house_image.dart';

import 'fake_photos.dart';
import 'launch.dart';

// These tests count work instead of timing it, so they give the same answer on
// every machine. For real timings see tool/perf/bench.js.

/// Launches with the photos on the screen: tests decode images only on request.
Future<void> launchWithPhotos(WidgetTester tester) async {
  useFakePhotos();
  await launch(tester);
  await tester.runAsync(() async {
    for (final photo in find.byType(Image).evaluate()) {
      await precacheImage((photo.widget as Image).image, photo);
    }
  });
  await tester.pumpAndSettle();
}

/// How many panes the GPU has to blur in the current frame.
int blurs(WidgetTester tester) =>
    tester.layers.whereType<BackdropFilterLayer>().length;

Future<void> openTab(WidgetTester tester, String name) async {
  await tester.tap(find.descendant(
      of: find.byType(GlassTabBar), matching: find.text(name)));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('No frames are drawn while nothing happens', (tester) async {
    await launchWithPhotos(tester);
    for (final tab in ['Поиск', 'Избранное', 'Настройки']) {
      await openTab(tester, tab);
      expect(tester.binding.hasScheduledFrame, isFalse, reason: tab);
    }
  });

  testWidgets('A focused search field does not animate all the time',
      (tester) async {
    await launchWithPhotos(tester);
    await tester.showKeyboard(find.byType(CupertinoTextField));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    var frames = 0;
    for (var ms = 0; ms < 2000; ms += 20) {
      await tester.pump(const Duration(milliseconds: 20));
      if (tester.hasRunningAnimations) frames++;
    }
    expect(frames, 0);
  });

  testWidgets('Only the floating bars blur what is behind them',
      (tester) async {
    await launchWithPhotos(tester);
    expect(blurs(tester), 1, reason: 'the tab bar');

    final gesture = await tester.startGesture(const Offset(195, 500));
    await gesture.moveBy(const Offset(0, -30));
    await gesture.moveBy(const Offset(0, -80));
    await tester.pump();
    expect(blurs(tester), 2, reason: 'the tab bar and the top bar');
    await gesture.up();
    await tester.pumpAndSettle();

    await openTab(tester, 'Настройки');
    expect(blurs(tester), lessThanOrEqualTo(2));
  });

  testWidgets('Scrolling neither rebuilds nor redraws the panes',
      (tester) async {
    await launchWithPhotos(tester);
    final shadows = GlassShadowPainter.renders;
    final photos = FrostedPhoto.renders;
    expect(shadows, greaterThan(0));
    expect(photos, greaterThan(0));

    // Cards that scroll into sight are built then; the others must rest.
    final panes = find.byWidgetPredicate(
        (widget) => widget is GlassSurface || widget is FrostedPhoto,
        skipOffstage: false);
    final known = panes.evaluate().toSet();
    var rebuilt = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (known.contains(element)) rebuilt++;
    };
    try {
      await tester.timedDrag(find.text('Дом Зингера'), const Offset(0, -200),
          const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    expect(rebuilt, 0);
    expect(GlassShadowPainter.renders, shadows);
    final added = panes
        .evaluate()
        .where((pane) => pane.widget is FrostedPhoto && !known.contains(pane))
        .length;
    expect(FrostedPhoto.renders, lessThanOrEqualTo(photos + added));
  });

  testWidgets('Pressing a card and opening it reuse the ready pictures',
      (tester) async {
    await launchWithPhotos(tester);
    final photos = FrostedPhoto.renders;
    await tester.tap(find.text('Дом Зингера'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.chevron_back));
    await tester.pumpAndSettle();
    expect(FrostedPhoto.renders, photos);
  });

  testWidgets('A change of theme does not render the shadows again',
      (tester) async {
    await launchWithPhotos(tester);
    await openTab(tester, 'Настройки');
    final shadows = GlassShadowPainter.renders;
    await tester.tap(find.text('Тёмная'));
    await tester.pumpAndSettle();
    expect(GlassShadowPainter.renders, shadows);
  });

  testWidgets('Photos below the screen are not loaded', (tester) async {
    await launchWithPhotos(tester);
    expect(find.byType(HouseImage, skipOffstage: false).evaluate().length,
        lessThan(5));
  });
}
