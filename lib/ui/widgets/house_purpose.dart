import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';

import 'research_desk.dart';

/// Current and original use. Initial reads and polls are free/read-only;
/// only an explicit authenticated action asks the backend to start research.
class HousePurposeView extends StatefulWidget {
  const HousePurposeView({
    super.key,
    required this.house,
    required this.style,
    required this.noteStyle,
    required this.accent,
    required this.row,
    this.canonicalRow,
  });

  final HouseData house;
  final TextStyle style;
  final TextStyle noteStyle;

  /// Colour of the links to the sources.
  final Color accent;

  /// Puts the text into a row of the page.
  final Widget Function(Widget content) row;
  final Widget Function(String field, Widget content, BuildingFact accuracy)?
  canonicalRow;

  @override
  State<HousePurposeView> createState() => _HousePurposeViewState();
}

class _HousePurposeViewState extends State<HousePurposeView> {
  static const _pause = Duration(seconds: 3);
  static const _attempts = 60;

  HousePurpose? _fetchedPurpose;
  Timer? _timer;
  int _asked = 0, _generation = 0, _readRevision = -1;
  bool _requesting = false, _submitting = false, _pollPaused = false;
  PurposeStatus? _status;
  String _attemptKey(String path) => 'purpose:$path';

  @override
  void initState() {
    super.initState();
    if (widget.house.cityId == 'spb')
      if (widget.house.purposeUrl case final path?) _ask(path);
  }

