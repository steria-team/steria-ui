import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/version/time_ago.dart';
import 'package:steriaf/ui/widgets/architect_works.dart';
import 'package:steriaf/ui/widgets/construction_site.dart';

const String myDrawingsTitle = 'Мои рисунки';

/// Gives both designs the drawings of the visitor and asks again while some of
/// them are in progress.
class MyDrawingsLoader extends StatefulWidget {
  const MyDrawingsLoader({super.key, required this.builder});

  /// The drawings are null when there is nothing to show but the note: they
  /// are not loaded yet, or cannot be. The note is null while they load.
  final Widget Function(
    BuildContext context,
    List<MyDrawing>? drawings,
    String? note,
    VoidCallback retry,
  )
  builder;

  @override
  State<MyDrawingsLoader> createState() => _MyDrawingsLoaderState();
}

class _MyDrawingsLoaderState extends State<MyDrawingsLoader> {
  static const _pause = Duration(seconds: 3);

  Timer? _timer;
  List<MyDrawing>? _drawings;
  String? _note;

  /// A card over the page may have started a drawing.
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    _timer?.cancel();
    final account = context.read<AccountCubit>();
    final session = account.state.session;
    List<MyDrawing>? drawings;
    String? note;
    try {
      drawings = session == null
          ? null
          : await HouseRepository().myDrawings(session);
      if (drawings == null) {
        if (session != null) await account.expired();
        note = 'Войдите в настройках, чтобы увидеть свои рисунки';
      }
    } catch (_) {
      // The phone may have lost the network for a moment.
      drawings = _drawings;
      if (drawings == null) note = 'Не удалось загрузить рисунки. Повторить';
    }
    if (!mounted) return;
    setState(() {
      _drawings = drawings;
      _note = note;
    });
    if (drawings != null) _wait();
  }

  void _wait() => _timer = Timer(_pause, () {
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      _covered = true;
      _wait();
    } else if (_covered ||
        _drawings!.any((one) => one.status == IllustrationStatus.drawing)) {
      _covered = false;
      _load();
    } else {
      _wait();
    }
  });

  void _retry() {
    setState(() => _note = null);
    _load();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _drawings, _note, _retry);
}

/// A row of the list: the building and what becomes of its drawing.
class MyDrawingRow extends StatelessWidget {
  const MyDrawingRow({
    super.key,
    required this.drawing,
    required this.color,
    required this.secondaryColor,
    required this.accent,
  });

  final MyDrawing drawing;
  final Color color;
  final Color secondaryColor;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final house = drawing.house;
    final stage = drawing.stage ?? IllustrationStage.queued;
    final inProgress = drawing.status == IllustrationStatus.drawing;
    final steps = drawing.approximate ? 2 : IllustrationStage.values.length;
    final current = drawing.approximate
        ? (stage == IllustrationStage.painting ? 1 : 0)
        : stage.index;
    return Row(
      children: [
        HouseThumbnail(
          photo: house.photo,
          drawing: drawing.status == IllustrationStatus.ready
              ? (drawing.approximate
                    ? house.illustrationApproximate
                    : house.illustration)
              : null,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                workTitle(house),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              if (drawing.approximate)
                const Text('ИИ по описанию · примерный вид'),
              Text(switch (drawing.status) {
                IllustrationStatus.drawing =>
                  '${drawing.approximate && stage == IllustrationStage.painting ? 'Рисую по описанию' : ConstructionSite.texts[stage]} · '
                      'шаг ${current + 1} из $steps',
                IllustrationStatus.ready => 'Готов · ${timeAgo(drawing.at)}',
                IllustrationStatus.unknown =>
                  'Об этом здании слишком мало известно, чтобы рисовать',
                _ =>
                  'Не получилось. Попробуйте ещё раз в карточке здания '
                      'через 10 минут',
              }, style: TextStyle(color: secondaryColor, fontSize: 14)),
              if (inProgress) ...[
                const SizedBox(height: 8),
                ExcludeSemantics(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: (current + 0.5) / steps),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 600),
                    builder: (context, value, _) => LinearProgressIndicator(
                      value: value,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(3),
                      color: accent,
                      backgroundColor: secondaryColor.withValues(alpha: 0.25),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        Icon(CupertinoIcons.chevron_forward, size: 18, color: secondaryColor),
      ],
    );
  }
}

/// Under the title of the page.
String myDrawingsNote(List<MyDrawing> drawings) {
  if (drawings.isEmpty) {
    return 'Здесь появятся здания, которые для вас нарисует ИИ. Откройте '
        'карточку здания без фото или нажмите «ИИ» над фото.';
  }
  return drawings.any((one) => one.status == IllustrationStatus.drawing)
      ? 'Рисование идёт на сервере, приложение можно закрыть.'
      : 'Рисунки за последние 60 дней';
}

/// Restore the correct city before opening a scoped saved drawing. A disabled
/// city is not silently re-enabled and never becomes a Petersburg address.
Future<bool> selectDrawingCity(BuildContext context, HouseData house) async {
  final cities = context.read<CityCubit>();
  if (house.cityId == 'spb') {
    if (cities.enabled) await cities.choose(City.spb);
    return context.mounted;
  }
  if (!cities.enabled || (house.metropolis && !cities.metropolises))
    return false;
  final catalog = await cities.refresh();
  if (!context.mounted || !cities.enabled) return false;
  final city = catalog
      .where((candidate) => candidate.id == house.cityId)
      .firstOrNull;
  if (city == null) return false;
  await cities.choose(city);
  return context.mounted && cities.state.id == house.cityId;
}
