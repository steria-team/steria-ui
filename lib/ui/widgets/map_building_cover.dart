import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/api/owner_http.dart' show publicGuest,ownerActionsAllowed,accessEpoch,accessEpochIsCurrent;
import 'package:steriaf/ui/glass/glass_theme.dart';

import 'house_image.dart';
import 'house_picture_switch.dart';
import 'press_feedback.dart';

/// The drawings of one building that already exist, for its floating card.
/// Reads only: nothing here can start a drawing. The full card keeps its own
/// state and is the only place with a button that starts one.
class MapBuildingDrawings extends ChangeNotifier {
  MapBuildingDrawings({this.pause = const Duration(seconds: 5)});

  final Duration pause;
  final _scopeEpoch=accessEpoch;
  bool get _current=>!_disposed&&accessEpochIsCurrent(_scopeEpoch);
  static const _polls = 240;

  final _ready = <PictureChoice, Uint8List>{};
  Map<PictureChoice,Uint8List> get ready=>_current?_ready:const {};
  final _running = <PictureChoice>{};
  final _busy = <PictureChoice>{};
  Map<PictureChoice, String> _paths = const {};
  Timer? _timer;
  int _polled = 0, _pathsRevision=0;
  bool _disposed = false, _watching = false, _answered = false;

  bool get running => _current&&_running.isNotEmpty;

  /// Nothing is known yet: do not claim that there is no picture.
  bool get checking => _current&&_paths.isNotEmpty && !_answered;

  static Map<PictureChoice, String> paths(HouseData house,
      {required bool drawings, required bool approximate}) => {
    if (drawings) ...{
      PictureChoice.classic: ?house.illustration,
      PictureChoice.beta: ?house.illustrationBeta,
    },
    if (approximate) PictureChoice.approximate: ?house.illustrationApproximate,
  };

  /// What can be read for the current building. A repeated call with the same
  /// paths reads nothing again.
  void offer(Map<PictureChoice, String> paths) {
    if (!_current || paths.length == _paths.length &&
        paths.entries.every((it) => _paths[it.key] == it.value)) return;
    _ready.removeWhere((choice, _) => paths[choice] != _paths[choice]);
    _running.removeWhere((choice)=>paths[choice]!=_paths[choice]);
    _paths = paths;_pathsRevision++;
    _answered = false;
    if (_watching) _read();
  }

  /// Whether the card with the picture is what the person looks at.
  void watch(bool value) {
    if (!_current || _watching == value) return;
    _watching = value;
    _timer?.cancel();
    if (value) {
      _polled = 0;
      _read();
    }
  }

  Future<void> _read() async {
    if(!_current)return;
    final revision=_pathsRevision;
    final wanted = [
      for (final entry in _paths.entries)
        if (!_ready.containsKey(entry.key) && !_busy.contains(entry.key)) entry,
    ];
    if (wanted.isEmpty) return;
    await Future.wait([for (final entry in wanted) _one(entry.key, entry.value)]);
    if (!_current) return;
    if(revision!=_pathsRevision){if(_watching)unawaited(_read());return;}
    _answered = true;
    notifyListeners();
    _timer?.cancel();
    if (ownerActionsAllowed && _watching && running && _polled++ < _polls) _timer = Timer(pause, _read);
  }

  Future<void> _one(PictureChoice choice, String path) async {
    _busy.add(choice);
    try {
      final answer = await HouseRepository().illustration(path);
      if (!_current || _paths[choice] != path) return;
      if(publicGuest&&answer.status!=IllustrationStatus.ready){_running.remove(choice);return;}
      answer.status == IllustrationStatus.drawing
          ? _running.add(choice) : _running.remove(choice);
      if (answer.status == IllustrationStatus.ready) {
        if (answer.picture case final picture?) _ready[choice] = picture;
      }
    } catch (_) {
      // Without a network the last known state stays.
    } finally {
      _busy.remove(choice);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _ready.clear();_running.clear();
    _timer?.cancel();
    super.dispose();
  }
}

/// The picture of the floating card: the photo, or the drawings that are
/// ready, or a calm background with «Нарисовать».
class MapBuildingCover extends StatefulWidget {
  const MapBuildingCover({super.key, required this.house, required this.waiting,
    required this.drawings, required this.onOpen, this.onDraw,this.allowMedia=true});

  final HouseData house;

  /// The facts of the building are still being read.
  final bool waiting,allowMedia;
  final MapBuildingDrawings drawings;

  /// Null on the full screen, where the card is already open.
  final VoidCallback? onOpen;
  final VoidCallback? onDraw;

