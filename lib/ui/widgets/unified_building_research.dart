import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/bloc/house/shared_house_repository.dart';
import 'package:steriaf/bloc/house/house.dart';

import 'card_completion.dart';
import 'research_desk.dart';

/// Capability is declared by the city catalogue. Never fall back to a
/// second paid algorithm once the unified route is authoritative.
class UnifiedResearchScope extends InheritedWidget {
  const UnifiedResearchScope({
    super.key,
    required this.inProgress,
    required this.signInShown,
    required this.mediaRevision,
    this.refreshedLegacy,
    required super.child,
  });
  final bool inProgress, signInShown;
  final int mediaRevision;
  final HouseData? refreshedLegacy;
  static UnifiedResearchScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UnifiedResearchScope>();
  @override
  bool updateShouldNotify(UnifiedResearchScope oldWidget) =>
      oldWidget.inProgress != inProgress ||
      oldWidget.signInShown != signInShown ||
      oldWidget.mediaRevision != mediaRevision ||
      oldWidget.refreshedLegacy != refreshedLegacy;
}

typedef UnifiedResearchBuilder = Widget Function(
  BuildContext context,
  BuildingResearchAnswer? answer,
  Widget controls,
);

class UnifiedBuildingResearch extends StatefulWidget {
  const UnifiedBuildingResearch({
    super.key,
    required this.house,
    required this.identity,
    required this.builder,
  });
  final HouseData house;
  final BuildingResearchIdentity identity;
  final UnifiedResearchBuilder builder;

  @override
  State<UnifiedBuildingResearch> createState() =>
      _UnifiedBuildingResearchState();
}

class _UnifiedBuildingResearchState extends State<UnifiedBuildingResearch> {
  static const _interval = Duration(seconds: 3);
  static const _maximumPolls = 100;
  final _repository = const BuildingResearchRepository();
  final _deskKey = GlobalKey();
  BuildingResearchAnswer? _answer;
  HouseData? _refreshedLegacy;
  int _mediaRevision = 0;
  bool _sawActive = false;
  Timer? _timer;
  bool _reading = false, _submitting = false, _paused = false, _error = false;
  int _generation = 0, _polls = 0, _revision = -1;
  late ResearchAccuracy _accuracy;

