import 'package:steriaf/api/owner_http.dart' show publicGuest, ownerActionsAllowed, accessEpoch, accessEpochIsCurrent;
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
import 'building_search_result.dart';
import 'building_card_facts.dart';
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

typedef UnifiedResultBuilder = Widget Function(
  HouseData house, List<CardFact> facts, Set<String> filtered, Widget? history,
);

typedef UnifiedResearchBuilder = Widget Function(
  BuildContext context,
  BuildingResearchAnswer? answer,
  UnifiedResultBuilder controls,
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
  bool _legacyMediaDeferred = false;
  bool? _lastSheetSettled;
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
    _lastSheetSettled=widget.settledEntry?.value;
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
    if ((entry || explicitSession != null) && !ownerActionsAllowed) return;
    if (!mounted || _reading || _submitting && explicitSession == null && !entry ||
        widget.settledEntry?.value==false && !_initialEntryRead) return;
    final firstEntryRead = _initialEntryRead && explicitSession == null && !entry;
    _initialEntryRead = false;
    final account = context.read<AccountCubit>();
    final session = account.state.session;
    final generation = _generation;
    final epoch = accessEpoch;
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
    if (!mounted || !accessEpochIsCurrent(epoch) ||
        generation != _generation ||
        account.state.session != session)
      return;
    if (publicGuest) {
      // Public reads end here. Even stale active/auto flags cannot trigger
      // a poll, admission, quota refresh or another legacy media request.
      _timer?.cancel();
      setState(() {
        _answer = answer?.asPublicRead() ?? _answer;
        _reading = _submitting = _entering = _sawActive = _paused = false;
        _entryUnconfirmed = false;
        _error = answer == null;
      });
      return;
    }
    if (ownerActionsAllowed && answer?.status.active == true)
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
    if ((answer?.status.active == true || answer?.entryActive == true) && !_paused &&
        widget.settledEntry?.value!=false) _timer = Timer(_interval, _read);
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
    if(!mounted)return;
    final gate=widget.settledEntry?.value;
    final resumed=gate==true && _lastSheetSettled==false;
    _lastSheetSettled=gate;
    if(gate==false){_timer?.cancel();return;}
    if (publicGuest) {
      if (resumed && !_reading && _answer == null) unawaited(_read());
      return;
    }
    final answer = _answer;
    if(resumed && !_reading && !_submitting && !_paused &&
        (answer==null || answer.status.active || answer.entryActive))unawaited(_read());
    if(mounted && widget.settledEntry?.value == true && _legacyMediaDeferred){
      _legacyMediaDeferred=false;
      unawaited(_refreshLegacyMedia(_generation,context.read<AccountCubit>().state.session));
    }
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
    if (!ownerActionsAllowed || !answer.entryAvailable || answer.entryActive || answer.status.active)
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
    if (!ownerActionsAllowed || !mounted || generation != _generation ||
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
    if (!ownerActionsAllowed) return;
    if(widget.settledEntry?.value == false){ _legacyMediaDeferred=true; return; }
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
    if (!ownerActionsAllowed) return;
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
    // Same admission and recovery predicates; presentation is read-only.
    final canCheck = !_reading && !_submitting &&
        (_paused || entryWait ||
            answer?.autoImageStatus == 'photo_lookup_pending' ||
            _error || answer?.status == BuildingResearchStatus.unknown ||
            attempted && answer?.status == BuildingResearchStatus.notTried ||
            const {'quota_exhausted', 'busy', 'budget_exhausted'}.contains(answer?.reason));
    Widget controls(HouseData displayedHouse, List<CardFact> facts,
        Set<String> filtered, Widget? history) {
      final missing = SearchMissingFacts(facts, filtered);
      if (publicGuest) return BuildingSearchResult(
        key: const ValueKey('public-research-controls'), missing: missing,
        outcome: SearchOutcome(SearchResultState.idle,
          _reading ? 'Загружаю сохранённые сведения' : 'Данные из базы Steria',
          [
            if (missing.unknown.isNotEmpty) 'Новые сведения пока не опубликованы.',
            if (missing.hidden.isNotEmpty) 'Скрыто точностью: ${missing.hiddenNames}.',
          ],
          SearchResultAction.none),
        reading: _reading,
      );
      final outcome = searchOutcome(
        answer: answer, missing: missing, mode: _accuracy, now: DateTime.now(),
        active: active, error: _error, entryWait: entryWait, reading: _reading,
        signIn: signIn, signInAgain: signInAgain, canStart: canStart,
        canCheck: canCheck, attempted: attempted, hasPhoto: displayedHouse.photo != null,
        mytishchi: displayedHouse.isMytishchi,
      );
      final action = switch (outcome.action) {
        SearchResultAction.start => CardAction('Найти сведения', _start,
            key: const ValueKey('unified-research-start')),
        SearchResultAction.check => CardAction('Проверить состояние', _check,
            key: const ValueKey('unified-research-check')),
        SearchResultAction.signIn => CardSignIn(house: widget.house, showMessage: false),
        SearchResultAction.signInAgain => CardAction('Войти снова', account.expired),
        SearchResultAction.none => null,
      };
      return BuildingSearchResult(
        key: const ValueKey('unified-research-controls'),
        missing: missing, outcome: outcome, history: history, reading: _reading,
        action: outcome.checkAlso ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ?action, CardAction('Проверить состояние', _check, key: const ValueKey('unified-research-check')),
        ]) : action, scene: active ? ResearchDesk(
          key: _deskKey, algorithm: 'managed', stage: stage, label: label,
          awaitingStart: _submitting, active: !_paused && !_error,
          checkingStatus: _paused && _reading,
        ) : null,
      );
    }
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