  @override
  State<MapBuildingCover> createState() => _MapBuildingCoverState();
}

class _MapBuildingCoverState extends State<MapBuildingCover> {
  final _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Widget _openable(Widget picture) => SteriaPressable(
    key: const ValueKey('map-preview-details'),
    label: 'Подробнее', onTap: widget.onOpen ?? () {}, scale: 1,
    child: ExcludeSemantics(child: picture),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.drawings,
    builder: (context, _) {
      if(!widget.allowMedia)return DecoratedBox(decoration:BoxDecoration(gradient:noPictureGradient(Theme.of(context).brightness==Brightness.dark)),child:const SizedBox.expand());
      if (widget.house.photo case final photo? when !publicGuest || photo.asset==null) {
        return _openable(HouseImage(photo: photo));
      }
      final ready = widget.drawings.ready;
      if (ready.isNotEmpty) return _drawings(ready);
      return _empty(context);
    },
  );

  Widget _drawings(Map<PictureChoice, Uint8List> ready) {
    final choices = ready.keys.toList();
    final page = _page.clamp(0, choices.length - 1);
    return Stack(fit: StackFit.expand, children: [
      _openable(PageView(
        key: const ValueKey('map-building-drawings'),
        controller: _pages,
        onPageChanged: (value) => setState(() => _page = value),
        children: [
          for (final choice in choices)
            Image.memory(ready[choice]!, fit: BoxFit.cover, gaplessPlayback: true,
              errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF8E9AA8),
                child: NoPicture('Рисунок не загрузился'))),
        ],
      )),
      Positioned(left: 10, right: 10, bottom: 10, child: IgnorePointer(child: Row(children: [
        Expanded(child: Align(alignment: Alignment.centerLeft, child: DecoratedBox(
          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            child: Text(drawingCaption(widget.house, choices[page]), maxLines: 2,
              style: const TextStyle(color: Colors.white, fontSize: 11, height: 1.2)))))),
        const SizedBox(width: 10),
        if (choices.length > 1) for (var i = 0; i < choices.length; i++) Container(
          width: i == page ? 15 : 5, height: 5, margin: const EdgeInsets.only(left: 4),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: i == page ? 1 : .6),
            borderRadius: BorderRadius.circular(3))),
      ]))),
    ]);
  }

  Widget _empty(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<GlassColors>();
    final dark = theme.brightness == Brightness.dark;
    final quiet = widget.waiting || widget.drawings.checking;
    return Stack(fit: StackFit.expand, children: [
      _openable(DecoratedBox(decoration: BoxDecoration(gradient: noPictureGradient(dark)),
        child: const SizedBox.expand())),
      if (!quiet) Center(child: FittedBox(fit: BoxFit.scaleDown,
        child: Padding(padding: const EdgeInsets.fromLTRB(16, 30, 16, 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            // The words let a tap through to the card below them.
            IgnorePointer(child: Text(widget.drawings.running ? 'Рисунок готовится' : publicGuest ? 'Фото пока не опубликовано' : 'Фото пока нет',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700,
                color: dark ? Colors.white : const Color(0xff172033)))),
            if (widget.onDraw case final draw? when ownerActionsAllowed && !widget.drawings.running) ...[
              const SizedBox(height: 12),
              FilledButton.icon(key: const ValueKey('draw-building-from-card'), onPressed: draw,
                style: FilledButton.styleFrom(
                  backgroundColor: colors?.accent ?? theme.colorScheme.primary,
                  foregroundColor: dark ? Colors.black : Colors.white,
                  minimumSize: const Size(44, 44), visualDensity: VisualDensity.standard,
                  tapTargetSize: MaterialTapTargetSize.padded, shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                icon: const Icon(CupertinoIcons.pencil, size: 19), label: const Text('Нарисовать')),
            ],
          ])))),
    ]);
  }
}

/// Behind «Фото пока нет», on the card and on the full screen.
LinearGradient noPictureGradient(bool dark) => LinearGradient(
  begin: Alignment.topCenter, end: Alignment.bottomCenter,
  colors: dark ? const [Color(0xff343b4f), Color(0xff262b38)]
      : const [Color(0xffc3cbdd), Color(0xffdde2ec)]);

String drawingCaption(HouseData house, PictureChoice choice) => switch (choice) {
  PictureChoice.approximate => house.approximateDrawingLabel,
  PictureChoice.beta => 'Создано ИИ Бета · примерный вид',
  _ => 'Создано ИИ · примерный вид',
};
