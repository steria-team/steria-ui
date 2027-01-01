import 'package:steriaf/api/owner_http.dart' show publicGuest, ownerActionsAllowed, accessEpoch, accessEpochIsCurrent;
import 'press_feedback.dart';
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/biography.dart';

import 'research_desk.dart';

/// Cached architect biography, or an explicit authenticated request. Merely
/// opening or returning to a page never asks an AI to write it.
class ArchitectBiography extends StatefulWidget {
  const ArchitectBiography({
    super.key,
    required this.architect,
    required this.house,
    required this.frame,
    required this.color,
    required this.secondary,
    required this.accent,
  });

  final String architect;

  /// Address of the building to open again after a sign-in.
  final String? house;

  /// Draws the pane of the design around the content.
  final Widget Function(Widget child) frame;
  final Color color;
  final Color secondary;
  final Color accent;

  @override
  State<ArchitectBiography> createState() => _ArchitectBiographyState();
}

class _ArchitectBiographyState extends State<ArchitectBiography>
    with AutomaticKeepAliveClientMixin {
  static const _pause = Duration(seconds: 3);
  static const _attempts = 80;

  Timer? _timer;
  int _asked = 0, _generation = 0, _readRevision = -1;
  BiographyStatus? _status;
  Biography? _biography;
  bool _requesting = false, _submitting = false, _pollPaused = false;
  String get _attemptKey => 'biography:${widget.architect.trim()}';

  @override
  bool get wantKeepAlive => true;
  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(ArchitectBiography old) {
    super.didUpdateWidget(old);
    if (old.architect == widget.architect) return;
    _generation++;
    _timer?.cancel();
    _status = null;
    _biography = null;
    _asked = 0;
    _readRevision = -1;
    _requesting = _submitting = _pollPaused = false;
    _ask();
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _ask({String? explicitSession}) async {
    if (_requesting || !mounted || explicitSession != null && !ownerActionsAllowed) return;
    final generation = _generation;
    final epoch=accessEpoch;
    final account = context.read<AccountCubit>();
    final readRevision = account.legacySearchRevision(_attemptKey);
    _requesting = true;
    if (explicitSession == null) _asked++;
    (BiographyStatus, Biography?) answer;
    final repository = BiographyRepository();
    try {
      answer = explicitSession == null
          ? await repository.look(widget.architect)
          : await repository.start(widget.architect, session: explicitSession);
      if (explicitSession != null &&
          mounted &&
          generation == _generation &&
          account.state.session == explicitSession &&
          const [
            BiographyStatus.signIn,
            BiographyStatus.limited,
            BiographyStatus.paused,
            BiographyStatus.intentRequired,
          ].contains(answer.$1)) {
        account.releaseLegacySearch(_attemptKey);
        if (answer.$1 == BiographyStatus.signIn) await account.expired();
      }
    } catch (_) {
      // Unknown outcomes are read-only recoverable, never resubmitted.
      answer = (BiographyStatus.failed, null);
    }
    if (!mounted || !accessEpochIsCurrent(epoch) || generation != _generation) return;
    if (publicGuest && answer.$1 != BiographyStatus.ready) answer=(BiographyStatus.absent,null);
    final (status, biography) = answer;
    if (status == BiographyStatus.writing)
      account.rememberLegacySearch(_attemptKey);
    setState(() {
      _status = status;
      if (explicitSession == null) _readRevision = readRevision;
      _biography = biography ?? _biography;
      _requesting = _submitting = false;
      _pollPaused = status == BiographyStatus.writing && _asked >= _attempts;
    });
    _timer?.cancel();
    if (status == BiographyStatus.writing && !_pollPaused)
      _timer = Timer(_pause, _ask);
  }

  void _start() {
    if (!ownerActionsAllowed) return;
    final account = context.read<AccountCubit>();
    final session = account.state.session;
    if (_requesting || _status != BiographyStatus.absent || session == null)
      return;
    if (_readRevision != account.legacySearchRevision(_attemptKey)) {
      _check(); // a stale absent view needs a new GET
      return;
    }
    if (!account.claimLegacySearch(_attemptKey, revision: _readRevision))
      return;
    setState(() {
      _submitting = true;
      _pollPaused = false;
      _asked = 0;
    });
    _ask(explicitSession: session);
  }

  void _check() {
    if (_requesting) return;
    _timer?.cancel();
    setState(() {
      _asked = 0;
      _pollPaused = false;
    });
    _ask();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final content = _content(context);
    final child = content == null
        ? const SizedBox(width: double.infinity)
        : widget.frame(content);
    // A zero-duration AnimatedSize can dirty itself during layout when the
    // real async response changes height. Reduced Motion needs no animation.
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: child,
    );
  }

  Widget? _content(BuildContext context) {
    final note = TextStyle(color: widget.secondary, fontSize: 14, height: 1.35);
    Widget waiting(String text) => Row(
      children: [
        CupertinoActivityIndicator(color: widget.color),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: note)),
      ],
    );
    final account = context.watch<AccountCubit>();
    final attempted = account.hasLegacySearchAttempt(_attemptKey);
    Widget button(String title, VoidCallback callback) => TextButton(
      onPressed: callback,
      style: TextButton.styleFrom(
        foregroundColor: widget.accent,
        minimumSize: const Size(44, 44),
      ),
      child: Text(title),
    );
    Widget noteWithCheck(String text) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: note),
        if (!_requesting) button('Проверить состояние', _check),
      ],
    );
    if (publicGuest) return _biography != null && _status == BiographyStatus.ready
        ? _Text(_biography!, widget)
        : Text('Биография пока не опубликована.', style: note);
    if (_submitting || _status == BiographyStatus.writing)
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ResearchDesk(
            stage: '',
            label: _submitting
                ? 'Отправляю запрос…'
                : 'Ищу сведения об архитекторе',
            active: !_pollPaused,
            awaitingStart: _submitting,
          ),
          if (_pollPaused)
            noteWithCheck(
              'Биография ещё готовится или её состояние неизвестно.',
            ),
        ],
      );
    return switch (_status) {
      null => waiting('Загружаем биографию'),
      BiographyStatus.writing => const SizedBox.shrink(),
      BiographyStatus.ready =>
        _biography != null
            ? _Text(_biography!, widget)
            : noteWithCheck('Биография пока недоступна.'),
      BiographyStatus.unknown when attempted => Text(
        'Биография для этого имени недоступна.',
        style: note,
      ),
      BiographyStatus.unknown => null,
      BiographyStatus.signIn => _signIn(context, note),
      BiographyStatus.absent when !attempted && !account.state.signedIn =>
        _signIn(context, note),
      BiographyStatus.absent
          when !attempted &&
              _readRevision == account.legacySearchRevision(_attemptKey) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Биографии пока нет. ИИ запускается только по вашему нажатию.',
              style: note,
            ),
            button('Найти биографию', _start),
          ],
        ),
      BiographyStatus.absent => noteWithCheck(
        attempted
            ? 'Запуск уже запрошен или не подтверждён. Повторный поиск не запускается.'
            : 'Состояние изменилось. Проверьте его перед новым поиском.',
      ),
      BiographyStatus.limited => noteWithCheck(
        'Лимит поиска исчерпан. Повторный запрос не запускается.',
      ),
      BiographyStatus.paused => noteWithCheck(
        'Поиск временно приостановлен. Повторные запросы не выполняются.',
      ),
      BiographyStatus.intentRequired => noteWithCheck(
        'Сервер не подтвердил явный запуск. Обновите приложение.',
      ),
      BiographyStatus.failed => noteWithCheck(
        'Не удалось подтвердить состояние биографии. Повторный поиск не запускается.',
      ),
    };
  }

  Widget _signIn(BuildContext context, TextStyle note) {
    final account = context.watch<AccountCubit>();
    final providers = account.state.providers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          providers.isEmpty
              ? 'Новые биографии пока недоступны'
              : 'Биографии пока нет. Войдите, чтобы начать поиск вручную. '
                    'Имя и почту мы не сохраняем.',
          style: note,
        ),
        for (final provider in providers)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: widget.accent,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 44),
                shape: const StadiumBorder(),
              ),
              onPressed: () => account.signIn(provider, house: widget.house),
              child: Text('Войти через ${provider.title}'),
            ),
          ),
      ],
    );
  }
}

class _Text extends StatelessWidget {
  const _Text(this.biography, this.look);

  final Biography biography;
  final ArchitectBiography look;

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(color: look.secondary, fontSize: 13);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          biography.fullName,
          style: TextStyle(
            color: look.color,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (biography.years.isNotEmpty)
          Text(biography.years, style: small.copyWith(fontSize: 14)),
        const SizedBox(height: 8),
        Text(
          biography.text,
          style: TextStyle(color: look.color, fontSize: 16, height: 1.4),
        ),
        const SizedBox(height: 10),
        Text('Собрано ИИ, возможны ошибки. Источники:', style: small),
        Wrap(
          spacing: 14,
          children: [
            for (final source in biography.sources)
              SteriaPressable(
                link: true, scale: 1, highlight: true,
                  onTap: () => launchUrl(source),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      source.host.replaceFirst('www.', ''),
                      style: small.copyWith(
                        color: look.accent,
                        decoration: TextDecoration.underline,
                        decorationColor: look.accent,
                      ),
                    ),
                  ),
              ),
          ],
        ),
      ],
    );
  }
}
