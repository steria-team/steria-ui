import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_research.dart';
import 'package:steriaf/bloc/house/building_share_target.dart';
import 'package:steriaf/bloc/house/shared_house_repository.dart';
import 'package:steriaf/bloc/house/house.dart';

import 'card_completion.dart';
import 'package:steriaf/ui/glass/glass_house_morph_route.dart';
import 'research_desk.dart';

/// Capability is declared by the city catalogue. Never fall back to a
/// second paid algorithm once the unified route is authoritative.
class UnifiedResearchScope extends InheritedWidget {
  const UnifiedResearchScope({
    super.key,
    required this.inProgress,
    required this.signInShown,
    required this.mediaRevision,
    this.automaticImageStatus,
    this.refreshedLegacy,
    required super.child,
  });
  final bool inProgress, signInShown;
  final int mediaRevision;
  final String? automaticImageStatus;
  bool get automaticImageActive => const {'entry', 'waiting_facts', 'photo_searching', 'reserved', 'running'}.contains(automaticImageStatus);
  final HouseData? refreshedLegacy;
  static UnifiedResearchScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UnifiedResearchScope>();
  @override
  bool updateShouldNotify(UnifiedResearchScope oldWidget) =>
      oldWidget.inProgress != inProgress ||
      oldWidget.signInShown != signInShown ||
      oldWidget.mediaRevision != mediaRevision ||
      oldWidget.automaticImageStatus != automaticImageStatus ||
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
    this.allowEntry = true,
    this.deferEntry = false,
    this.settledEntry,
  });
  final HouseData house;
  final BuildingResearchIdentity identity;
  final UnifiedResearchBuilder builder;
  final bool allowEntry, deferEntry;
  /// Null for page/share flows; map entry is authorized only while its exact
  /// sheet has physically settled in the full detent (never while dragging).
  final ValueListenable<bool>? settledEntry;

  @override
  State<UnifiedBuildingResearch> createState() =>
      _UnifiedBuildingResearchState();
}

class _UnifiedBuildingResearchState extends State<UnifiedBuildingResearch> {
  static const _interval = Duration(seconds: 3);
  static const _maximumPolls = 100;
  // Shared across every route and design for this app lifecycle. The server
  // is the durable authority across reloads; an ambiguous request is never
  // repeated here just because a second page reports not_tried.
  static final _entryClaims = Expando<Set<String>>('building card admission');
  bool _initialEntryRead = true, _entering = false, _entryUnconfirmed = false;
  bool _sheetEntryDecided = false;
  final _repository = const BuildingResearchRepository();
  final _deskKey = GlobalKey();
  BuildingResearchAnswer? _answer;
  HouseData? _refreshedLegacy;
  int _mediaRevision = 0;
  bool _sawActive = false;
  String? _lastFactsRevision;
  Timer? _timer;
  bool _reading = false, _submitting = false, _paused = false, _error = false;
  int _generation = 0, _polls = 0, _revision = -1;
  late ResearchAccuracy _accuracy;

  @override
  void initState() {
    super.initState();
    _accuracy = context.read<CityCubit>().accuracy;
    widget.settledEntry?.addListener(_sheetEntryChanged);
    _read();
  }