  @override
  void didUpdateWidget(HousePurposeView old) {
    super.didUpdateWidget(old);
    if (old.house.purposeUrl == widget.house.purposeUrl &&
        old.house.cityId == widget.house.cityId)
      return;
    _generation++;
    _timer?.cancel();
    _fetchedPurpose = null;
    _asked = 0;
    _readRevision = -1;
    _requesting = _submitting = _pollPaused = false;
    _status = null;
    if (widget.house.cityId == 'spb')
      if (widget.house.purposeUrl case final path?) _ask(path);
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _ask(String path, {String? explicitSession}) async {
    if (_requesting || !mounted) return;
    final generation = _generation;
    final account = context.read<AccountCubit>();
    final repository = HouseRepository();
    final readRevision = account.legacySearchRevision(_attemptKey(path));
    _requesting = true;
    if (explicitSession == null) _asked++;
    PurposeStatus status;
    HousePurpose? found;
    try {
      (status, found) = explicitSession == null
          ? await repository.purpose(path)
          : await repository.startPurpose(path, session: explicitSession);
      if (explicitSession != null &&
          mounted &&
          generation == _generation &&
          account.state.session == explicitSession &&
          const [
            PurposeStatus.signIn,
            PurposeStatus.limited,
            PurposeStatus.paused,
            PurposeStatus.intentRequired,
          ].contains(status)) {
        // Definitive refusal: no job was admitted. A later fresh GET may
        // offer a new explicit action, never an automatic retry.
        account.releaseLegacySearch(_attemptKey(path));
        if (status == PurposeStatus.signIn) await account.expired();
      }
    } catch (_) {
      // Unknown transport/response outcome never triggers a new POST.
      status = PurposeStatus.failed;
    }
    if (!mounted || generation != _generation) return;
    if (status == PurposeStatus.searching)
      account.rememberLegacySearch(_attemptKey(path));
    setState(() {
      _fetchedPurpose = found ?? _fetchedPurpose;
      _requesting = _submitting = false;
      _status = status;
      if (explicitSession == null) _readRevision = readRevision;
      _pollPaused = status == PurposeStatus.searching && _asked >= _attempts;
    });
    _timer?.cancel();
    if (status == PurposeStatus.searching && !_pollPaused) {
      _timer = Timer(_pause, () => _ask(path));
    }
  }

  void _start(String path) {
    final account = context.read<AccountCubit>();
    final session = account.state.session;
    if (_requesting || _status != PurposeStatus.absent || session == null)
      return;
    if (_readRevision != account.legacySearchRevision(_attemptKey(path))) {
      _check(path); // stale absent view can only read, not start
      return;
    }
    if (!account.claimLegacySearch(_attemptKey(path), revision: _readRevision))
      return;
    setState(() {
      _submitting = true;
      _pollPaused = false;
      _asked = 0;
    });
    _ask(path, explicitSession: session);
  }

  void _check(String path) {
    if (_requesting) return;
    _timer?.cancel();
    setState(() {
      _asked = 0;
      _pollPaused = false;
    });
    _ask(path);
  }

  Widget? _controls(BuildContext context) {
    final path = widget.house.purposeUrl;
    if (path == null || widget.house.cityId != 'spb') return null;
    final account = context.watch<AccountCubit>();
    final attempted = account.hasLegacySearchAttempt(_attemptKey(path));
    Widget button(String text, VoidCallback onPressed) => TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: widget.accent,
        minimumSize: const Size(44, 44),
      ),
      child: Text(text),
    );
    Widget note(String text) => Text(text, style: widget.noteStyle);
    if (_submitting || _status == PurposeStatus.searching)
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ResearchDesk(
            stage: '',
            label: _submitting ? 'Отправляю запрос…' : 'Ищу назначение здания',
            active: !_pollPaused,
            awaitingStart: _submitting,
          ),
          if (_pollPaused) ...[
            note('Поиск ещё выполняется или его состояние неизвестно.'),
            button('Проверить состояние', () => _check(path)),
          ],
        ],
      );
    if (_status == PurposeStatus.ready || _status == null) return null;
    if (_status == PurposeStatus.absent &&
        !attempted &&
        account.state.signedIn &&
        _readRevision == account.legacySearchRevision(_attemptKey(path)))
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          note(
            'Результата поиска пока нет. ИИ запускается только по вашему нажатию.',
          ),
          button('Найти назначение', () => _start(path)),
        ],
      );
    if ((_status == PurposeStatus.absent && !attempted ||
            _status == PurposeStatus.signIn) &&
        !account.state.signedIn)
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          note('Войдите, чтобы начать поиск назначения вручную.'),
          for (final provider in account.state.providers)
            button(
              'Войти через ${provider.title}',
              () => account.signIn(provider, house: widget.house.signInTarget),
            ),
        ],
      );
    final message = switch (_status) {
      PurposeStatus.absent =>
        attempted
            ? 'Запуск уже запрошен или не подтверждён. Повторный поиск не запускается.'
            : 'Состояние изменилось. Проверьте его перед новым поиском.',
      PurposeStatus.limited =>
        'Лимит поиска исчерпан. Повторный запрос не запускается.',
      PurposeStatus.paused =>
        'Поиск временно приостановлен. Повторные запросы не выполняются.',
      PurposeStatus.intentRequired =>
        'Сервер не подтвердил явный запуск. Обновите приложение.',
      PurposeStatus.signIn => 'Сеанс не подтверждён. Войдите снова.',
      PurposeStatus.unavailable =>
        'Поиск назначения для этого здания недоступен.',
      _ => 'Не удалось подтвердить состояние поиска. Повторный поиск не запускается.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        note(message),
        if (_status != PurposeStatus.unavailable && !_requesting)
          button('Проверить состояние', () => _check(path)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final purpose = _fetchedPurpose ?? widget.house.purpose;
    final now = purpose?.now ?? '';
    final was = purpose?.was ?? '';
    final sources = purpose?.sources ?? const <Uri>[];
    final controls = _controls(context);
    if (widget.canonicalRow case final canonicalRow?) {
      if (widget.house.hasCanonicalFacts ||
          purpose?.hasCanonicalFacts == true) {
        BuildingFact evidence(String field, String value) {
          final fact = purpose?.accuracy(field) ?? widget.house.accuracy(field);
          if (fact != null && (value.isEmpty || fact.value == value))
            return fact;
          // Compatibility with an older purpose-only endpoint. Never infer
          // verified status from its value. AI is explicitly marked by it.
          return BuildingFact(
            value: value.isEmpty ? null : value,
            confidence: purpose?.ai == true && value.isNotEmpty
                ? BuildingFactConfidence.aiFound
                : BuildingFactConfidence.unknown,
            sources: [
              for (final source in sources)
                BuildingFactSource(
                  url: source,
                  confidence: purpose?.ai == true
                      ? BuildingFactConfidence.aiFound
                      : BuildingFactConfidence.unknown,
                ),
            ],
          );
        }

        Widget text(String value) => Text(
          value.isEmpty ? 'Пока неизвестно' : value,
          style: widget.style,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            canonicalRow('purpose', text(now), evidence('purpose', now)),
            canonicalRow(
              'original_purpose',
              text(was),
              evidence('original_purpose', was),
            ),
            if (controls != null) controls,
          ],
        );
      }
    }
    final notes = [
      if (now.isNotEmpty && was.isNotEmpty) 'Изначально: ${_inside(was)}',
      if (now.isEmpty && was.isNotEmpty) 'Это первоначальное назначение',
    ];
    final title = [
      now,
      was,
      if (notes.isNotEmpty || controls != null) 'Пока неизвестно',
    ].firstWhere((text) => text.isNotEmpty, orElse: () => '');
    if (title.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.row(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: widget.style),
              for (final note in notes)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(note, style: widget.noteStyle),
                ),
              if (purpose?.ai ?? false)
                Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Собрано ИИ', style: widget.noteStyle),
                    for (final page in sources)
                      Semantics(
                        link: true,
                        child: InkWell(
                          onTap: () => launchUrl(page),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              page.host.replaceFirst('www.', ''),
                              style: widget.noteStyle.copyWith(
                                color: widget.accent,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        if (controls != null) controls,
      ],
    );
  }

  /// For the middle of a sentence.
  static String _inside(String text) =>
      text.substring(0, 1).toLowerCase() + text.substring(1);
}
