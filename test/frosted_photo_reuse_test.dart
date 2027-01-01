import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/glass/frosted_photo.dart';

import 'launch.dart';

const _photo = AssetImage('lib/data/photos/saint_isaac.jpg');
const _other = AssetImage('lib/data/photos/singer_house.jpg');

Widget _pane({
  ImageProvider image = _photo,
  double width = 200,
  double height = 150,
  double tint = .25,
  AssetBundle? bundle,
  Key? key,
}) => BlocProvider(
  create: (_) => AppearanceCubit(),
  child: DefaultAssetBundle(
    bundle: bundle ?? rootBundle,
    child: Center(
      child: SizedBox(
        width: width,
        height: 40,
        child: FrostedPhoto(
          key: key,
          image: image,
          photoHeight: height,
          inset: 0,
          minTint: tint,
        ),
      ),
    ),
  ),
);

void main() {
  // Exercise the same cache on the software widget tester as on CanvasKit
  // and Impeller. The app keeps deferred snapshots local to their widget.
  setUp(() {
    final enabled = FrostedPhoto.reuseAssetBlurs;
    FrostedPhoto.reuseAssetBlurs = true;
    addTearDown(() => FrostedPhoto.reuseAssetBlurs = enabled);
  });

  testWidgets('Returning to Petersburg cards reuses their blurred photos', (
    tester,
  ) async {
    Future<({int initial, int down, int back})> scroll(bool reuse) async {
      FrostedPhoto.reuseAssetBlurs = reuse;
      SharedPreferences.setMockInitialValues({});
      final start = FrostedPhoto.renders;
      await http.runWithClient(
        () => launch(tester),
        () => MockClient((_) async => http.Response('{"providers":[]}', 200)),
      );
      final cards = find.byType(FrostedPhoto);
      final position = Scrollable.of(tester.element(cards.first)).position;
      final initial = FrostedPhoto.renders - start;
      Future<void> jump(int step) async {
        position.jumpTo(step * 300.0);
        await tester.pumpAndSettle();
      }

      // The first three animated cards stay mounted. Track a later one.
      await jump(1);
      final leaving = tester.element(cards.last);
      for (var step = 2; step <= 16; step++) {
        await jump(step);
      }
      expect(leaving.mounted, isFalse);
      final bottom = FrostedPhoto.renders;
      for (var step = 15; step >= 0; step--) {
        await jump(step);
      }
      expect(find.text('Исаакиевский собор'), findsOneWidget);
      final back = FrostedPhoto.renders - bottom;
      await tester.pumpWidget(const SizedBox.shrink());
      return (initial: initial, down: bottom - start - initial, back: back);
    }

    final before = await scroll(false);
    final after = await scroll(true);
    debugPrint('Petersburg frost renders: $before -> $after');
    expect(before.initial, greaterThan(0));
    expect(before.down, greaterThan(0));
    expect(before.back, greaterThan(0));
    expect(after, (initial: before.initial, down: before.down, back: 0));
  });

  testWidgets('Reuse requires the same asset, bundle, exact size and sigma', (
    tester,
  ) async {
    final bundle = PlatformAssetBundle();
    await precacheTestImage(_photo);
    await precacheTestImage(_other);
    await precacheTestImage(AssetImage(_photo.assetName, bundle: bundle));
    var renders = FrostedPhoto.renders;
    Future<void> show(Widget pane, {bool hit = false}) async {
      await tester.pumpWidget(pane);
      if (!hit) renders++;
      expect(FrostedPhoto.renders, renders);
    }

    await tester.pumpWidget(_pane(width: 0));
    expect(FrostedPhoto.renders, renders);
    await show(_pane());
    await show(_pane(key: UniqueKey()), hit: true);
    await show(_pane(image: _other));
    await show(_pane(bundle: bundle));
    await show(
      _pane(
        image: AssetImage(_photo.assetName, bundle: bundle),
        key: UniqueKey(),
      ),
    );
    await show(_pane(), hit: true);
    // These round up to the same raster dimensions but crop differently.
    await show(_pane(width: 199.5));
    await show(_pane(width: 199.5, height: 149.5));
    await show(_pane(tint: .8));
    await show(_pane(tint: .4), hit: true); // same effective tint as .25
    await show(_pane(width: 642, height: 320));
    await show(_pane(width: 642, height: 320, key: UniqueKey()));
  });

  testWidgets('owner-scope clear invalidates reusable blur while another pane is mounted',(tester)async{
    await precacheTestImage(_photo);
    final start=FrostedPhoto.renders;
    await tester.pumpWidget(_pane());
    await tester.pumpWidget(_pane(key:UniqueKey()));
    expect(FrostedPhoto.renders,start+1);
    FrostedPhoto.clearOwnerAssetBlurs();
    await tester.pumpWidget(_pane(key:UniqueKey()));
    expect(FrostedPhoto.renders,start+2);
  });

  testWidgets('A network frame never enters the cache, even during a swap', (
    tester,
  ) async {
    const network = NetworkImage('https://example.invalid/saint_isaac.jpg');
    final photoKey = await tester.runAsync(
      () => _photo.obtainKey(ImageConfiguration.empty),
    );
    // Seed both streams locally. No network or real account is involved.
    final frame = (await tester.runAsync(() => createTestImage()))!;
    final asset = (await tester.runAsync(() => createTestImage(width: 2)))!;
    imageCache.putIfAbsent(
      network,
      () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: frame))),
    );
    final pending = Completer<ImageInfo>();
    imageCache.evict(photoKey!);
    addTearDown(() {
      imageCache.evict(network);
      imageCache.evict(photoKey);
    });
    imageCache.putIfAbsent(
      photoKey,
      () => OneFrameImageStreamCompleter(pending.future),
    );
    await tester.pump();
    expect(imageCache.statusForKey(photoKey).pending, isTrue);
    final start = FrostedPhoto.renders;
    await tester.pumpWidget(_pane(image: network, key: UniqueKey()));
    await tester.pumpWidget(_pane(image: network));
    expect(FrostedPhoto.renders - start, 2);
    // The old frame is still visible with a new size while the asset loads.
    await tester.pumpWidget(_pane(width: 210));
    expect(FrostedPhoto.renders - start, 3);
    pending.complete(ImageInfo(image: asset));
    await tester.pumpAndSettle();
    expect(FrostedPhoto.renders - start, 4);
    await tester.pumpWidget(_pane(width: 210, key: UniqueKey()));
    expect(FrostedPhoto.renders - start, 4);
  });

  testWidgets('Failed loads show no blur and do not poison later requests', (
    tester,
  ) async {
    await precacheTestImage(_photo);
    final pending = Completer<ImageInfo>();
    const missing = NetworkImage('https://example.invalid/missing.jpg');
    imageCache.putIfAbsent(
      missing,
      () => OneFrameImageStreamCompleter(pending.future),
    );
    addTearDown(() => imageCache.evict(missing));
    final start = FrostedPhoto.renders;
    await tester.pumpWidget(_pane(image: missing));
    pending.completeError(StateError('unavailable'));
    await tester.pumpAndSettle();
    expect(FrostedPhoto.renders, start);
    await tester.pumpWidget(_pane());
    expect(FrostedPhoto.renders, start + 1);
  });

  testWidgets(
    'Eviction, memory pressure and teardown release only owned handles',
    (tester) async {
      await precacheTestImage(_photo);
      final images = <int, ui.Image>{};
      final previous = ui.Image.onCreate;
      ui.Image.onCreate = (image) {
        previous?.call(image);
        if (image.height == 75) images.putIfAbsent(image.width, () => image);
      };
      addTearDown(() => ui.Image.onCreate = previous);
      int handles(int width) =>
          images[width]!.debugGetOpenHandleStackTraces()!.length;

      for (var i = 0; i < 20; i++) {
        await tester.pumpWidget(_pane(width: 200 + i * 2.0));
      }
      final full = FrostedPhoto.renders;
      await tester.pumpWidget(_pane()); // touch the oldest
      expect(FrostedPhoto.renders, full);
      await tester.pumpWidget(_pane(width: 240));
      expect(handles(100), 1);
      expect(handles(101), 0, reason: 'least recently used blur evicted');
      expect(handles(120), 2, reason: 'one card and one cache handle');

      tester.binding.handleMemoryPressure();
      expect(handles(100), 0);
      expect(handles(120), 1);
      tester.renderObject(find.byType(FrostedPhoto)).markNeedsPaint();
      await tester.pump();
      expect(FrostedPhoto.renders, full + 1);
      await tester.pumpWidget(_pane(width: 242));
      expect(handles(120), 0);
      expect(handles(121), 2);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
      expect(handles(121), 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(_pane(width: 244));
      expect(handles(122), 2);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(handles(122), 0);
      tester.binding.handleMemoryPressure();
    },
  );
}
