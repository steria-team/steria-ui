import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/house/geometry_canary.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

import 'construction_site.dart';
import 'picture_viewer.dart';
import 'research_desk.dart';

/// Never appears on an ordinary building or without a server-authorized owner
/// status. The normal photo/AI/Beta selector and cache are not touched.
class GeometryCanaryPanel extends StatelessWidget {
  const GeometryCanaryPanel({
    super.key,
    required this.house,
    required this.blocked,this.settledEntry,
  });
  final HouseData house;
  final bool blocked;
  final ValueListenable<bool>? settledEntry;
  @override
  Widget build(BuildContext context) {
    final session = context.watch<AccountCubit>().state.session;
    if (session == null || !GeometryCanaryRepository.isTarget(house))
      return const SizedBox.shrink();
    return _OwnerGeometryCanary(session: session, blocked: blocked,settledEntry:settledEntry);
  }
}

class _OwnerGeometryCanary extends StatefulWidget {
  const _OwnerGeometryCanary({required this.session, required this.blocked,this.settledEntry});
  final String session;
  final bool blocked;
  final ValueListenable<bool>? settledEntry;
  @override
  State<_OwnerGeometryCanary> createState() => _OwnerGeometryCanaryState();
}

class _OwnerGeometryCanaryState extends State<_OwnerGeometryCanary> {
  static const _repo = GeometryCanaryRepository();
  Timer? _timer;
  int _generation = 0, _polls = 0;
  GeometryCanaryStatus? _status;
  Uint8List? _image;
  bool _busy = false,
      _submitting = false,
      _uncertain = false,
      _sent = false,
      _paused = false;
  String? _message;
  bool _sheetPending=false;
  Uint8List? _heldImage;
  bool get _sheetCanRead=>widget.settledEntry?.value!=false;
  void _gateChanged(){
    final scheduled=_timer?.isActive==true;_timer?.cancel();
    if(!_sheetCanRead){_sheetPending=_sheetPending||scheduled||_busy||_submitting||_status?.phase==GeometryCanaryPhase.drawing;return;}
    if(!mounted)return;
    if(_heldImage case final bytes?){_heldImage=null;_sheetPending=false;setState(()=>_image=bytes);return;}
    if((_sheetPending||scheduled)&&!_busy&&!_submitting){_sheetPending=false;unawaited(_read());}
  }
  bool get _sameAccount =>
      mounted && context.read<AccountCubit>().state.session == widget.session;
  bool get _canStart =>
      _sameAccount &&
      _sheetCanRead &&
      !widget.blocked &&
      !_busy &&
      !_submitting &&
      !_sent &&
      !_uncertain &&
      _status?.canStart == true;
  @override
  void initState() {
    super.initState();
    widget.settledEntry?.addListener(_gateChanged);
    _read();
  }