  @override
  void initState() {
    super.initState();
    _accuracy = context.read<CityCubit>().accuracy;
    _read();
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _read({String? explicitSession}) async {
    if (!mounted || _reading || _submitting && explicitSession == null) return;
    final account = context.read<AccountCubit>();
    final session = account.state.session;
    final generation = _generation;
    final accuracy = _accuracy.name;
    final revision = account.legacySearchRevision(widget.identity.key);
    final isStart = explicitSession != null;
    if (!isStart) _polls++;
    setState(() => _reading = true);
    BuildingResearchAnswer? answer;
    try {
      answer = isStart
          ? await _repository.start(widget.identity, session: explicitSession,
              accuracy: accuracy)
          : await _repository.read(widget.identity, session: session,
              accuracy: accuracy);
    } catch (_) {
      // Ambiguous admission and failures can only be recovered with GET.
    }
    if (!mounted ||
        generation != _generation ||
        account.state.session != session)
      return;
    if (answer?.status.active == true)
      account.rememberLegacySearch(widget.identity.key);
    final finished =
        answer != null &&
        (_sawActive || isStart) &&
        (answer.status == BuildingResearchStatus.known ||
            answer.status == BuildingResearchStatus.partial) &&
        answer.found.isNotEmpty;
    if (answer?.status.active == true) _sawActive = true;
    if (finished) {
      _sawActive = false;
      _mediaRevision++;
      if (widget.identity.city == 'spb')
        unawaited(_refreshLegacyMedia(generation, session));
    }

    if (isStart &&
        answer != null &&
        answer.jobId == null &&
        answer.status == BuildingResearchStatus.notTried &&
        const {
          'auth_required',
          'quota_exhausted',
          'budget_exhausted',
          'busy',
          'disabled',
          'unidentified_building',
        }.contains(answer.reason)) {
      account.releaseLegacySearch(widget.identity.key);
    }
    setState(() {
      _answer = answer ?? _answer;
      _reading = false;
      _submitting = false;
      _error = answer == null;
      if (!isStart) _revision = revision;
      _paused =
          answer == null && _answer?.status.active == true ||
          answer?.status.active == true && _polls >= _maximumPolls;
    });
    _timer?.cancel();
    if (answer?.status.active == true && !_paused)
      _timer = Timer(_interval, _read);
  }

  /// Once a job supplies facts, reread the ordinary house only to refresh
  /// server-owned drawing availability. Do not infer the right to generate
  /// from the presence of newly found text.
  Future<void> _refreshLegacyMedia(int generation, String? session) async {
    try {
      final target = widget.house.openedFromShare
          ? BuildingShareTarget.forHouse(widget.house)
          : null;
      if (widget.house.openedFromShare && target == null) return;
      final refreshed = target != null
          ? await const SharedHouseRepository().load(target)
          : await HouseRepository().search(widget.house.fullAddress);
      if (!mounted ||
          generation != _generation ||
          context.read<AccountCubit>().state.session != session ||
          BuildingResearchIdentity.of(refreshed)?.key != widget.identity.key)
        return;
      setState(() => _refreshedLegacy = refreshed);
    } catch (_) {
      // The answer itself is already durable and visible.
    }
  }

  void _start() {
    final account = context.read<AccountCubit>();
    final session = account.state.session;
    if (session == null ||
        _reading ||
        _submitting ||
        _error ||
        _answer?.available != true ||
        _answer?.reason != null ||
        _answer?.status != BuildingResearchStatus.notTried)
      return;
    if (_revision != account.legacySearchRevision(widget.identity.key)) {
      _check();
      return;
    }
    if (!account.claimLegacySearch(widget.identity.key, revision: _revision))
      return;
    _timer?.cancel();
    setState(() {
      _submitting = true;
      _polls = 0;
      _paused = false;
    });
    _read(explicitSession: session);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _deskKey.currentContext;
      if (mounted &&
          target != null &&
          ModalRoute.of(target)?.isCurrent != false)
        Scrollable.ensureVisible(
          target,
          alignment: .32,
          duration: MediaQuery.disableAnimationsOf(target)
              ? Duration.zero
              : const Duration(milliseconds: 220),
        );
    });
  }

  void _check() {
    if (_reading || _submitting) return;
    _timer?.cancel();
    setState(() {
      _polls = 0;
      _paused = false;
    });
    _read();
  }

  void _accountChanged() {
    _generation++;
    _timer?.cancel();
    setState(() {
      _answer = null;
      _sawActive = false;
      _reading = _submitting = _paused = _error = false;
      _polls = 0;
      _revision = -1;
    });
    _read();
  }

  void _modeChanged() {
    final next = context.read<CityCubit>().accuracy;
    if (_accuracy == next) return;
    // A mode selects a projection of the same durable job. Invalidate
    // old-mode reads; an already admitted or uncertain POST retains the
    // account's original attempt claim and can never be restarted here.
    _generation++;
    _timer?.cancel();
    setState(() {
      _accuracy = next;
      _answer = null;
      _reading = _submitting = _paused = _error = false;
      _polls = 0;
      _revision = -1;
    });
    _read();
  }

  String? _reason(BuildingResearchAnswer answer) => switch (answer.reason) {
    'all_known' => null,
    'unidentified_building' ||
    'ambiguous_building' ||
    'identity_changed' => 'Здание пока не определено однозначно.',
    'auth_required' => null,
    'quota_exhausted' => 'Лимит поиска на сегодня исчерпан.',
    'budget_exhausted' => 'Общий денежный лимит поиска исчерпан.',
    'busy' => 'Сейчас выполняется другой поиск.',
    'unknown_outcome' => 'Запуск не подтверждён. Можно проверить состояние.',
    'disabled' => 'Новый поиск пока недоступен. Сохранённые сведения видны.',
    'storage_unavailable' => 'Сервис поиска временно недоступен.',
    'research_failed' => null,
    null => null,
    _ => 'Новый поиск пока недоступен.',
  };

  String _formatReset(DateTime value) {
    final local = value.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.day)}.${two(local.month)} в ${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountCubit>();
    final answer = _answer;
    final active = _submitting || answer?.status.active == true;
    final signIn = !account.state.signedIn && answer?.reason == 'auth_required';
    final signInAgain =
        account.state.signedIn && answer?.reason == 'auth_required';
    final attempted = account.hasLegacySearchAttempt(widget.identity.key);
    final canStart =
        account.state.signedIn &&
        !attempted &&
        !_error &&
        !_reading &&
        !active &&
        answer?.available == true &&
        answer?.reason == null &&
        answer?.status == BuildingResearchStatus.notTried;
    final stage = switch (answer?.stage) {
      'identify' => 'identification',
      'free_sources' => '',
      'searching_web' ||
      'reading_sources' ||
      'extracting' ||
      'checking_sources' ||
      'saving' => answer!.stage,
      _ => '',
    };
    final label = _submitting
        ? 'Отправляю запрос…'
        : answer?.status == BuildingResearchStatus.queued
        ? 'Поиск в очереди'
        : answer?.stage == 'free_sources'
        ? 'Сверяю открытые базы'
        : null;
    final statusText = answer?.filtered.isNotEmpty == true &&
            answer?.found.isEmpty == true &&
            (answer?.status == BuildingResearchStatus.known ||
                answer?.status == BuildingResearchStatus.partial ||
                answer?.status == BuildingResearchStatus.notFound)
        ? 'Поиск завершён. Новые сведения скрыты выбранным режимом.'
        : switch (answer?.status) {
      BuildingResearchStatus.partial =>
        'Поиск завершён. Доступная часть сведений уже в карточке.',
      BuildingResearchStatus.notFound => 'Новых сведений пока не найдено.',
      BuildingResearchStatus.failed =>
        'Поиск не завершился. Сохранённые сведения видны.',
      BuildingResearchStatus.unknown => 'Результат пока не подтверждён.',
      _ => null,
    };
    final reason = answer == null ? null : _reason(answer);
    const fieldNames = {
      'years': 'год постройки',
      'architect': 'архитектор',
      'style': 'стиль',
      'purpose': 'текущее назначение',
      'original_purpose': 'первоначальное назначение',
    };
    final missing = [
      for (final field in answer?.missing ?? const <String>[])
        if (fieldNames.containsKey(field)) fieldNames[field]!,
    ].toSet().join(', ');
    final showControls =
        active ||
        _reading ||
        _error ||
        statusText != null ||
        reason != null ||
        signIn ||
        signInAgain ||
        canStart ||
        answer?.filtered.isNotEmpty == true ||
        attempted && answer?.status == BuildingResearchStatus.notTried;
    final controls = showControls
        ? Column(
            key: const ValueKey('unified-research-controls'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardCompletionTitle(),
              if (active)
                ResearchDesk(
                  key: _deskKey,
                  algorithm: 'managed',
                  stage: stage,
                  label: label,
                  awaitingStart: _submitting,
                  active: !_paused && !_error,
                  checkingStatus: _paused && _reading,
                )
              else if (_reading)
                const LinearProgressIndicator(
                  semanticsLabel: 'Читаю сведения…',
                ),
              if (statusText != null && !active) Text(statusText),
              if (!active &&
                  (answer?.status == BuildingResearchStatus.partial ||
                      answer?.status == BuildingResearchStatus.notFound) &&
                  missing.isNotEmpty)
                Text('Не нашлись: $missing.'),
              if (!active && answer?.filtered.isNotEmpty == true)
                const Text('Часть новых сведений скрыта выбранным режимом. '
                    'Можно посмотреть их в другом режиме без повторного поиска.'),
              if (reason != null && !active) Text(reason),
              if (_error)
                const Text(
                  'Не удалось проверить поиск. Сохранённые сведения видны.',
                ),
              if (attempted &&
                  answer?.status == BuildingResearchStatus.notTried &&
                  !active)
                const Text('Запуск уже запрошен или не подтверждён.'),
              if (signIn) CardSignIn(house: widget.house),
              if (signInAgain) ...[
                const Text('Сеанс не подтверждён.'),
                CardAction('Войти снова', account.expired),
              ],
              if (answer?.reason == 'quota_exhausted' &&
                  answer?.resetAt != null)
                Text('Лимит обновится ${_formatReset(answer!.resetAt!)}.'),

              if (canStart) ...[
                const Text(
                  'Сначала открытые базы. Если сведений не хватит, поиск может быть платным.',
                ),
                if (answer?.remaining case final remaining?
                    when answer?.owner != true)
                  Text('Осталось сегодня: $remaining'),
                if (answer?.globalRemaining case final remaining?
                    when answer?.owner != true)
                  Text('Общий лимит: $remaining'),
                CardAction(
                  'Найти сведения',
                  _start,
                  key: const ValueKey('unified-research-start'),
                ),
              ],
              if (!_reading &&
                  !_submitting &&
                  (_paused ||
                      _error ||
                      answer?.status == BuildingResearchStatus.unknown ||
                      attempted &&
                          answer?.status == BuildingResearchStatus.notTried ||
                      const {
                        'quota_exhausted',
                        'busy',
                        'budget_exhausted',
                      }.contains(answer?.reason)))
                CardAction(
                  'Проверить состояние',
                  _check,
                  key: const ValueKey('unified-research-check'),
                ),
            ],
          )
        : const SizedBox.shrink();
    return BlocListener<CityCubit, City>(
      listener: (_, _) => _modeChanged(),
      child: BlocListener<AccountCubit, AccountState>(
      listenWhen: (a, b) => a.session != b.session,
      listener: (_, _) => _accountChanged(),
      child: UnifiedResearchScope(
        inProgress: active,
        signInShown: signIn || signInAgain,
        mediaRevision: _mediaRevision,
        refreshedLegacy: _refreshedLegacy,
        child: Builder(
          builder: (context) => widget.builder(context, answer, controls),
        ),
      ),
      ),
    );
  }
}
