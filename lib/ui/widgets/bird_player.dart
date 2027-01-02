import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:steriaf/bloc/birds/birds.dart';

import 'bird_sources.dart';

/// Owned by a single selected card, shared by its compact and expanded controls.
/// Creating a widget never loads or plays an audio file.
class BirdVoice extends ChangeNotifier with WidgetsBindingObserver {
  BirdVoice({AudioPlayer? player}) : _player = player {
    WidgetsBinding.instance.addObserver(this);
  }
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _state;
  StreamSubscription<PlayerException>? _errors;
  BirdMedia? current;
  bool busy = false, failed = false, playing = false;
  int _epoch = 0;
  Stream<Duration> get position =>
      _player?.positionStream ?? const Stream.empty();
  Duration get duration =>
      _player?.duration ?? Duration(seconds: current?.duration ?? 0);
  void _failed(int generation) {
    if (generation != _epoch) return;
    failed = true;
    busy = false;
    playing = false;
    notifyListeners();
  }

  Future<void> toggle(BirdMedia item) async {
    if (busy && current?.url == item.url) {
      stop();
      return;
    }
    final generation = ++_epoch;
    final resume = current?.url == item.url && !failed;
    current = item;
    failed = false;
    try {
      final p = _player ??= AudioPlayer();
      _state ??= p.playerStateStream.listen((event) {
        if (_player != p || current == null || failed) return;
        playing =
            event.playing && event.processingState != ProcessingState.completed;
        notifyListeners();
      });
      _errors ??= p.errorStream.listen((_) {
        if (_player == p && current != null) _failed(_epoch);
      });
      if (resume && playing) {
        await p.pause();
        return;
      }
      if (!resume) {
        playing = false;
        busy = true;
        notifyListeners();
        await p.stop();
        if (generation != _epoch) return;
        await p.setUrl(item.url);
      } else if (p.processingState == ProcessingState.completed) {
        await p.seek(Duration.zero);
      }
      if (generation != _epoch || failed) return;
      busy = false;
      notifyListeners();
      await p.play();
    } catch (_) {
      _failed(generation);
    }
  }

  // Scrubbing never loads a recording or starts playback. Only the current
  // already-loaded clip is seekable, even if it is paused.
  Future<void> seekFraction(BirdMedia item, double fraction) async {
    final p = _player;
    final generation = _epoch;
    if (p == null ||
        current?.url != item.url ||
        busy ||
        failed ||
        duration.inMilliseconds <= 0 ||
        !fraction.isFinite)
      return;
    try {
      if (p.processingState == ProcessingState.completed) {
        await p.pause();
        if (generation != _epoch) return;
      }
      await p.seek(
        Duration(
          milliseconds: (duration.inMilliseconds * fraction.clamp(0.0, 1.0))
              .round(),
        ),
      );
    } catch (_) {
      _failed(generation);
    }
  }

  void stop({bool notify = true}) {
    _epoch++;
    current = null;
    busy = false;
    playing = false;
    failed = false;
    unawaited(_player?.stop().catchError((Object _) {}));
    if (notify) notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && current != null) stop();
  }

  @override
  void dispose() {
    _epoch++;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_state?.cancel());
    unawaited(_errors?.cancel());
    final player = _player;
    _player = null;
    unawaited(player?.dispose());
    super.dispose();
  }
}

String voiceKind(String type) {
  if (type.toLowerCase().contains('flight call')) return 'Позыв в полёте';
  if (type.toLowerCase().contains('song')) return 'Песня';
  if (type.toLowerCase().contains('call')) return 'Позыв';
  return 'Голос птицы';
}

String _time(Duration d) =>
    "${d.inMinutes}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}";

