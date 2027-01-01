import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/api/owner_http.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/data/featured_houses.dart';
import 'package:steriaf/ui/glass/glass_home_page.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/pages/home_page.dart';
import 'package:steriaf/ui/widgets/featured_houses_sliver.dart';
import 'package:steriaf/ui/widgets/house_image.dart';

// Let only images requested by the UI decode. launch() normally precaches the
// whole collection, which would hide both a cold miss and excessive preloading.
Future<void> _finishDecodes(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 100 && imageCache.pendingImageCount > 0; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
  expect(imageCache.pendingImageCount, 0);
  await tester.pumpAndSettle();
}

Future<List<Object>> _home(WidgetTester tester, bool glass) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => CityCubit()),
        BlocProvider(create: (_) => HouseBloc()),
        BlocProvider(create: (_) => NavigatorBloc()),
        BlocProvider(create: (_) => AppearanceCubit()),
      ],
      child: MaterialApp(
        theme: glass ? glassThemeData(Brightness.light) : null,
        home: glass ? const Scaffold(body: GlassHomePage()) : HomePage(showBottomBar: false),
      ),
    ),
  );
  await _finishDecodes(tester);
  final config = createLocalImageConfiguration(tester.element(find.byType(HouseImage).first));
  return [for (final h in featuredHouses) await houseImage(h.photo!).obtainKey(config)];
}

List<int> _mounted(WidgetTester tester) => [
  for (final image in tester.widgetList<HouseImage>(find.byType(HouseImage, skipOffstage: false)))
    featuredHouses.indexWhere((h) => h.photo == image.photo),
]..sort();