  @override
  void didUpdateWidget(covariant UnifiedBuildingResearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settledEntry != widget.settledEntry) {
      oldWidget.settledEntry?.removeListener(_sheetEntryChanged);
      widget.settledEntry?.addListener(_sheetEntryChanged);
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _sheetEntryChanged(); });
    }
  }

  @override
  void dispose() {
    widget.settledEntry?.removeListener(_sheetEntryChanged);
    _generation++;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _read({String? explicitSession, bool entry = false}) async {
    if (!mounted || _reading || _submitting && explicitSession == null && !entry) return;
    final firstEntryRead = _initialEntryRead && explicitSession == null && !entry;
    _initialEntryRead = false;
    final account = context.read<AccountCubit>();
    final session = account.state.session;
    final generation = _generation;
    final accuracy = _accuracy.name;
    final revision = account.legacySearchRevision(widget.identity.key);
    final isStart = explicitSession != null;
    if (!isStart && !entry) _polls++;
    setState(() => _reading = true);
    BuildingResearchAnswer? answer;
    try {
      answer = entry
          ? await _repository.enter(widget.identity, session: session,
              accuracy: accuracy)
          : isStart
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
        (_sawActive || isStart || entry) &&
        (answer.status == BuildingResearchStatus.known ||
            answer.status == BuildingResearchStatus.partial ||
            answer.entryFinished) &&
        !answer.entryActive && !answer.status.active &&
        (answer.found.isNotEmpty || answer.autoStatus == 'completed' || answer.imageReady);
    if (answer?.factsRevision case final revision?) {
      if (revision != _lastFactsRevision &&
          (_sawActive || isStart || entry) && answer!.found.isNotEmpty)
        context.read<CityCubit>().notifyCommittedBuildingFacts(
          widget.identity.city, widget.identity.id, revision);
      _lastFactsRevision = revision;
    }
    if (answer?.status.active == true || answer?.entryActive == true)
      _sawActive = true;
    final imageJustReserved = const {'reserved', 'running'}.contains(answer?.autoImageStatus) &&
        !const {'reserved', 'running'}.contains(_answer?.autoImageStatus);
    if (imageJustReserved) {
      _mediaRevision++;
      if (widget.identity.city == 'spb')
        unawaited(_refreshLegacyMedia(generation, session));
    }
    if (finished) {
      // A newly published source photo changes the catalogue even if no
      // textual fact revision was committed. Cached drawings do not.
      if (answer?.autoImageStatus == 'ready_photo' &&
          _answer?.autoImageStatus != 'ready_photo') {
        context.read<CityCubit>().notifyFeedChanged();
      }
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
      _entering = false;
      if (entry && answer == null) _entryUnconfirmed = true;
      if (answer?.entryActive == true || answer?.entryFinished == true ||
          answer?.entryUnknown == true) _entryUnconfirmed = false;
      _error = answer == null;
      if (!isStart) _revision = revision;
      _paused =
          answer == null && (_answer?.status.active == true || _answer?.entryActive == true) ||
          (answer?.status.active == true || answer?.entryActive == true) &&
              _polls >= _maximumPolls;
    });
    _timer?.cancel();
    if ((answer?.status.active == true || answer?.entryActive == true) && !_paused)
      _timer = Timer(_interval, _read);
    if (widget.settledEntry != null) {
      _sheetEntryChanged();
    } else if (firstEntryRead && answer != null && widget.allowEntry) {
      unawaited(_maybeEnter(answer, generation, session));
    }
  }

  // The status GET may finish before or after the sheet settles. Only their
  // conjunction can decide one automatic entry. Toggling accuracy, collapsing
  // and expanding again, or receiving a late reply cannot grant another POST.
  void _sheetEntryChanged() {
    final answer = _answer;
    if (!mounted || widget.settledEntry?.value != true || !widget.allowEntry ||
        _sheetEntryDecided || answer == null || _error || _reading || _submitting) return;
    _sheetEntryDecided = true;
    unawaited(_maybeEnter(answer, _generation, context.read<AccountCubit>().state.session));
  }

  Set<String> get _claims =>
      _entryClaims[context.read<CityCubit>()] ??= <String>{};

  bool _ownerImageEntryEligible(String? status) => const {
    'not_tried', 'photo_lookup_pending', 'photo_not_found',
    'photo_lookup_not_supported',
  }.contains(status);

  String _claimKey(BuildingResearchAnswer answer, String? session) =>
      '${widget.identity.key}:${answer.owner && session != null &&
          (answer.autoStatus == 'not_tried' || _ownerImageEntryEligible(answer.autoImageStatus)) ? 'owner' : 'free'}';

  Future<void> _maybeEnter(
    BuildingResearchAnswer answer, int generation, String? session,
  ) async {
    if (!answer.entryAvailable || answer.entryActive || answer.status.active)
      return;
    // The server advertises exact physical eligibility and whether the
    // entry is new free work or a permitted owner continuation.
    final free = answer.freeStatus == 'not_tried';
    final owner = answer.owner && session != null &&
        (answer.autoStatus == 'not_tried' || _ownerImageEntryEligible(answer.autoImageStatus));
    if (!free && !owner) return;
    final route = ModalRoute.of(context);
    if (route == null) return;
    if (widget.settledEntry != null) {
      if (widget.settledEntry!.value != true) return;
    } else if (widget.deferEntry && route is GlassHouseMorphRoute) {
      if (!await route.arrival) return;
    } else if (route.animation case final animation?) {
      if (animation.status == AnimationStatus.dismissed ||
          animation.status == AnimationStatus.reverse) return;
      if (animation.status != AnimationStatus.completed) {
        final ready = Completer<bool>();
        void settle(AnimationStatus status) {
          if (status == AnimationStatus.completed || status == AnimationStatus.dismissed ||
              status == AnimationStatus.reverse) {
            animation.removeStatusListener(settle);
            if (!ready.isCompleted) ready.complete(status == AnimationStatus.completed);
          }
        }
        animation.addStatusListener(settle);
        if (!await ready.future) return;
      }
    }
    if (!mounted || generation != _generation ||
        context.read<AccountCubit>().state.session != session ||
        ModalRoute.of(context)?.isCurrent == false ||
        !context.read<CityCubit>().enabled ||
        widget.settledEntry?.value == false ||
        _reading || _submitting || !identical(_answer, answer)) return;
    final key = _claimKey(answer, session);
    if (free && _claims.contains('${widget.identity.key}:free')) return;
    if (!_claims.add(key)) return;
    // An owner entry that also starts the free stage consumes both local
    // claims. A guest's earlier free attempt does not consume the distinct
    // server-authorized owner continuation on a later genuine card entry.
    if (free) _claims.add('${widget.identity.key}:free');
    _timer?.cancel();
    setState(() {
      _submitting = true;
      _entering = true;
      _polls = 0;
      _paused = false;
    });
    await _read(entry: true);
  }

  /// Once a job supplies facts, reread the ordinary house only to refresh
  /// server-owned drawing availability. Do not infer the right to generate
  /// from the presence of newly found text.
  Future<void> _refreshLegacyMedia(int generation, String? session) async {
    try {
      final target = BuildingShareTarget.forHouse(widget.house);
      if (target == null) return;
      final refreshed = await const SharedHouseRepository().load(target,
          openedFromShare: widget.house.openedFromShare);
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
        _answer?.entryActive == true ||
        _answer?.entryAvailable == true && widget.allowEntry ||
        _entryUnconfirmed ||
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
    _initialEntryRead = false;
    _generation++;
    _timer?.cancel();
    setState(() {
      _answer = null;
      _sawActive = false;
      _reading = _submitting = _entering = _paused = _error = false;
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
    _initialEntryRead = false;
    _generation++;
    _timer?.cancel();
    setState(() {
      _accuracy = next;
      _answer = null;
      _reading = _submitting = _entering = _paused = _error = false;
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
    'disabled' || 'unsupported_locality'
        when (_refreshedLegacy ?? widget.house).isMytishchi =>
      'Поиск сведений для Мытищ пока недоступен. Сохранённые сведения видны.',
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
    final active = _submitting || answer?.status.active == true || answer?.entryActive == true;
    final entryClaimed = answer != null && _claims.contains(_claimKey(answer, account.state.session));
    final entryWait = _entryUnconfirmed || answer?.entryUnknown == true ||
        entryClaimed && answer?.entryAvailable == true && !active;
    final signIn = !active && !entryWait && !account.state.signedIn && answer?.reason == 'auth_required' && answer?.entryAvailable != true;
    final signInAgain =
        !active && !entryWait && account.state.signedIn && answer?.reason == 'auth_required' && answer?.entryAvailable != true;
    final attempted = account.hasLegacySearchAttempt(widget.identity.key);
    final canStart =
        account.state.signedIn &&
        !attempted &&
        !entryWait &&
        !(widget.allowEntry && answer?.entryAvailable == true) &&
        !_error &&
        !_reading &&
        !active &&
        answer?.available == true &&
        answer?.reason == null &&
        answer?.status == BuildingResearchStatus.notTried;
    final actualStage = answer?.entryActive == true && answer?.entryStage?.isNotEmpty == true
        ? answer?.entryStage : answer?.stage;
    final stage = switch (actualStage) {
      'identify' => 'identification',
      'free_sources' => '',
      'searching_web' ||
      'reading_sources' ||
      'extracting' ||
      'checking_sources' ||
      'saving' => actualStage!,
      _ => '',
    };
    final label = _entering
        ? 'Проверяю открытые базы…'
        : answer?.freeStatus == 'running'
        ? 'Ищу сведения в открытых источниках'
        : answer?.autoStatus == 'reserved'
        ? 'Поиск владельца в очереди'
        : answer?.autoStatus == 'running' && answer?.status.active != true
        ? 'Поиск владельца выполняется'
        : answer?.autoImageStatus == 'waiting_facts'
        ? 'Жду сведения для иллюстрации'
        : answer?.autoImageStatus == 'photo_searching'
        ? 'Проверяю наличие подходящего фото'
        : const {'reserved', 'running'}.contains(answer?.autoImageStatus)
        ? 'Готовится иллюстрация'
        : _submitting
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
      'address': 'адрес',
      'architect': 'архитектор',
      'style': 'стиль',
      'purpose': 'текущее назначение',
      'original_purpose': 'первоначальное назначение',
    };
    final missing = [
      for (final field in answer?.missing ?? const <String>[])
        if (fieldNames.containsKey(field)) fieldNames[field]!,
    ].toSet().join(', ');
    final freeText = switch (answer?.freeStatus) {
      'not_found' => 'Открытые источники не дали новых сведений.',
      'failed' => 'Не удалось завершить бесплатную проверку.',
      // Both server fields describe the same locality block, not a second
      // failed free check. Preserve genuine storage/transport failures.
      'unavailable' when answer?.reason == 'unsupported_locality' &&
          answer?.entryReason == 'unsupported_locality' &&
          (_refreshedLegacy ?? widget.house).isMytishchi => null,
      'unavailable' => 'Бесплатная проверка сейчас недоступна.',
      'unsupported' => 'Для этого здания пока нет поддерживаемого открытого источника.',
      _ => null,
    };
    final autoText = answer?.owner == true ? switch (answer?.autoStatus) {
      'failed' => 'Автоматическая задача владельца не завершилась.',
      'unknown' => 'Результат автоматической задачи не подтверждён.',
      _ => null,
    } : null;
    final autoReason = answer?.owner == true ? switch (answer?.entryReason) {
      'budget_exhausted' || 'auto_budget_exhausted' => 'Дневной лимит автоматических задач исчерпан.',
      'budget_halted' || 'auto_budget_halted' => 'Автоматические платные задачи приостановлены.',
      _ => null,
    } : null;
    final imageText = answer?.owner == true ? switch (answer?.autoImageStatus) {
      'failed' => 'Автоматическая иллюстрация не готова.',
      'unknown' => 'Результат автоматической иллюстрации не подтверждён.',
      'photo_lookup_pending' => 'Проверка фото ещё не завершена.',
      'photo_lookup_failed' => 'Проверка фото временно недоступна.',
      'photo_not_found' => 'Подходящее фото пока не найдено.',
      'photo_lookup_not_supported' => 'Проверенный поиск фотографии пока недоступен.',
      _ => null,
    } : null;
    final showControls =
        active || entryWait || freeText != null || autoText != null || autoReason != null || imageText != null ||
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
              if (freeText != null && !active) Text(freeText),
              if (autoText != null && !active) Text(autoText),
              if (imageText != null && !active) Text(imageText),
              if (autoReason != null && !active) Text(autoReason),
              if (entryWait && !active)
                const Text('Запуск проверки не подтверждён. Можно только проверить состояние.'),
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
                  'Если открытых данных недостаточно, этот отдельный поиск может быть платным.',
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
                  (_paused || entryWait ||
                      answer?.autoImageStatus == 'photo_lookup_pending' ||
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
        automaticImageStatus: _entering && answer?.owner == true
            ? 'entry' : answer?.autoImageStatus,
        refreshedLegacy: _refreshedLegacy,
        child: Builder(
          builder: (context) => widget.builder(context, answer, controls),
        ),
      ),
      ),
    );
  }
}