  @override
  void didUpdateWidget(_OwnerGeometryCanary old) {
    super.didUpdateWidget(old);
    if(old.settledEntry!=widget.settledEntry){
      old.settledEntry?.removeListener(_gateChanged);widget.settledEntry?.addListener(_gateChanged);
      WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted)_gateChanged();});
    }
    if (old.session != widget.session) {
      _generation++;
      _timer?.cancel();
      _status = null;
      _image = null;_heldImage=null;
      _message = null;
      _busy = false;
      _submitting = false;
      _sent = false;
      _uncertain = false;
      _paused = false;
      _polls = 0;
      _read();
    }
  }

  @override
  void dispose() {
    widget.settledEntry?.removeListener(_gateChanged);
    _generation++;
    _timer?.cancel();
    super.dispose();
  }

  bool _current(int generation, String session) =>
      _sameAccount && generation == _generation && session == widget.session;
  void _schedule() {
    _timer?.cancel();
    if (_sheetCanRead && _status?.phase == GeometryCanaryPhase.drawing) {
      if (++_polls <= 400)
        _timer = Timer(const Duration(seconds: 3), _read);
      else if (mounted)
        setState(() => _paused = true);
    }
  }

  Future<void> _read({bool manual = false}) async {
    if (!_sameAccount || _busy || _submitting) return;
    if(!_sheetCanRead){_sheetPending=true;return;}
    final generation = ++_generation, session = widget.session;
    if (manual) {
      _polls = 0;
      _paused = false;
    }
    setState(() => _busy = true);
    try {
      final status = await _repo.status(session);
      if (!_current(generation, session)) return;
      if(!_sheetCanRead){_sheetPending=true;return;}
      _sheetPending=false;
      setState(() {
        _status = status;
        if (!_sent || status?.phase != GeometryCanaryPhase.absent)
          _message = null;
        if (status == null) {
          _image = null;
          _sent = false;
          _uncertain = false;
        } else if (status.phase == GeometryCanaryPhase.drawing ||
            status.phase == GeometryCanaryPhase.ready) {
          _sent = true;
          _uncertain = false;
        }
      });
      if (status?.phase == GeometryCanaryPhase.ready && _image == null) {
        final result = await _repo.image(session);
        if (!_current(generation, session)) return;
        if(!_sheetCanRead){_heldImage=result;_sheetPending=true;return;}
        _sheetPending=false;
        setState(() {
          _image = result;
          if (result == null) _message = 'Рисунок сохранён, но не загрузился.';
        });
      }
    } catch (_) {
      if (_current(generation, session) && !_sheetCanRead)_sheetPending=true;
      else if (_current(generation, session))
        setState(() {
          if (_status != null) _message = 'Не удалось проверить состояние. Повторный запуск не выполняется.';
        });
    } finally {
      if (_current(generation, session)) {
        setState(() => _busy = false);
        _schedule();
      }
    }
  }

  Future<void> _start() async {
    if (!_canStart) return;
    final generation = ++_generation, session = widget.session;
    _timer?.cancel();
    setState(() {
      _submitting = true;
      _message = null;
      _polls = 0;
      _paused = false;
    });
    try {
      final fresh = await _repo.status(session);
      if (!_current(generation, session)) return;
      if(!_sheetCanRead){_sheetPending=true;return;}
      setState(() => _status = fresh);
      if (fresh?.canStart != true || widget.blocked) {
        _message = 'Доступ или резерв изменился. Новый рисунок не запущен.';
        return;
      }
      _sent = true; // Set before the only POST, never retry automatically.
      final code = await _repo.start(session);
      if (!_current(generation, session)) return;
      if (code == 401 || code == 403) {
        setState(() => _status = null);
      } else if (code == 429) {
        _message = 'Резерв или лимит недоступен. Новый запрос не повторяется.';
      } else if (code != 200 && code != 202) {
        _uncertain = code >= 500;
        _message = _uncertain
            ? 'Запуск не подтверждён. Проверьте состояние.'
            : 'Сервер не разрешил контрольный рисунок.';
      }
    } catch (_) {
      if (_current(generation, session))
        setState(() {
          _uncertain = _sent;
          _message = 'Не удалось подтвердить запуск. Проверьте состояние.';
        });
    } finally {
      if (_current(generation, session)) {
        setState(() => _submitting = false);
        // Confirmation and all later checks are GETs, even after timeout.
        if (_sent && _status != null) await _read();
      }
    }
  }

  String? _notice(GeometryCanaryStatus status) => switch (status.reason) {
    'night_budget' => 'Недостаточно свободного резерва.',
    'night_deadline' ||
    'deadline_too_close' ||
    'canary_deadline' => 'До завершения пилота недостаточно времени.',
    'night_busy' => 'Выполняется другая операция пилота.',
    'night_already_reserved' ||
    'geometry_canary_already_used' ||
    'canary_already_reserved' => 'Контрольная попытка уже использована.',
    'photo_display_only' ||
    'photo_ineligible' ||
    'photo_unavailable' ||
    'photo_not_verified' ||
    'canary_photo_unavailable' => 'Точное разрешённое фото не подтверждено.',
    'night_stopped' => 'Пилот остановлен: контрольная генерация недоступна.',
    'night_disabled' ||
    'geometry_canary_disabled' ||
    'canary_disabled' => 'Контрольный режим выключен.',
    _ => null,
  };
  Widget _caption(BuildContext context, {bool viewer = false}) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Контрольная Бета · примерный вид, не фото',
          textAlign: TextAlign.center,
        ),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton(
              onPressed: () =>
                  launchUrl(Uri.parse(GeometryCanaryRepository.sourcePage)),
              style: viewer
                  ? TextButton.styleFrom(foregroundColor: Colors.white)
                  : null,
              child: const Text('Источник: Supanut Arunoprayote'),
            ),
            TextButton(
              onPressed: () => launchUrl(
                Uri.parse('https://creativecommons.org/licenses/by/4.0/'),
              ),
              style: viewer
                  ? TextButton.styleFrom(foregroundColor: Colors.white)
                  : null,
              child: const Text('CC BY 4.0'),
            ),
          ],
        ),
        Text(
          viewer || _status?.phase == GeometryCanaryPhase.ready
              ? 'Изменённый ИИ рисунок по лицензированному фото'
              : 'Контрольный рисунок строится только по этому лицензированному фото.',
          textAlign: TextAlign.center,
        ),
      ],
    );
    return viewer
        ? Material(
            color: Colors.black87,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: DefaultTextStyle(
                style: const TextStyle(color: Colors.white, fontSize: 14),
                child: content,
              ),
            ),
          )
        : content;
  }

  Future<void> _showStory() async {
    if (!_sameAccount) return;
    final session = widget.session;
    final future = _repo.story(session);
    await showSteriaSheet<void>(
      context: context,
      builder: (context) => BlocListener<AccountCubit, AccountState>(
        listenWhen: (old, next) => old.session != next.session,
        listener: (context, _) => Navigator.maybePop(context),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Как нарисована Контрольная Бета',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              _caption(context),
              FutureBuilder(
                future: future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done)
                    return const Center(child: CircularProgressIndicator());
                  final story = snapshot.data;
                  if (story == null)
                    return const Text(
                      'История контрольной генерации пока недоступна.',
                    );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Фотографий в контрольном исследовании: ${story.photos}',
                      ),
                      if (story.usage case final usage?) ...[
                        const SizedBox(height: 8),
                        const Text(
                          'Отчёт провайдера (не фактические расходы)',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          'Запросы анализа: ${usage.visionCalls}; генерации: ${usage.artCalls}.',
                        ),
                        Text(
                          'Отчёты по токенам: ${usage.visionReports} из ${usage.visionCalls}.',
                        ),
                        if (usage.visionReports > 0)
                          Text(
                            'Переданы токены: вход ${usage.inputTokens}, выход ${usage.outputTokens}.',
                          )
                        else
                          const Text('Токены не переданы.'),
                      ],
                      if (story.outcome != 'ready')
                        const Text('Контрольный результат не подтверждён.'),
                      if (story.unique.isNotEmpty) Text(story.unique),
                      if (story.prompt.isNotEmpty) ...[
                        const Text(
                          'Промпт',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        SelectableText(story.prompt),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    if (status == null) return const SizedBox.shrink();
    final colors = Theme.of(context).extension<GlassColors>();
    Widget action(String text, VoidCallback tap) => colors == null
        ? OutlinedButton(onPressed: tap, child: Text(text))
        : Pressable(
            onTap: tap,
            child: GlassSurface(
              radius: 20,
              blur: false,
              minTint: .75,
              padding: const EdgeInsets.all(12),
              child: Center(
                child: Text(
                  text,
                  style: TextStyle(
                    color: colors.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          );
    final deadline = status.deadline.toLocal();
    final cutoff =
        '${deadline.day.toString().padLeft(2, '0')}.${deadline.month.toString().padLeft(2, '0')} ${deadline.hour.toString().padLeft(2, '0')}:${deadline.minute.toString().padLeft(2, '0')}';
    return Padding(
      key: const ValueKey('geometry-canary-panel'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Контрольная Бета',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const Text(
            'Эксперимент только для владельца. Обычный ИИ и ИИ Бета не меняются.',
          ),
          const Text('Резерв до 110 ₽, не фактические расходы. Одна попытка.'),
          Text('До $cutoff по местному времени'),
          if (_submitting ||
              status.phase == GeometryCanaryPhase.drawing && !_paused)
            SizedBox(
              height: 216,
              child: (_submitting || status.stage != null)
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: ConstructionSite(
                        stage: _submitting
                            ? IllustrationStage.queued
                            : status.stage!,
                        awaitingStart: _submitting,
                        bottomInset: 8,
                      ),
                    )
                  : const ResearchDesk(
                      stage: '',
                      active: true,
                      label: 'Контрольный рисунок готовится',
                    ),
            ),
          if (_image case final bytes?)
            GestureDetector(
              key: const ValueKey('geometry-canary-image'),
              behavior: HitTestBehavior.opaque,
              onTap: () => showPicture(
                context,
                image: MemoryImage(bytes),
                label: 'Контрольная Бета · примерный вид, не фото',
                caption: (context) => BlocListener<AccountCubit, AccountState>(
                  listenWhen: (old, next) => old.session != next.session,
                  listener: (context, _) => Navigator.maybePop(context),
                  child: _caption(context, viewer: true),
                ),
              ),
              child: Semantics(
                button: true,
                label: 'Открыть контрольный рисунок целиком',
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Image.memory(
                    bytes,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) =>
                        const Text('Контрольный рисунок не загрузился'),
                  ),
                ),
              ),
            ),
          _caption(context),
          if (_image != null ||
              status.phase == GeometryCanaryPhase.failed ||
              status.phase == GeometryCanaryPhase.unknown)
            action('История контрольной генерации', _showStory),
          if (_message != null) Text(_message!),
          if (status.phase == GeometryCanaryPhase.failed)
            const Text(
              'Контрольная генерация не удалась. Повторный запуск не предусмотрен.',
            ),
          if (status.phase == GeometryCanaryPhase.unknown || _uncertain)
            const Text('Исход неизвестен. Только проверка состояния.'),
          if (status.phase == GeometryCanaryPhase.absent && !status.available)
            Text(_notice(status) ?? 'Контрольный режим пока недоступен.'),
          if (_canStart)
            action('Создать Контрольную Бету · резерв 110 ₽', _start),
          if (!_submitting && !_busy)
            action(
              'Проверить состояние контрольной Беты',
              () => _read(manual: true),
            ),
        ],
      ),
    );
  }
}