class BirdPlayerRow extends StatelessWidget {
  const BirdPlayerRow({super.key, required this.voice, required this.item});
  final BirdVoice voice;
  final BirdMedia item;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: voice,
    builder: (context, _) {
      final active = voice.current?.url == item.url;
      final on = active && voice.playing;
      final duration = active
          ? voice.duration
          : Duration(seconds: item.duration);
      final dark = Theme.of(context).brightness == Brightness.dark;
      final color = dark ? const Color(0xff80e4d4) : const Color(0xff005b51);
      return Column(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              color: color.withValues(alpha: .1),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  IconButton.filled(
                    style: IconButton.styleFrom(
                      shape: const CircleBorder(),
                      backgroundColor: color,
                      foregroundColor: dark ? Colors.black : Colors.white,
                      minimumSize: const Size(44, 44),
                    ),
                    tooltip:
                        '${on ? "Приостановить" : "Послушать"}: ${voiceKind(item.type)}',
                    onPressed: () => voice.toggle(item),
                    icon: Icon(on ? Icons.pause : Icons.play_arrow),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: StreamBuilder<Duration>(
                      stream: active ? voice.position : null,
                      builder: (context, snapshot) {
                        final now = active
                            ? snapshot.data ?? Duration.zero
                            : Duration.zero;
                        final total = duration.inMilliseconds;
                        final fraction = total <= 0
                            ? 0.0
                            : (now.inMilliseconds / total).clamp(0.0, 1.0);
                        final seekable =
                            active && !voice.busy && !voice.failed && total > 0;
                        void seek(double value) =>
                            unawaited(voice.seekFraction(item, value));
                        return LayoutBuilder(
                          builder: (context, bounds) => Semantics(
                            label: 'Воспроизведение',
                            value: active && voice.busy
                                ? 'Загрузка'
                                : _time(now),
                            decreasedValue: seekable
                                ? _time(
                                    Duration(
                                      milliseconds: (now.inMilliseconds - 5000)
                                          .clamp(0, total)
                                          .toInt(),
                                    ),
                                  )
                                : null,
                            increasedValue: seekable
                                ? _time(
                                    Duration(
                                      milliseconds: (now.inMilliseconds + 5000)
                                          .clamp(0, total)
                                          .toInt(),
                                    ),
                                  )
                                : null,
                            onDecrease: seekable
                                ? () => seek(fraction - 5000 / total)
                                : null,
                            onIncrease: seekable
                                ? () => seek(fraction + 5000 / total)
                                : null,
                            child: GestureDetector(
                              key: const ValueKey('bird-voice-progress'),
                              behavior: HitTestBehavior.opaque,
                              onTapUp: seekable && bounds.maxWidth > 0
                                  ? (event) => seek(
                                      event.localPosition.dx / bounds.maxWidth,
                                    )
                                  : null,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        voiceKind(item.type),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: color,
                                        ),
                                      ),
                                      Text(
                                        '${_time(now)} / ${_time(duration)}',
                                        style: TextStyle(
                                          color: color,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  SizedBox(
                                    height: 22,
                                    child: CustomPaint(
                                      painter: _VoiceProgress(color, fraction),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (active && voice.failed)
            const Text('Не удалось воспроизвести запись. Попробуйте ещё раз.'),
          BirdCredit(media: item),
        ],
      );
    },
  );
}

/// A decorative pattern like the design's player. Only the played extent
/// encodes data, from the actual position and duration reported by the player.
class _VoiceProgress extends CustomPainter {
  const _VoiceProgress(this.color, this.fraction);
  final Color color;
  final double fraction;
  @override
  void paint(Canvas canvas, Size size) {
    const bars = [
      .14,
      .29,
      .75,
      .54,
      .95,
      .43,
      .21,
      .52,
      .24,
      .36,
      .85,
      .76,
      .39,
      .21,
      .16,
      .32,
      .54,
      .3,
      .14,
    ];
    final brush = Paint()
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i * 4.5 + 2 < size.width; i++) {
      final x = 1.5 + i * 4.5;
      final dy = (size.height - 3) * bars[i % bars.length] / 2;
      brush.color = x < size.width * fraction
          ? color
          : color.withValues(alpha: .30);
      canvas.drawLine(
        Offset(x, size.height / 2 - dy),
        Offset(x, size.height / 2 + dy),
        brush,
      );
    }
  }

  @override
  bool shouldRepaint(_VoiceProgress old) =>
      old.color != color || old.fraction != fraction;
}
