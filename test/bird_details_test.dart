import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/birds/birds.dart';
import 'package:steriaf/ui/widgets/bird_details.dart';
import 'package:steriaf/ui/widgets/bird_panels.dart';
import 'package:steriaf/ui/widgets/bird_player.dart';
import 'package:steriaf/ui/widgets/bird_settings.dart';
import 'package:steriaf/ui/widgets/building_sheet_controls.dart';
import 'package:steriaf/ui/widgets/map_building_preview.dart';
import 'package:steriaf/ui/widgets/map_building_sheet.dart';
import 'package:steriaf/ui/widgets/steria_sheet.dart';

const king = BirdSpecies(
  code: 'comkin1',
  name: 'Обыкновенный зимородок',
  scientific: 'Alcedo atthis',
  family: 'Зимородковые',
);
const egret = BirdSpecies(
  code: 'litegr',
  name: 'Малая белая цапля',
  scientific: 'Egretta garzetta',
);
const lake = BirdPlace(
  id: 'L1',
  name: 'Озеро Чавенг',
  lat: 9.54,
  lng: 100.05,
  speciesCount: 86,
);
const park = BirdPlace(id: 'L2', name: 'Парк', lat: 9.6, lng: 100.08);
const clip = BirdMedia(
  url: 'https://example.org/a',
  author: 'Автор',
  source: 'xeno-canto',
  license: 'CC BY',
  sourceUrl: 'https://example.org/src',
  licenseUrl: 'https://example.org/license',
  type: 'flight call',
  duration: 77,
);

class _Api extends BirdApi {
  int calls = 0;
  bool fail = false, enabled = true;
  final days = <int>[];
  Completer<BirdData>? pending;
  @override
  Future<BirdData> detail(String code, String region) async {
    calls++;
    if (fail) throw StateError('offline');
    if (pending case final c?) return c.future;
    return BirdData(
      species: [code == king.code ? king : egret],
      hotspots: [park, lake],
      stale: true,
      updatedAt: birdToday,
    );
  }

  @override
  Future<BirdData> place(String id) async {
    if (fail) throw StateError('offline');
    return BirdData(
      hotspots: [lake],
      species: [king, egret],
      stale: true,
      updatedAt: birdToday.subtract(const Duration(days: 40)),
    );
  }

  @override
  Future<BirdSettings> settings() async =>
      BirdSettings(available: true, enabled: enabled);
  @override
  Future<BirdSettings> setEnabled(bool v) async {
    if (fail) throw StateError('offline');
    enabled = v;
    return settings();
  }

  @override
  Future<List<Map<String, dynamic>>> stats(int n) async {
    days.add(n);
    if (fail) throw StateError('offline');
    return n == 7
        ? []
        : [
            {
              'source': 'ebird',
              'requests': 2,
              'avg_ms': 30,
              'hits': 3,
              'errors': 1,
            },
          ];
  }
}

