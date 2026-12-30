import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/widgets/house_image.dart';

/// The photo of a building or, when there is none, a drawing by an AI. The
/// backend makes the drawing when somebody opens the building for the first
/// time, which can take a minute or two.
class HousePicture extends StatelessWidget {
  const HousePicture({
    super.key,
    required this.house,
    required this.height,
    this.labelTop = 12,
  });

  final HouseData house;
  final double height;

  /// Distance from the top to the label of a drawing.
  final double labelTop;

  /// Whether there is, or may soon be, something to look at.
  static bool offered(HouseData house) =>
      house.photo != null || house.illustration != null;

  @override
  Widget build(BuildContext context) {
    final illustration = house.illustration;
    return house.photo != null || illustration == null
        ? HouseImage(photo: house.photo, height: height)
        : _Illustration(
            key: ValueKey(illustration),
            path: illustration,
            height: height,
            labelTop: labelTop,
          );
  }
}

class _Illustration extends StatefulWidget {
  const _Illustration({
    super.key,
    required this.path,
    required this.height,
    required this.labelTop,
  });

  final String path;
  final double height;
  final double labelTop;

  @override
  State<_Illustration> createState() => _IllustrationState();
}

class _IllustrationState extends State<_Illustration> {
  static const _pause = Duration(seconds: 3);
  static const _attempts = 100;

  Timer? _timer;
  int _asked = 0;
  bool _drawing = false;
  Uint8List? _picture;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _ask() async {
    _asked++;
    IllustrationAnswer answer;
    try {
      answer = await HouseRepository().illustration(widget.path);
    } catch (_) {
      // The phone may have lost the network for a moment while waiting.
      answer = IllustrationAnswer(
          _drawing ? IllustrationStatus.drawing : IllustrationStatus.failed);
    }
    if (!mounted) return;
    setState(() {
      switch (answer.status) {
        case IllustrationStatus.ready:
          _picture = answer.picture;
        case IllustrationStatus.drawing when _asked < _attempts:
          _drawing = true;
          _timer = Timer(_pause, _ask);
        case IllustrationStatus.unknown:
          _problem = 'Фото пока нет';
        case IllustrationStatus.limited:
          _problem = 'Новые рисунки появятся завтра';
        case IllustrationStatus.drawing || IllustrationStatus.failed:
          _problem = 'Рисунок не получился';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final picture = _picture;
    final problem = _problem;
    return Container(
      height: widget.height,
      width: double.infinity,
      color: const Color(0xFF8E9AA8),
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        layoutBuilder: (current, previous) => Stack(
          fit: StackFit.expand,
          children: [...previous, ?current],
        ),
        child: picture != null
            ? Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(
                    picture,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        const NoPicture('Рисунок не загрузился'),
                  ),
                  Positioned(
                    top: widget.labelTop,
                    right: 16 + MediaQuery.paddingOf(context).right,
                    child: const _Label(),
                  ),
                ],
              )
            : problem != null
                ? NoPicture(problem)
                : _Waiting(drawing: _drawing),
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.drawing});

  final bool drawing;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CupertinoActivityIndicator(radius: 16, color: Colors.white),
            if (drawing) ...[
              const SizedBox(height: 12),
              const Text(
                'ИИ рисует здание.\nЭто займёт пару минут',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 15),
              ),
            ],
          ],
        ),
      );
}

class _Label extends StatelessWidget {
  const _Label();

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            'Создано ИИ · примерный вид',
            style: TextStyle(color: Colors.white, fontSize: 13),
          ),
        ),
      );
}
