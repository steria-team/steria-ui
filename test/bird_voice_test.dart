import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:steriaf/bloc/birds/birds.dart';
import 'package:steriaf/ui/widgets/bird_player.dart';

class _Player implements AudioPlayer {
  final calls = <String>[];
  final seeks = <Duration?>[];
  final states = StreamController<PlayerState>.broadcast(sync: true);
  final errors = StreamController<PlayerException>.broadcast(sync: true);
  Completer<Duration?>? pending;
  Completer<void>? pendingPause;
  bool failSeek = false;
  @override
  ProcessingState processingState = ProcessingState.ready;
  @override
  Stream<PlayerState> get playerStateStream => states.stream;
  @override
  Stream<PlayerException> get errorStream => errors.stream;
  @override
  Stream<Duration> get positionStream =>
      Stream.value(const Duration(seconds: 7));
  @override
  Duration? get duration => const Duration(seconds: 19);
  @override
  Future<Duration?> setUrl(
    String url, {
    Map<String, String>? headers,
    Duration? initialPosition,
    bool preload = true,
    dynamic tag,
  }) async {
    calls.add(url);
    if (pending case final value?) return value.future;
    return duration;
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    seeks.add(position);
    calls.add('seek');
    if (failSeek) throw StateError('seek failed');
    processingState = ProcessingState.ready;
  }

  @override
  Future<void> play() async {
    calls.add('play');
    states.add(PlayerState(true, processingState));
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    if (pendingPause case final gate?) await gate.future;
    states.add(PlayerState(false, processingState));
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    states.add(PlayerState(false, ProcessingState.idle));
  }

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    await states.close();
    await errors.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const a = BirdMedia(
  url: 'https://audio.example.org/a',
  type: 'song',
  author: 'Фотограф',
  license: 'CC BY',
  source: 'xeno-canto',
);
const b = BirdMedia(url: 'https://audio.example.org/b', type: 'call');
void main() {
  testWidgets(
    'a single audio player loads only on tap, can replay, pause, resume and switch',
    (t) async {
      final player = _Player();
      final voice = BirdVoice(player: player);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BirdPlayerRow(voice: voice, item: a),
          ),
        ),
      );
      expect(player.calls, isEmpty);
      await t.tap(find.byTooltip('Послушать: Песня'));
      await t.pumpAndSettle();
      expect(find.text('0:07 / 0:19'), findsOneWidget);
      await t.tap(find.byTooltip('Приостановить: Песня'));
      await t.pumpAndSettle();
      expect(voice.playing, isFalse);
      await voice.toggle(a);
      player.processingState = ProcessingState.completed;
      player.states.add(PlayerState(true, ProcessingState.completed));
      expect(voice.playing, isFalse);
      await voice.toggle(a);
      await voice.toggle(b);
      expect(player.seeks, [Duration.zero]);
      expect(player.calls, [
        'stop',
        a.url,
        'play',
        'pause',
        'play',
        'seek',
        'play',
        'stop',
        b.url,
        'play',
      ]);
      voice.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(voice.current, b);
      voice.didChangeAppLifecycleState(AppLifecycleState.hidden);
      expect(player.calls.last, 'stop');
      expect(voice.current, isNull);
      await t.pumpWidget(const SizedBox());
      voice.dispose();
      expect(player.calls.last, 'dispose');
    },
  );
  testWidgets(
    'seek existing audio without loading or playing, including paused and closed',
    (t) async {
      final player = _Player();
      final voice = BirdVoice(player: player);
      addTearDown(voice.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BirdPlayerRow(voice: voice, item: a),
          ),
        ),
      );
      final progress = find.byKey(const ValueKey('bird-voice-progress'));
      await t.tapAt(t.getCenter(progress));
      expect(player.calls, isEmpty);
      await voice.toggle(a);
      await voice.toggle(a); // pause
      await t.pumpAndSettle();
      await t.tapAt(t.getCenter(progress));
      await t.pumpAndSettle();
      expect(player.seeks, [const Duration(milliseconds: 9500)]);
      expect(player.calls.where((e) => e == 'play'), hasLength(1));
      expect(voice.playing, isFalse);
      await voice.seekFraction(b, .5); // wrong clip
      await voice.seekFraction(a, double.nan);
      expect(player.seeks, hasLength(1));
      await voice.seekFraction(a, 2); // boundary
      expect(player.seeks.last, const Duration(seconds: 19));
      voice.stop();
      await voice.seekFraction(a, .2);
      expect(player.seeks, hasLength(2));
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'accessible seek steps, completion, cancellation and errors retain clip ownership',
    (t) async {
      final player = _Player();
      final voice = BirdVoice(player: player);
      addTearDown(voice.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BirdPlayerRow(voice: voice, item: a),
          ),
        ),
      );
      await voice.toggle(a);
      await voice.toggle(a);
      await t.pumpAndSettle();
      final semantics = t
          .widget<Semantics>(
            find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.label == 'Воспроизведение',
            ),
          )
          .properties;
      expect(semantics.increasedValue, '0:12');
      expect(semantics.decreasedValue, '0:02');
      semantics.onIncrease!();
      semantics.onDecrease!();
      await t.pumpAndSettle();
      expect(player.seeks, [
        const Duration(seconds: 12),
        const Duration(seconds: 2),
      ]);
      player.processingState = ProcessingState.completed;
      await voice.seekFraction(a, .25);
      expect(player.seeks.last, const Duration(milliseconds: 4750));
      expect(player.calls.sublist(player.calls.length - 2), ['pause', 'seek']);
      expect(player.calls.where((e) => e == 'play'), hasLength(1));
      player.processingState = ProcessingState.completed;
      final pause = player.pendingPause = Completer<void>();
      final old = voice.seekFraction(a, .8);
      voice.stop();
      pause.complete();
      await old;
      expect(player.seeks, hasLength(3));
      player.pendingPause = null;
      player.processingState = ProcessingState.ready;
      await voice.toggle(b);
      player.failSeek = true;
      await voice.seekFraction(b, .5);
      expect(voice.failed, isTrue);
      expect(voice.playing, isFalse);
      await voice.seekFraction(b, .2);
      expect(player.seeks, hasLength(4));
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'a stopped or replaced download cannot start or report an error in the next clip',
    (t) async {
      final player = _Player();
      final voice = BirdVoice(player: player);
      addTearDown(voice.dispose);
      final load = player.pending = Completer<Duration?>();
      final first = voice.toggle(a);
      await t.pump();
      expect(voice.busy, isTrue);
      player.pending = null;
      await voice.toggle(b);
      load.completeError(StateError('old read failed'));
      await first;
      expect(voice.current, b);
      expect(voice.failed, isFalse);
      expect(voice.playing, isTrue);
      player.errors.add(PlayerException(1, 'offline', 0));
      expect(voice.failed, isTrue);
      expect(voice.playing, isFalse);
      final next = player.pending = Completer<Duration?>();
      final retry = voice.toggle(b);
      await t.pump();
      await voice.toggle(b);
      next.complete(null);
      await retry;
      expect(player.calls.where((e) => e == 'play'), hasLength(1));
      expect(voice.current, isNull);
      final bad = player.pending = Completer<Duration?>();
      final start = voice.toggle(a);
      await t.pump();
      bad.completeError(StateError('retry'));
      await start;
      expect(voice.failed, isTrue);
    },
  );
}