Finder key(String id) => find.byKey(ValueKey(id));
Future<void> mount(
  WidgetTester t,
  _Api api, {
  Size size = const Size(384, 788),
  double scale = 1,
  DateTime Function() now = DateTime.now,
  bool reduced = false,
  BirdSpecies? bird = king,
  VoidCallback? close,
  ValueChanged<BirdPlace>? choose,
  ValueChanged<BirdSpecies>? select,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    BlocProvider(
      create: (_) => AppearanceCubit(),
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            disableAnimations: reduced,
            textScaler: TextScaler.linear(scale),
            padding: const EdgeInsets.only(top: 48, bottom: 19),
          ),
          child: Scaffold(
            body: Stack(
              children: [
                BirdDetails(
                  api: api,
                  now: now,
                  region: 'TH-84',
                  origin: const LatLng(9.545, 100.055),
                  species: bird,
                  place: bird == null ? lake : null,
                  onClose: close ?? () {},
                  onPlace: choose ?? (_) {},
                  onSpecies: select ?? (_) {},
                  onHeight: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

SteriaSheetController controller(WidgetTester t) =>
    t.widget<SteriaSheetHost>(key('bird-detail')).controller;

class _Launcher extends UrlLauncherPlatform {
  final calls = <String>[];
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    calls.add(url);
    return false;
  }
}

void main() {
  testWidgets(
    'narrow enlarged map credits display both full sources and targets',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 844),
              textScaler: TextScaler.linear(1.7),
            ),
            child: const Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 240,
                  child: BirdMapCredits(city: 'samui', vector: false),
                ),
              ),
            ),
          ),
        ),
      );
      final osm = key('map-credits'), ebird = key('bird-ebird-credit');
      expect(t.getSize(osm).height, greaterThanOrEqualTo(44));
      expect(t.getSize(ebird).height, greaterThanOrEqualTo(44));
      expect(t.getRect(osm).bottom, lessThan(t.getRect(ebird).top));
      for (final text in ['© OpenStreetMap', 'Данные: eBird.org']) {
        final paragraph = find.text(text, findRichText: true);
        expect(paragraph, findsOneWidget);
        expect(
          t.renderObject<RenderParagraph>(paragraph).didExceedMaxLines,
          isFalse,
        );
      }
      expect(t.takeException(), isNull);
    },
  );

  late _Launcher launcher;
  setUp(() {
    final previous = UrlLauncherPlatform.instance;
    launcher = _Launcher();
    UrlLauncherPlatform.instance = launcher;
    addTearDown(() => UrlLauncherPlatform.instance = previous);
  });
  testWidgets(
    'PWA resumes without duplicate requests and keeps the full card offline',
    (t) async {
      var now = DateTime.utc(2027, 1, 1);
      final api = _Api();
      await mount(t, api, now: () => now);
      final sheet = controller(t);
      sheet.showFull();
      await t.pumpAndSettle();
      Future<void> background(Duration gap) async {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        now = now.add(gap);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
      }

      await background(const Duration(minutes: 29));
      expect(api.calls, 1);
      api.fail = true;
      await background(const Duration(days: 2));
      expect(api.calls, 2);
      expect(sheet.detent, SteriaSheetDetent.full);
      expect(find.text(king.name), findsOneWidget);
      expect(find.text('Зимородковые'), findsOneWidget);
      api.fail = false;
      await t.tap(find.text('Не удалось обновить. Повторить'));
      await t.pumpAndSettle();
      expect(api.calls, 3);
      expect(find.text('Не удалось обновить. Повторить'), findsNothing);
      sheet.showCompact();
      await t.pumpAndSettle();
      await background(const Duration(days: 1));
      expect(api.calls, 3);
      sheet.showMedium();
      await t.pumpAndSettle();
      expect(api.calls, 4);
      final read = api.pending = Completer<BirdData>();
      await background(const Duration(hours: 1));
      await background(const Duration(seconds: 5));
      expect(api.calls, 5);
      api.pending = Completer<BirdData>()
        ..complete(const BirdData(species: [king]));
      await background(const Duration(days: 2));
      expect(api.calls, 6);
      read.complete(const BirdData(species: [egret], stale: true));
      await t.pumpAndSettle();
      expect(find.textContaining('Сохранённые данные'), findsNothing);
      expect(sheet.detent, SteriaSheetDetent.medium);
    },
  );

  testWidgets(
    'tap/swipe through credited photos and retain the correct author on collapse',
    (t) async {
      final api = _Api();
      final bird = BirdSpecies(
        code: 'example',
        name: 'Kingfisher',
        nameSource: 'en',
        scientific: 'Alcedo atthis',
        lastSeen: birdToday.subtract(const Duration(days: 1)),
        photos: const [
          BirdMedia(
            url: 'https://example.org/1.jpg',
            author: 'Автор 1',
            source: 'iNaturalist',
            license: 'CC BY',
            licenseUrl: 'https://creativecommons.org/licenses/by/4.0/',
            sourceUrl: 'https://example.org/src',
          ),
          BirdMedia(
            url: 'https://example.org/2.jpg',
            author: 'Автор 2',
            source: 'iNaturalist',
            license: 'CC BY',
            licenseUrl: 'https://creativecommons.org/licenses/by/4.0/',
            sourceUrl: 'https://example.org/src',
          ),
        ],
        recordings: const [clip],
      );
      api.pending = Completer<BirdData>()..complete(BirdData(species: [bird]));
      await mount(t, api, bird: bird);
      expect(find.text('Автор 1'), findsOneWidget);
      expect(find.text('Нет русского названия'), findsOneWidget);
      expect(find.textContaining('Вчера'), findsOneWidget);
      expect(key('bird-voice'), findsOneWidget);
      await t.tap(key('bird-cover'));
      await t.pumpAndSettle();
      expect(find.text('Фото 1 из 2'), findsOneWidget);
      await t.drag(find.byType(PageView), const Offset(-320, 0));
      await t.pumpAndSettle();
      expect(find.text('Фото 2 из 2'), findsOneWidget);
      expect(find.text('Позыв в полёте'), findsOneWidget);
      await t.tap(key('building-sheet-back'));
      await t.pumpAndSettle();
      expect(find.text('Автор 2'), findsOneWidget);
      expect(find.text('Автор 1'), findsNothing);
      await t.tap(find.text('Автор 2'));
      await t.pumpAndSettle();
      expect(launcher.calls.single, 'https://example.org/src');
      await mount(t, api, bird: bird, size: const Size(320, 640), scale: 1.5);
      expect(find.text('Автор 2'), findsOneWidget);
      expect(t.widget<BirdCredit>(find.byType(BirdCredit)).overlay, isFalse);
    },
  );

  testWidgets(
    'observation page is scoped to the selected species, hotspot and credits',
    (t) async {
      final api = _Api()
        ..pending = (Completer<BirdData>()
          ..complete(
            const BirdData(
              species: [king],
              hotspots: [lake],
              observations: [
                BirdObservation(code: 'comkin1', lat: 9.55, lng: 100.04),
                BirdObservation(code: 'comkin1', lat: 9.51, lng: 100.10),
              ],
            ),
          ));
      BirdPlace? chosen;
      await mount(t, api, choose: (v) => chosen = v);
      await t.tap(key('bird-cover'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Наблюдения на карте'));
      await t.pumpAndSettle();
      final mapAction = find.text('Наблюдения на карте');
      final line = key('bird-observations-divider');
      expect(t.widget<Divider>(line).thickness, .5);
      expect(t.getBottomLeft(line).dy, lessThan(t.getTopLeft(mapAction).dy));
      expect(find.byIcon(Icons.location_on_outlined), findsOneWidget);
      expect(
        t.widget<Text>(mapAction).style!.color,
        birdLinkColor(t.element(mapAction)),
      );
      await t.tap(mapAction);
      await t.pumpAndSettle();
      expect(find.byType(EBirdCredit), findsOneWidget);
      await t.tap(find.text(lake.name));
      await t.pumpAndSettle();
      expect(chosen, lake);
      await t.ensureVisible(find.text('Источники и лицензии'));
      await t.pumpAndSettle();
      await t.tap(find.text('Источники и лицензии'));
      await t.pumpAndSettle();
      expect(find.byType(BirdSourcesPage), findsOneWidget);
      await t.tap(find.text('iNaturalist'));
      await t.pumpAndSettle();
      expect(launcher.calls.single, 'https://www.inaturalist.org/pages/terms');
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(key('building-share'));
      await t.pumpAndSettle();
      expect(controller(t).detent, SteriaSheetDetent.full);
    },
  );
  testWidgets('place recovers from unavailable data and links to sources', (
    t,
  ) async {
    final api = _Api()..fail = true;
    await mount(t, api, bird: null);
    final handle = key('steria-sheet-grip-visual');
    final decoration = t.widget<Container>(handle).decoration! as BoxDecoration;
    expect(
      decoration.color,
      Theme.of(t.element(handle)).colorScheme.onSurfaceVariant
          .withValues(alpha: .55),
    );
    expect(decoration.boxShadow, isNull);
    api.fail = false;
    await t.tap(find.text('Нет данных. Повторить'));
    await t.pumpAndSettle();
    expect(find.textContaining('Обновлено'), findsOneWidget);
    expect(find.textContaining('Обновлено Не видели'), findsNothing);
    await t.tap(find.text('Маршрут'));
    await t.pumpAndSettle();
    await t.tap(find.text('Поделиться'));
    await t.pumpAndSettle();
    controller(t).showFull();
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Источники и лицензии'));
    await t.pumpAndSettle();
    await t.tap(find.text('Источники и лицензии'));
    await t.pumpAndSettle();
    expect(find.byType(BirdSourcesPage), findsOneWidget);
  });
  testWidgets('only secure links without credentials are opened', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: EBirdCredit())));
    final c = t.element(find.byType(EBirdCredit));
    final creditText = t.widget<Text>(
      find.descendant(
        of: find.byType(EBirdCreditText),
        matching: find.byType(Text),
      ),
    );
    final caption = creditText.textSpan! as TextSpan;
    expect(caption.toPlainText(), 'Данные: eBird.org');
    expect(creditText.style!.color, Theme.of(c).colorScheme.onSurfaceVariant);
    expect(caption.children!.single.style!.color, birdLinkColor(c));
    expect(
      t.getSize(find.byType(EBirdCredit)).height,
      greaterThanOrEqualTo(44),
    );
    for (final bad in [
      'http://test.example',
      'https://user@host/',
      'https:///empty',
      'no-scheme',
    ]) {
      await openBirdLink(c, bad);
    }
    await t.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    await t.tap(find.byType(EBirdCredit));
    await t.pumpAndSettle();
    expect(launcher.calls, ['https://ebird.org/']);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  for (final (size, scale, reduced) in [
    (const Size(384, 788), 1.0, false),
    (const Size(320, 640), 1.5, true),
    (const Size(430, 932), 1.0, false),
  ]) {
    testWidgets(
      'map card shares building frame, transitions and controls at $size / $scale',
      (t) async {
        final api = _Api();
        var dismissed = 0;
        BirdPlace? picked;
        await mount(
          t,
          api,
          size: size,
          scale: scale,
          reduced: reduced,
          close: () => dismissed++,
          choose: (p) => picked = p,
        );
        expect(find.byType(MapCardTransition), findsOneWidget);
        expect(find.byType(MapCardFrame), findsOneWidget);
        expect(find.byType(BuildingSheetControls), findsOneWidget);
        expect(key('bird-voice'), findsNothing);
        expect(key('map-building-close'), findsOneWidget);
        expect(find.textContaining('Сохранённые данные'), findsOneWidget);
        final sheet = controller(t);
        expect(sheet.detent, SteriaSheetDetent.medium);
        final height = sheet.heightFraction;
        sheet.showCompact();
        await t.pumpAndSettle();
        expect(find.byType(MapCardCapsule), findsOneWidget);
        expect(key('bird-title'), findsNothing);
        await t.tapAt(t.getCenter(key('bird-short-title')));
        await t.pumpAndSettle();
        expect(sheet.heightFraction, closeTo(height, .001));
        await t.tap(key('bird-cover'));
        await t.pumpAndSettle();
        expect(sheet.heightFraction, 1);
        expect(key('bird-full-title'), findsOneWidget);
        expect(find.text('Не видели больше 30 дней'), findsOneWidget);
        await t.ensureVisible(find.text('Ближайшее место наблюдения'));
        await t.pumpAndSettle();
        await t.tap(find.text('Ближайшее место наблюдения'));
        await t.pumpAndSettle();
        expect(picked, lake);
        await t.tap(key('building-sheet-back'));
        await t.pumpAndSettle();
        expect(sheet.heightFraction, closeTo(height, .001));
        await t.tap(key('map-building-close'));
        await t.pumpAndSettle();
        expect(dismissed, 1);
        expect(api.calls, 1);
      },
    );
  }
  testWidgets('low screen resolves back to the short capsule', (t) async {
    await mount(t, _Api(), size: const Size(788, 384));
    expect(key('bird-full-title'), findsOneWidget);
    await t.tap(key('building-sheet-back'));
    await t.pumpAndSettle();
    expect(key('bird-short-title'), findsOneWidget);
  });
  testWidgets('late detail cannot replace the current selection', (t) async {
    final old = Completer<BirdData>();
    final api = _Api()..pending = old;
    await mount(t, api);
    api.pending = null;
    await mount(t, api, bird: egret);
    old.complete(const BirdData(species: [king]));
    await t.pumpAndSettle();
    expect(find.text(egret.name), findsOneWidget);
    expect(find.text(king.name), findsNothing);
    expect(api.calls, 2);
  });
  testWidgets('recover from a failed read and keep seed without media', (
    t,
  ) async {
    final api = _Api()..fail = true;
    await mount(t, api);
    expect(find.text(king.name), findsOneWidget);
    api.fail = false;
    await t.tap(find.text('Нет данных. Повторить'));
    await t.pumpAndSettle();
    expect(api.calls, 2);
    expect(find.text('Нет данных. Повторить'), findsNothing);
    expect(key('bird-voice'), findsNothing);
  });
  testWidgets(
    'place keeps species selection and full list on compact display',
    (t) async {
      BirdSpecies? seen;
      await mount(
        t,
        _Api(),
        size: const Size(320, 640),
        scale: 1.5,
        bird: null,
        select: (b) => seen = b,
      );
      expect(find.text('86 видов за всё время'), findsOneWidget);
      await Scrollable.ensureVisible(
        t.element(find.text(egret.name)),
        alignment: .5,
      );
      await t.pumpAndSettle();
      await t.tap(find.text(egret.name));
      expect(seen, egret);
      await Scrollable.ensureVisible(
        t.element(find.text('Все виды и наблюдения')),
        alignment: .5,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Все виды и наблюдения'));
      await t.pumpAndSettle();
      expect(find.text('Открыть место на eBird'), findsOneWidget);
      await t.tap(key('bird-back'));
      await t.pumpAndSettle();
      expect(controller(t).detent, SteriaSheetDetent.medium);
    },
  );
  testWidgets('media labels, single voice, lifecycle and error state', (
    t,
  ) async {
    final voice = BirdVoice();
    addTearDown(voice.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BirdPlayerRow(voice: voice, item: clip),
        ),
      ),
    );
    expect(find.text('Позыв в полёте'), findsOneWidget);
    expect(find.text('0:00 / 1:17'), findsOneWidget);
    expect(find.text('Автор'), findsOneWidget);
    expect(voiceKind('song'), 'Песня');
    expect(voiceKind('call'), 'Позыв');
    expect(voiceKind(''), 'Голос птицы');
    voice.current = clip;
    voice.failed = true;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BirdPlayerRow(voice: voice, item: clip),
        ),
      ),
    );
    expect(find.textContaining('Не удалось воспроизвести'), findsOneWidget);
    voice.didChangeAppLifecycleState(AppLifecycleState.paused);
    await t.pump();
    expect(voice.current, isNull);
    expect(find.textContaining('Не удалось воспроизвести'), findsNothing);
  });
  testWidgets('preference, attribution, day/week statistics and retry', (
    t,
  ) async {
    final api = _Api();
    await t.pumpWidget(
      RepositoryProvider<BirdApi>.value(
        value: api,
        child: const MaterialApp(home: Scaffold(body: BirdSettingsEntry())),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(key('bird-setting'));
    await t.pumpAndSettle();
    expect(api.enabled, false);
    api.fail = true;
    await t.tap(key('bird-setting'));
    await t.pumpAndSettle();
    expect(t.widget<CupertinoSwitch>(key('bird-setting')).value, false);
    expect(find.textContaining('Изменение не сохранено'), findsOneWidget);
    await t.tap(find.text('Источники и лицензии'));
    await t.pumpAndSettle();
    expect(find.byType(BirdSourcesPage), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Статистика запросов птиц'));
    await t.pumpAndSettle();
    api.fail = false;
    await t.tap(find.text('Не удалось загрузить. Повторить'));
    await t.pumpAndSettle();
    expect(find.text('eBird'), findsOneWidget);
    expect(
      t
          .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first,
          )
          .value,
      .6,
    );
    await t.tap(find.text('Неделя'));
    await t.pumpAndSettle();
    expect(find.text('За этот период запросов нет'), findsOneWidget);
    expect(api.days, [1, 1, 7]);
  });
}