void main() {
  setUp(() {
    imageCache
      ..clear()
      ..clearLiveImages();
  });

  for (final glass in [true, false]) {
    final design = glass ? 'glass' : 'classic';
    final view = find.byType(CustomScrollView);
    testWidgets('$design: exactly one photo ready beyond the lazy cards', (tester) async {
      final keys = await _home(tester, glass);
      List<int> tracked() => [
        for (var i = 0; i < keys.length; i++)
          if (imageCache.statusForKey(keys[i]).tracked) i,
      ];
      final initial = _mounted(tester);
      final initialBytes = imageCache.currentSizeBytes;
      expect(initial, hasLength(glass ? 4 : 3));
      expect(tracked(), initial);

      await tester.drag(view, const Offset(0, -390));
      await _finishDecodes(tester);
      final mounted = _mounted(tester);
      final next = mounted.last + 1;
      final target = find.byWidgetPredicate(
        (w) => w is HouseImage && w.photo == featuredHouses[next].photo,
        skipOffstage: false,
      );
      expect(target, findsNothing);
      final status = imageCache.statusForKey(keys[next]);
      final cached = tracked();
      final stoppedBytes = imageCache.currentSizeBytes;

      // Cross the remaining cache extent in a single frame. No pump or
      // precache between entering the viewport and reading the actual image.
      await tester.drag(view, const Offset(0, -690));
      await tester.pump();
      expect(tester.getRect(view).overlaps(tester.getRect(target)), isTrue);
      final raw = find.descendant(of: target, matching: find.byType(RawImage));
      final rendered = raw.evaluate().isNotEmpty && tester.widget<RawImage>(raw).image != null;
      debugPrint(
        'FEATURED $design initial=$initial mounted=$mounted tracked=$cached '
        'next=$next keepAlive=${status.keepAlive} firstFrame=$rendered '
        'initialBytes=$initialBytes stoppedBytes=$stoppedBytes',
      );
      await _finishDecodes(tester);
      expect(status.keepAlive, isTrue);
      expect(status.live, isFalse);
      expect(cached, [...mounted, next]);
      expect(rendered, isTrue);
    });

    testWidgets('$design: no speculative images during a fling', (tester) async {
      final keys = await _home(tester, glass);
      final position = Scrollable.of(tester.element(find.byType(HouseImage).first)).position;
      await tester.fling(view, const Offset(0, -300), 4500);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        expect(position.isScrollingNotifier.value, isTrue);
        final next = _mounted(tester).last + 1;
        expect(keys.skip(next).any((k) => imageCache.statusForKey(k).tracked), isFalse);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await _finishDecodes(tester);
    });
  }

  testWidgets('changing physics drops stale work, reverse scroll does not warm photos', (
    tester,
  ) async {
    final assets = _Assets();
    final old = await _list(tester, assets);
    final state = tester.state(find.byType(FeaturedHousesSliver));
    old.pointerScroll(40);
    final current = await _list(tester, assets, physics: const BouncingScrollPhysics());
    expect(tester.state(find.byType(FeaturedHousesSliver)), same(state));
    expect(current, isNot(same(old)));
    expect(assets.photos, isEmpty);
    current.pointerScroll(-20);
    await _finishDecodes(tester);
    expect(assets.photos, isEmpty);
    current.pointerScroll(20);
    await _finishDecodes(tester);
    expect(assets.photos, [featuredHouses[4].photo!.asset]);
    current.pointerScroll(10);
    await _finishDecodes(tester);
    expect(assets.photos, hasLength(1));

    final replacement = _Assets();
    final samePosition = await _list(tester, replacement, physics: const BouncingScrollPhysics());
    expect(samePosition, same(current));
    samePosition.pointerScroll(10);
    await _finishDecodes(tester);
    expect(replacement.photos, assets.photos);
  });

  testWidgets('failed asset loads retry only on a later forward scroll', (tester) async {
    final assets = _Assets()..failManifest = true;
    final position = await _list(tester, assets);
    position.pointerScroll(20);
    await _finishDecodes(tester);
    expect(assets.photos, isEmpty);
    assets.failManifest = false;
    assets.failPhoto = true;
    position.pointerScroll(20);
    await _finishDecodes(tester);
    final expected = featuredHouses[4].photo!.asset!;
    expect(assets.photos, [expected]);
    expect(imageCache.currentSize, 0);
    assets.failPhoto = false;
    position.pointerScroll(20);
    await _finishDecodes(tester);
    expect(assets.photos, [expected, expected]);
    expect(imageCache.currentSize, 1);
  });

  testWidgets('one pending photo at a time, no queued work on disposal', (tester) async {
    final blocked = Completer<void>();
    final assets = _Assets()..hold = blocked.future;
    final position = await _list(tester, assets);
    position.pointerScroll(40);
    position.pointerScroll(-40);
    await tester.pump();
    expect(assets.photos, isEmpty);
    position.pointerScroll(40);
    await tester.pump();
    expect(assets.photos, hasLength(1));
    position.pointerScroll(250);
    await tester.pump();
    expect(assets.photos, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    blocked.complete();
    await _finishDecodes(tester);
    expect(assets.photos, hasLength(1));
  });

  testWidgets('revoking owner during held warm discards late asset and queued stops',(tester)async{
    final blocked=Completer<void>();
    String? session='owner';
    final policy=OwnerAccessTransport(origin:Uri.parse('https://example.org'),currentSession:()=>session,onDenied:(){});
    OwnerAccessTransport.active=policy;
    addTearDown(()=>OwnerAccessTransport.active=null);
    expect(policy.confirmVerifiedOwner(session!),isTrue);
    final assets=_Assets()..hold=blocked.future;
    final position=await _list(tester,assets);
    position.pointerScroll(40);await tester.pump();
    expect(assets.photos,hasLength(1));
    position.pointerScroll(200);await tester.pump();
    session='guest';policy.revoke();expect(policy.confirmGuest('guest'),isTrue);
    blocked.complete();await _finishDecodes(tester);
    position.pointerScroll(200);await _finishDecodes(tester);
    expect(assets.photos,hasLength(1));
    expect(imageCache.currentSize,0);
  });

  testWidgets('wheel updates in one frame warm only the final target', (tester) async {
    final assets = _Assets();
    final position = await _list(tester, assets);
    position.pointerScroll(40);
    position.pointerScroll(200);
    await _finishDecodes(tester);
    expect(assets.photos, [featuredHouses[5].photo!.asset]);
  });

  testWidgets('a pending decode keeps just the latest stop', (tester) async {
    final blocked = Completer<void>();
    final assets = _Assets()..hold = blocked.future;
    final position = await _list(tester, assets);
    position.pointerScroll(40);
    await tester.pump();
    for (var i = 0; i < 2; i++) {
      position.pointerScroll(200);
      await tester.pump();
      expect(assets.photos, [featuredHouses[4].photo!.asset]);
      expect(imageCache.pendingImageCount, 1);
    }
    blocked.complete();
    await _finishDecodes(tester);
    expect(assets.photos, [featuredHouses[4].photo!.asset, featuredHouses[6].photo!.asset]);
    expect(imageCache.currentSize, 2);
  });

  testWidgets('switching to the map during a fling leaves the mounted feed cold', (tester) async {
    final assets = _Assets();
    final position = await _list(tester, assets);
    final context = tester.element(find.byType(FeaturedHousesSliver));
    final nav = context.read<NavigatorBloc>();
    await tester.fling(find.byType(CustomScrollView), const Offset(0, -140), 2000);
    await tester.pump(const Duration(milliseconds: 40));
    expect(position.isScrollingNotifier.value, isTrue);
    nav.add(const NavigatorChangePageByIndex(SteriaDestination.map));
    await tester.pumpAndSettle();
    expect(context.mounted, isTrue);
    expect(position.isScrollingNotifier.value, isFalse);
    expect(assets.photos, isEmpty);
    nav.add(const NavigatorChangePageByIndex(SteriaDestination.search));
    await tester.pump();
    position.pointerScroll(40);
    await _finishDecodes(tester);
    expect(assets.photos, hasLength(1));
  });

  testWidgets('switching tabs during a decode discards the queued stop', (tester) async {
    final blocked = Completer<void>();
    final assets = _Assets()..hold = blocked.future;
    final position = await _list(tester, assets);
    final context = tester.element(find.byType(FeaturedHousesSliver));
    position.pointerScroll(40);
    await tester.pump();
    position.pointerScroll(200);
    await tester.pump();
    expect(assets.photos, hasLength(1));
    context.read<NavigatorBloc>().add(const NavigatorChangePageByIndex(SteriaDestination.map));
    await tester.pump();
    blocked.complete();
    await _finishDecodes(tester);
    expect(assets.photos, [featuredHouses[4].photo!.asset]);
    expect(imageCache.currentSize, 1);
  });

  testWidgets('no work behind a non-opaque route or with muted tickers', (tester) async {
    final assets = _Assets();
    final position = await _list(tester, assets);
    final context = tester.element(find.byType(FeaturedHousesSliver));
    final navigator = Navigator.of(context);
    navigator.push(
      PageRouteBuilder<void>(opaque: false, pageBuilder: (_, _, _) => const SizedBox.shrink()),
    );
    await tester.pumpAndSettle();
    expect(TickerMode.valuesOf(context).enabled, isTrue);
    position.pointerScroll(40);
    await _finishDecodes(tester);
    expect(assets.photos, isEmpty);
    navigator.pop();
    await tester.pumpAndSettle();
    final muted = await _list(tester, assets, ticking: false);
    muted.pointerScroll(40);
    await _finishDecodes(tester);
    expect(assets.photos, isEmpty);
  });

  testWidgets('no preload for an empty list, last row, missing or private photo', (tester) async {
    final assets = _Assets();
    final remote = HousePhoto.fromJson({
      'url': '/v1/photo/private',
      'page': '',
      'license': '',
      'author': '',
    });
    const other = HousePhoto(asset: 'other/private.jpg', file: '', author: '', license: '');
    var networkAttempts = 0;
    debugNetworkImageHttpClientProvider = () {
      networkAttempts++;
      throw StateError('A remote photo must not resolve');
    };
    try {
      for (final houses in [
        <HouseData>[],
        featuredHouses.take(4).toList(),
        for (final photo in [null, remote, other])
          [
            ...featuredHouses.take(4),
            HouseData(name: '', address: '', photo: photo),
            featuredHouses.last,
          ],
      ]) {
        final position = await _list(tester, assets, houses: houses);
        position.pointerScroll(20);
        await _finishDecodes(tester);
        expect(assets.photos, isEmpty);
        expect(imageCache.currentSize, 0);
      }
    } finally {
      debugNetworkImageHttpClientProvider = null;
    }
    expect(networkAttempts, 0);
  });
}

// Fixed-height placeholders isolate speculative reads from normal card loads.
// 400px viewport plus Flutter's 250px cache extent lays out four rows.
Future<ScrollPosition> _list(
  WidgetTester tester,
  _Assets assets, {
  ScrollPhysics physics = const ClampingScrollPhysics(),
  List<HouseData> houses = featuredHouses,
  bool ticking = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 400);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    BlocProvider(
      create: (_) => NavigatorBloc(),
      child: MaterialApp(
        home: TickerMode(
          enabled: ticking,
          child: DefaultAssetBundle(
            bundle: assets,
            child: CustomScrollView(
              physics: physics,
              slivers: [
                FeaturedHousesSliver(houses: houses, card: (_, _) => const SizedBox(height: 200)),
                const SliverToBoxAdapter(child: SizedBox(height: 800)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  return Scrollable.of(tester.element(find.byType(FeaturedHousesSliver, skipOffstage: false)))
      .position;
}

class _Assets extends CachingAssetBundle {
  final photos = <String>[];
  bool failManifest = false;
  bool failPhoto = false;
  Future<void>? hold;

  @override
  Future<ByteData> load(String key) async {
    if (key.endsWith('.jpg')) {
      photos.add(key);
      await hold;
      if (failPhoto) throw StateError('Local file unavailable');
    } else if (failManifest && key == 'AssetManifest.bin') {
      throw FlutterError('Local manifest unavailable');
    }
    return rootBundle.load(key);
  }
}
