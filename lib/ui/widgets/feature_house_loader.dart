import 'package:steriaf/api/owner_http.dart' show publicGuest, ownerActionsAllowed, accessEpoch, accessEpochIsCurrent;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/map/night_pilot.dart';

import 'night_pilot_panel.dart';

import 'package:steriaf/ui/glass/glass_house_morph_route.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

import 'research_desk.dart';
import 'unified_building_research.dart';
import 'card_completion.dart';
import 'feature_photo_panel.dart';
import 'building_data_disclosure.dart';
import 'stored_site_info.dart';
import 'osm_evidence_panel.dart';

import 'package:steriaf/ui/research/owner_research_trace_button.dart';

/// What every city gives to the card: the building, what can still be found
/// out about it, and whether the details are being read.
typedef CityCardBuilder = Widget Function(
  BuildContext context,
  HouseData house,
  Widget completion,
  bool loading,
  Widget? history,
);

/// Wraps the ordinary house page for a city-scoped feature. Reading and
/// polling never start paid work; only the explicit signed-in research action
/// sends a POST. The page always remains usable when data is incomplete.
class FeatureHouseLoader extends StatefulWidget {
  const FeatureHouseLoader({
    super.key,
    required this.seed,
    required this.builder,
    this.deferInitialLoad = false,
    this.initialDetail,this.settledEntry,
  });
  final HouseData seed;
  final CityCardBuilder builder;

  /// For a verified photo flight, keep the synchronous feed seed unchanged
  /// until the entrance is complete. An ordinary/text route loads immediately.
  final bool deferInitialLoad;
  /// The exact result already read by the short/medium map sheet. Reuse it
  /// on first full mount; this never grants a new research/media request.
  final FeatureDetail? initialDetail;
  final ValueListenable<bool>? settledEntry;
  @override
  State<FeatureHouseLoader> createState() => _FeatureHouseLoaderState();
}

class _FeatureHouseLoaderState extends State<FeatureHouseLoader> {
  late HouseData _house = widget.seed;
  FeatureDetail? _detail;
  FeatureDetail? _cardDetail;
  bool _busy = true;
  bool _purposeBusy = false;
  bool _submitting = false;
  bool _awaitingStatus = false;
  bool _pollPaused = false;
  final _deskKey = GlobalKey();
  final _historyKey = GlobalKey();
  String? _error;
  bool _pilotLimitHit = false;
  ResearchQuota? _quota;
  NightPilotQuota? _nightQuota;
  int _quotaGeneration = 0;
  bool _quotaChecking = false;

  Future<void> _refreshQuota({ResearchQuota? supplied}) async {
    if (!ownerActionsAllowed) return;
    if (!mounted || widget.seed.cityId != 'samui') return;
    if(!_sheetCanRead){_sheetQuotaPending=true;return;}
    final request = ++_quotaGeneration;
    final session = context.read<AccountCubit>().state.session;
    if (session == null) {
      setState(() {
        _quota = null;
        _nightQuota = null;
        _quotaChecking = false;
      });
      return;
    }
    setState(() => _quotaChecking = true);
    ResearchQuota? quota = supplied;
    NightPilotQuota? night;
    try {
      quota ??= await CityFeatureRepository().researchQuota(session);
      if (quota?.unlimited == true && _sheetCanRead) night = await readNightPilot(session);
    } catch (_) {
      // Optional older-server endpoint; never authorizes a new paid attempt.
    }
    if (!await _stableForUpdate() ||
        !mounted ||
        request != _quotaGeneration ||
        context.read<AccountCubit>().state.session != session)
      return;
    if(!_sheetCanRead){_sheetQuotaPending=true;_quotaChecking=false;return;}
    _sheetQuotaPending=false;
    setState(() {
      _quota = quota;
      _nightQuota = night;
      _quotaChecking = false;
    });
  }

  int _generation = 0, _polls = 0;
  Timer? _timer;
  Animation<double>? _opening;
  Completer<bool>? _settled;
  bool _initialLoadStarted = false;
  bool _arrivalBound = false;
  bool get _siteVisible =>
      context.read<CityCubit>().hiddenTreasures &&
      context.read<CityCubit>().enabled;
  bool get _researching =>
      (_siteVisible ? _detail?.status : _detail?.buildingStatus) ==
      'researching';
  bool get _unidentified =>
      _detail?.buildingReason == 'unidentified_building' ||
      _detail?.buildingReason == 'ambiguous_building' ||
      (_detail?.buildingStatus == null && _detail?.researchScope == 'site');
  bool _sheetInFlight=false,_sheetRefreshPending=false,_sheetQuotaPending=false;
  bool get _sheetCanRead=>widget.settledEntry?.value!=false;
  void _gateChanged(){
    if(!mounted)return;
    final scheduled=_timer?.isActive==true;
    _timer?.cancel();
    if(!_sheetCanRead){
      _sheetRefreshPending=_sheetRefreshPending||scheduled||_sheetInFlight||_researching || _purposeBusy || _submitting || _awaitingStatus;
      if(_submitting)_awaitingStatus=true;
      return;
    }
    if(!_initialLoadStarted){_startInitialLoad();return;}
    _sheetRefreshPending=_sheetRefreshPending||scheduled;
    if(_sheetRefreshPending&&!_sheetInFlight){_sheetRefreshPending=false;unawaited(_load());}
    if(_sheetQuotaPending&&!_quotaChecking){_sheetQuotaPending=false;unawaited(_refreshQuota());}
  }
  bool _acceptSheetRead(){
    if(!_sheetCanRead){_sheetRefreshPending=true;return false;}
    _sheetRefreshPending=false;return true;
  }
  void _finishSheetRead(){
    if(widget.settledEntry==null)return;
    _sheetInFlight=false;
    if(mounted&&_sheetCanRead&&_sheetRefreshPending){_sheetRefreshPending=false;unawaited(_load());}
  }
  @override void didUpdateWidget(covariant FeatureHouseLoader oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.settledEntry!=widget.settledEntry){
      oldWidget.settledEntry?.removeListener(_gateChanged);
      widget.settledEntry?.addListener(_gateChanged);
      WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)_gateChanged();});
    }
  }
  @override
  void initState() {
    super.initState();
    widget.settledEntry?.addListener(_gateChanged);
    if (!widget.deferInitialLoad) _startInitialLoad();
  }

  int _unifiedMediaRevision = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final revision = UnifiedResearchScope.of(context)?.mediaRevision ?? 0;
    if (revision > _unifiedMediaRevision) {
      _unifiedMediaRevision = revision;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Refresh exact feature status and already-published media only.
        if (mounted) _load();
      });
    }
    if (!widget.deferInitialLoad) return;
    final route = ModalRoute.of(context);
    final animation = route?.animation;
    if (_opening != animation) {
      _opening?.removeStatusListener(_routeStatus);
      _opening = animation;
      animation?.addStatusListener(_routeStatus);
    }
    if (!_arrivalBound && route is GlassHouseMorphRoute) {
      _arrivalBound = true;
      route.arrival.then((arrived) {
        if (arrived && mounted) _startInitialLoad();
      });
    } else if (!_arrivalBound && route != null) {
      // The flag is only passed by a morph route, but keep an ordinary route
      // usable if embedded without one.
      _arrivalBound = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _startInitialLoad();
      });
    }
  }

  void _routeStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _settled?.complete(true);
      _settled = null;
    } else if (status == AnimationStatus.dismissed) {
      _settled?.complete(false);
      _settled = null;
    }
  }

  void _startInitialLoad() {
    if (_initialLoadStarted || !mounted || !_sheetCanRead) return;
    if (widget.deferInitialLoad) {
      // The owner button must not resize the glass panel mid-flight.
      setState(() => _initialLoadStarted = true);
    } else {
      _initialLoadStarted = true;
    }
    // Ordinary cards never authorize photo lookup, even on stale servers.
    final cached = widget.initialDetail;
    final city = context.read<CityCubit>();
    if (cached != null && city.enabled && city.state.id == widget.seed.cityId &&
        cached.json['city'] == widget.seed.cityId && cached.json['id'] == widget.seed.featureId) {
      _acceptDetail(cached);
    } else {
      _load();
    }
    _refreshQuota();
  }

  /// A slow GET may finish while the user is already swiping back. Defer
  /// committing its new image/facts until the swipe settles; discard on pop.
  Future<bool> _stableForUpdate() {
    final status = _opening?.status;
    if (status == null || status == AnimationStatus.completed) {
      return Future.value(true);
    }
    if (status == AnimationStatus.dismissed) return Future.value(false);
    return (_settled ??= Completer<bool>()).future;
  }

  @override
  void dispose() {
    widget.settledEntry?.removeListener(_gateChanged);
    _opening?.removeStatusListener(_routeStatus);
    _settled?.complete(false);
    _settled = null;
    _generation++;
    _quotaGeneration++;
    _timer?.cancel();
    super.dispose();
  }


  void _acceptDetail(FeatureDetail detail, {String? session}) {
    if (publicGuest) detail=detail.asPublicRead();
    final firstRead = _detail == null;
    // Status-only responses contain no replacement for the visible card.
    final facts = detail.json['info'];
    final statusOnly =
        detail.status == 'researching' &&
        detail.json['house'] == null &&
        (facts == null || facts is Map && facts.isEmpty) &&
        detail.sources.isEmpty &&
        detail.name.isEmpty &&
        detail.address.isEmpty &&
        detail.json['lat'] == null &&
        detail.json['lon'] == null;
    final completed = _researching || session != null;
    final purposeCompleted =
        (_detail?.purposeLookupRunning == true &&
            detail.purposeStatus == 'ready');
    setState(() {
      _detail = detail;
      if (!statusOnly) {
        _house = detail.displayHouse(widget.seed);
        _cardDetail = detail;
      }
      _purposeBusy = detail.purposeLookupRunning;
      _busy = false;
      _submitting = false;
      _awaitingStatus = false;
      _pollPaused = false;
      _error = null;
      _pilotLimitHit = false;
    });
    if (firstRead && _researching && widget.settledEntry==null) _revealDesk(onOpen: true);
    if (session != null || completed && !_researching) {
      _refreshQuota(
        supplied: context.read<AccountCubit>().state.session == session
            ? detail.quota
            : null,
      );
    }
    if (completed &&
        !_researching &&
        detail.researchScope != 'site' &&
        ['partial', 'known'].contains(detail.status)) {
      context.read<CityCubit>().notifyFeedChanged();
    }
    if (purposeCompleted) context.read<CityCubit>().notifyFeedChanged();
    if ((_researching || detail.purposeLookupRunning) && _sheetCanRead) {
      if (++_polls <= 100)
        _timer = Timer(const Duration(seconds: 3), _load);
      else
        setState(() {
          _pollPaused = true;
          _error = 'Поиск ещё идёт. Проверьте состояние позже.';
        });
    }
  }
  Future<void> _load({
    String? session,
    String? accuracy,
    bool night = false,
  }) async {
    if (!mounted || session != null && !ownerActionsAllowed) return;
    final city = context.read<CityCubit>();
    if (!city.enabled ||
        city.state.id != widget.seed.cityId ||
        widget.seed.featureId == null)
      return;
    if(!_sheetCanRead){_sheetRefreshPending=true;return;}
    if(widget.settledEntry!=null){if(_sheetInFlight)return;_sheetInFlight=true;}
    final generation = ++_generation;
    final epoch=accessEpoch;
    _timer?.cancel();
    if (session != null) {
      setState(() {
        _busy = true;
        _submitting = true;
        _pollPaused = false;
        _awaitingStatus = false;
        _error = null;
        _pilotLimitHit = false;
      });
    }
    try {
      final detail = await CityFeatureRepository().detail(
        widget.seed.cityId,
        widget.seed.featureId!,
        session: session,
        accuracy: accuracy,
        night: night,
        enrichment: city.enabled && city.hiddenTreasures,
      );
      if (!await _stableForUpdate() || !mounted || !accessEpochIsCurrent(epoch) || generation != _generation || !_acceptSheetRead())
        return;
      _acceptDetail(detail, session:session);
    } on FeatureRequestFailure catch (failure) {
      if (!await _stableForUpdate() || !mounted || !accessEpochIsCurrent(epoch) || generation != _generation || !_acceptSheetRead())
        return;
      if (failure.code == 401 && session != null)
        await context.read<AccountCubit>().expired();
      if (!mounted || !accessEpochIsCurrent(epoch) || generation != _generation) return;
      setState(() {
        _busy = false;
        _submitting = false;
        _pollPaused = _researching;
        _awaitingStatus =
            session != null &&
                failure.code >= 500 &&
                failure.reason != 'managed_retrieval_disabled' ||
            _awaitingStatus;
        _pilotLimitHit =
            failure.code == 429 &&
            [
              'managed_pilot_limit',
              'managed_pilot_already_used',
            ].contains(failure.reason);
        _error = switch (failure.code) {
          401 => 'Войдите снова, чтобы начать поиск.',
          429 => switch (failure.reason) {
            'busy' => 'Сейчас выполняются два поиска. Попробуйте позже.',
            'daily_limit' => 'Дневной лимит поиска исчерпан.',
            'managed_pilot_limit' => 'Лимит экспериментального пилота исчерпан. Обычный поиск остаётся доступным.',
            'night_budget' => 'Бюджет пилота исчерпан.',
            'night_already_reserved' =>
              'Попытка уже зарезервирована. Проверьте состояние.',
            'night_busy' => 'Выполняется другой запрос пилота.',
            'managed_pilot_already_used' => 'Этот объект уже использовал попытку пилота. Обычный поиск остаётся доступным.',
            _ => 'Поиск временно недоступен. Попробуйте позже.',
          },
          403 =>
            failure.reason == 'managed_retrieval_owner_only'
                ? 'Управляемый поиск доступен только владельцу.'
                : 'Поиск для этого объекта сейчас недоступен.',
          503
              when [
                'night_disabled',
                'night_deadline',
                'night_stopped',
              ].contains(failure.reason) =>
            'Пилот завершён или выключен.',
          503 when failure.reason == 'managed_retrieval_disabled' =>
            'Экспериментальный управляемый поиск выключен на сервере.',
          400
              when failure.reason == 'unsupported_research_accuracy' ||
                  failure.reason == 'unsupported_research_algorithm' =>
            'Сервер не поддерживает выбранный режим поиска.',
          _ => 'Не удалось получить сведения. Повторите проверку.',
        };
      });
      if (session != null && failure.code != 401) {
        _refreshQuota(
          supplied: context.read<AccountCubit>().state.session == session
              ? failure.quota
              : null,
        );
      }
    } catch (_) {
      if (!await _stableForUpdate() || !mounted || !accessEpochIsCurrent(epoch) || generation != _generation || !_acceptSheetRead())
        return;
      setState(() {
        _busy = false;
        _submitting = false;
        _pollPaused = _researching;
        _awaitingStatus = session != null || _awaitingStatus;
        _error = _awaitingStatus
            ? 'Не удалось подтвердить запуск поиска. Проверьте состояние перед повторным запросом.'
            : 'Не удалось получить сведения. Повторите проверку.';
      });
    } finally {_finishSheetRead();}
  }

  void _retry() {
    if (_busy || !_sheetCanRead) return;
    _polls = 0;
    setState(() {
      _busy = true;
      _error = null;
    });
    _load();
    _refreshQuota();
  }

  void _research({bool managed = false, bool night = false}) {
    if (!_sheetCanRead || _busy ||
        _purposeBusy ||
        _researching ||
        _awaitingStatus ||
        (!managed && _unidentified) ||
        _detail?.siteIdentityUnresolved == true ||
        _detail == null)
      return;
    final session = context.read<AccountCubit>().state.session;
    if (session == null) return;
    final city = context.read<CityCubit>();
    if (night
        ? !_canNightResearch
        : managed &&
              (!_quotaAvailable(city) ||
                  !(_managedEligible || _managedSiteEligible)))
      return;
    _polls = 0;
    _load(
      session: session,
      accuracy: managed || night ? city.accuracy.name : null,
      night: night,
    );
    _revealDesk();
  }

  // Reveal on explicit start or first read of a running job, never on polls.
  void _revealDesk({bool onOpen = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _deskKey.currentContext;
      if (!mounted || target == null || !(_submitting || _researching)) return;
      if (ModalRoute.of(target)?.isCurrent == false) return;
      Scrollable.ensureVisible(
        target,
        alignment: .35,
        duration: onOpen ? Duration.zero : GlassMotion.of(context, 220),
        curve: GlassMotion.curve,
      );
    });
  }

  bool get _canNightResearch =>
      !_busy &&
      !_purposeBusy &&
      !_researching &&
      !_awaitingStatus &&
      !_quotaChecking &&
      _error == null &&
      _detail != null &&
      _detail?.siteIdentityUnresolved != true &&
      context.read<CityCubit>().enabled &&
      context.read<CityCubit>().hiddenTreasures &&
      context.read<AccountCubit>().state.signedIn &&
      widget.seed.featureId != null &&
      _nightQuota?.canResearch(
            'samui',
            widget.seed.featureId!,
            context.read<CityCubit>().accuracy.name,
          ) ==
          true;

  bool _quotaAvailable(CityCubit city) =>
      city.enabled &&
      city.hiddenTreasures &&
      widget.seed.cityId == 'samui' &&
      _quota?.managedRetrievalAvailable == true &&
      _quota?.pilotRemaining != 0;

  bool get _managedEligible =>
      _detail?.siteIdentityUnresolved != true &&
      !_busy &&
      !_purposeBusy &&
      !_researching &&
      !_awaitingStatus &&
      _error == null &&
      _detail != null &&
      _detail!.siteSourceId == null &&
      ((!_unidentified && _detail!.buildingStatus == 'metadata_only') ||
          _detail!.managedRefreshAvailable);
  bool get _managedSiteEligible =>
      _detail?.siteIdentityUnresolved != true &&
      !_busy &&
      !_purposeBusy &&
      !_researching &&
      !_awaitingStatus &&
      _error == null &&
      _detail?.managedSiteAvailable == true &&
      _detail?.siteSourceId != null;

  @override
  Widget build(BuildContext context) {
    final city = context.watch<CityCubit>();
    final account = context.watch<AccountCubit>();
    final detail = _detail;
    final unified = UnifiedResearchScope.of(context);
    final status = detail?.buildingStatus;
    final info = _cardDetail?.json['info'];
    final sources = _cardDetail?.sources ?? const <Map<String, dynamic>>[];
    final photo = _house.photo;
    // The pre-split legacy partial endpoint offered a photo-only action.
    // Do not relabel it as text research without an explicit text capability.
    final legacyPhotoOnly = city.state.photoSearchEnabled == null &&
        detail?.photoStatus == 'not_tried' && status == 'partial' &&
        detail?.researchRefreshAvailable != true;
    final canResearch =
        unified == null &&
        !legacyPhotoOnly &&
        !_busy &&
        !_purposeBusy &&
        !_researching &&
        !_awaitingStatus &&
        (_error == null || _pilotLimitHit) &&
        !_unidentified &&
        detail?.siteIdentityUnresolved != true &&
        detail != null &&
        (status == 'metadata_only' ||
            status == 'failed' ||
            (detail.researchRefreshAvailable != false &&
                ['partial', 'not_found'].contains(status)));
    Widget button(String title, VoidCallback action) =>
        CardAction(title, action);
    final purposeSearch =
        (unified == null || _purposeBusy) &&
        city.state.purposeSearchEnabled == true &&
        detail != null;
    final offers =
        canResearch ||
        _submitting ||
        _researching ||
        _awaitingStatus ||
        _error != null ||
        _unidentified ||
        ['not_found', 'failed'].contains(status) ||
        purposeSearch &&
            FeaturePurposePanel.offers(detail);

    final showOsm =
        city.enabled &&
        city.hiddenTreasures &&
        widget.seed.cityId == 'samui' &&
        widget.seed.featureId != null &&
        (!widget.deferInitialLoad || _initialLoadStarted);
    // Existing first-read timing and authorization; preserve state during reparent.
    final history = widget.seed.cityId == 'samui' &&
            widget.seed.featureId != null &&
            (!widget.deferInitialLoad || _initialLoadStarted)
        ? OwnerResearchTraceButton(
            key: _historyKey, city: widget.seed.cityId,
            feature: widget.seed.featureId!, title: _house.name)
        : null;
    final storedChildren = <Widget>[
        if(publicGuest && detail != null && city.accuracy != ResearchAccuracy.strict)
          StoredSiteInfo(info:detail.siteInfo,
            scope:detail.json['site_scope']=='organization'?'organization':'site'),
        BuildingDataDisclosure(
          children: [
            if (city.accuracy != ResearchAccuracy.strict && info is Map)
              for (final entry in info.entries)
                if (!_house.hasCanonicalFacts ||
                    !BuildingFact.fields.contains(
                      BuildingFact.canonicalField(entry.key.toString()),
                    ))
                  if (entry.value is Map)
                    if ((entry.value as Map)['source'] case final Map source)
                      _SourceLink(
                        source: source,
                        label: _house.hasCanonicalFacts
                            ? null
                            : switch (entry.key) {
                                'purpose' => 'Назначение',
                                'original_purpose' =>
                                  'Первоначальное назначение',
                                'year' ||
                                'years' ||
                                'construction_year' => 'Год постройки',
                                'name' => 'Название',
                                'address' => 'Адрес',
                                'architect' => 'Архитектор',
                                'style' => 'Стиль',
                                _ => 'Сведения',
                              },
                      ),
            if (city.accuracy != ResearchAccuracy.strict)
              for (final source in sources) _SourceLink(source: source),
            if (_house.lat != null && _house.lon != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Координаты: ${_house.lat!.toStringAsFixed(5)}, ${_house.lon!.toStringAsFixed(5)}',
                ),
              ),
          ],
        ),
    ];
    final panel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showOsm && city.accuracy != ResearchAccuracy.strict)
          OsmEvidencePanel(
            key: ValueKey('osm-${widget.seed.featureId}'),
            siteSourceId: detail?.siteSourceId,
            siteInfo: detail?.siteInfo ?? const {},
            siteStatus: detail?.siteStatus,
            siteReason: detail?.siteReason,
            siteAction:
                unified == null &&
                    account.state.signedIn &&
                    _quotaAvailable(city) &&
                    _managedSiteEligible
                ? button(
                    'Исследовать объект в здании · Бета',
                    () => _research(managed: true),
                  )
                : null,
            accuracyLabel: city.accuracy.title,
          ),
        if (offers && unified == null) const CardCompletionTitle(),
        if (unified == null && history != null) history,
        if (unified == null &&
            _quota != null &&
            widget.seed.cityId == 'samui' &&
            account.state.signedIn &&
            (!widget.deferInitialLoad || _initialLoadStarted))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: _ResearchQuotaStatus(
              quota: _quota,
              checking: _quotaChecking,
              showManaged: city.enabled && city.hiddenTreasures,
              showBusy:
                  _error != 'Сейчас выполняются два поиска. Попробуйте позже.',
              refresh: () => _refreshQuota(),
            ),
          ),
        if (_submitting || _researching || _awaitingStatus)
          ResearchDesk(
            key: _deskKey,
            awaitingStart: _submitting || _awaitingStatus,
            checkingStatus: _busy && _pollPaused,
            stage: _submitting || _awaitingStatus
                ? ''
                : (_siteVisible ? detail?.stage : detail?.buildingStage) ?? '',
            algorithm: _siteVisible || detail?.researchScope != 'site'
                ? detail?.researchAlgorithm
                : null,
            label: _submitting
                ? 'Отправляю запрос…'
                : _awaitingStatus
                ? (_busy ? 'Проверяю запуск…' : 'Запуск не подтверждён')
                : _pollPaused
                ? ResearchDesk.stageLabel(
                        _siteVisible ? detail?.stage : detail?.buildingStage,
                      ) ??
                      'Поиск ещё идёт'
                : null,
            active: !_pollPaused && (!_awaitingStatus || _busy),
          )
        else if (_busy && detail != null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: LinearProgressIndicator(),
          ),
        if (_error != null) ...[
          Text(_error!),
          button('Проверить состояние', _retry),
        ],
        if (unified == null && _unidentified)
          Text(
            detail?.siteSourceId != null && city.hiddenTreasures
                ? 'Название самого здания не определено. Сведения о публичном объекте показаны отдельно, без архитектурных выводов.'
                : 'Объект нельзя однозначно определить по названию или адресу. Чтобы не перепутать здания, поиск сведений пока недоступен.',
          )
        else if (unified == null &&
            !_submitting &&
            !_researching &&
            !_awaitingStatus &&
            status == 'not_found')
          const Text('Сведений пока не найдено.')
        else if (unified == null &&
            !_submitting &&
            !_researching &&
            !_awaitingStatus &&
            status == 'failed')
          const Text(
            'Поиск не завершился успешно. Можно проверить состояние повторно.',
          ),
        if (purposeSearch)
          FeaturePurposePanel(
            settledEntry:widget.settledEntry,
            key: const ValueKey('city-purpose-lookup'),
            house: _house,
            detail: detail,
            blocked:
                _busy ||
                _researching ||
                _awaitingStatus ||
                unified != null,
            pollPaused:
                detail.purposeLookupRunning && (_pollPaused || _error != null),
            onBusy: (value) {
              if (_purposeBusy != value) setState(() => _purposeBusy = value);
            },
            onChanged: (value) {
              if(!_sheetCanRead){_sheetRefreshPending=true;return;}
              _timer?.cancel();
              setState(() {
                _detail = value;
                _cardDetail = value;
                _house = value.displayHouse(widget.seed);
                _purposeBusy = value.purposeLookupRunning;
              });
              _polls = 0;
              if (value.purposeLookupRunning)
                _timer = Timer(const Duration(seconds: 3), _load);
            },
          ),
        if (photo == null &&
            !_busy &&
            !_researching &&
            !_awaitingStatus)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Фото с подтверждённым разрешением пока нет. Фото добавляет администратор.',
            ),
          ),
        if (unified == null &&
            !_submitting &&
            detail?.researchAlgorithm == 'managed' &&
            city.hiddenTreasures) ...[
          if (detail?.researchScope == 'site')
            const Text(
              'Область исследования: публичный объект внутри здания, не здание целиком',
            ),
          Text(
            _researching
                ? 'Текущий режим: управляемый поиск (бета)'
                : 'Последний режим: управляемый поиск (бета)',
          ),
          if (ResearchAccuracy.values.asNameMap()[detail?.researchAccuracy]
              case final ResearchAccuracy mode)
            Text('Точность: ${mode.title}'),
        ],
        if (detail?.siteIdentityUnresolved == true)
          const Text(
            'Название места на карте требует уточнения. Новый поиск по нему недоступен.',
          ),
        if (canResearch) ...[
          const SizedBox(height: 10),
          if (account.state.signedIn)
            button(
              status == 'partial'
                  ? 'Дополнить сведения'
                  : status == 'not_found' &&
                        detail.researchRefreshAvailable == true
                  ? 'Повторить поиск сведений'
                  : 'Найти сведения',
              () => _research(),
            ),
        ],
        if (unified?.signInShown != true &&
            (canResearch ||
                purposeSearch && detail.purposeSearchAvailable))
          CardSignIn(house: widget.seed),
        if (unified == null &&
            account.state.signedIn &&
            _quotaAvailable(city) &&
            _managedEligible) ...[
          const SizedBox(height: 10),
          const Text('Экспериментальный вариант поиска (для владельца)'),
          Text(
            'Точность: ${city.accuracy.title}. Обычный поиск остаётся без изменений.',
          ),
          button('Управляемый поиск · Бета', () => _research(managed: true)),
        ],
        if (unified == null &&
            city.hiddenTreasures &&
            account.state.signedIn &&
            _nightQuota != null &&
            widget.seed.featureId != null)
          NightPilotPanel(
            quota: _nightQuota!,
            city: 'samui',
            feature: widget.seed.featureId!,
            allowed: _canNightResearch,
            batchAllowed:
                !_busy &&
                !_researching &&
                !_purposeBusy &&
                !_awaitingStatus &&
                !_quotaChecking,
            onStart: () => _research(managed: true, night: true),
            onRefresh: () => _refreshQuota(),
          ),
        ...storedChildren,
      ],
    );
    return BlocListener<AccountCubit, AccountState>(
      listenWhen: (old, next) => old.session != next.session,
      listener: (_, _) {
        _quotaGeneration++;
        setState(() {
          _quota = null;
          _nightQuota = null;
          _quotaChecking = false;
        });
        if (_initialLoadStarted) _refreshQuota();
      },
      child: BlocListener<CityCubit, City>(
        listener: (context, city) {
          if (!context.read<CityCubit>().enabled ||
              city.id != widget.seed.cityId) {
            _generation++;
            _timer?.cancel();
            if (ModalRoute.of(context)?.isCurrent == true)
              Navigator.maybePop(context);
          }
        },
        child: OsmEvidenceScope(
            settledEntry:widget.settledEntry,feature: showOsm ? widget.seed.featureId : null,
            child: Builder(
              builder: (context) {
                final reading =
                    _generation > 0 &&
                    _busy &&
                    _detail == null;
                return widget.builder(context, _house, publicGuest ? Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:storedChildren) : panel, reading, publicGuest || unified == null ? null : history);
              },
            ),
        ),
      ),
    );
  }
}

class _ResearchQuotaStatus extends StatelessWidget {
  const _ResearchQuotaStatus({
    required this.quota,
    required this.checking,
    required this.showBusy,
    required this.showManaged,
    required this.refresh,
  });
  final ResearchQuota? quota;
  final bool checking, showBusy, showManaged;
  final VoidCallback refresh;

  String _reset(DateTime date) {
    final local = date.toLocal();
    String two(int i) => i.toString().padLeft(2, '0');
    return '${two(local.day)}.${two(local.month)} в ${two(local.hour)}:${two(local.minute)} (местное время)';
  }

  @override
  Widget build(BuildContext context) {
    final value = quota;
    if (value == null) {
      // Graceful fallback for old backends: don't invent a limit or show an
      // error in an otherwise usable card. Manual refresh is read-only.
      return const SizedBox.shrink();
    }
    final colors = Theme.of(context).extension<GlassColors>();
    final text =
        colors?.secondaryLabel ??
        Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      key: const ValueKey('research-quota-status'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!value.enabled)
          Text(
            'Поиск сведений временно отключён.',
            style: TextStyle(color: text),
          )
        else if (value.unlimited)
          Text(
            showManaged && value.pilotRemaining != null
                ? 'Дневной лимит обычного поиска для администратора не установлен'
                : 'Лимит поиска для администратора не установлен',
            style: TextStyle(color: text),
          )
        else ...[
          Text(
            'Осталось сегодня: ${value.personalRemaining}',
            style: TextStyle(color: text),
          ),
          Text(
            'Общий остаток: ${value.globalRemaining}',
            style: TextStyle(color: text),
          ),
          Text(
            'Обновление лимита: ${_reset(value.resetAt)}',
            style: TextStyle(color: text),
          ),
        ],

        // This is the active managed-search admission count, not the
        // completed night ledger. Keep it next to the action it governs.
        if (showManaged && value.pilotRemaining != null) ...[
          Text(
            'Осталось запусков экспериментального пилота: ${value.pilotRemaining}',
            style: TextStyle(color: text),
          ),
          if (value.pilotRemaining == 0)
            Text(
              'Пилот исчерпан. Обычный поиск остаётся доступным.',
              style: TextStyle(color: text),
            ),
        ],
        if (value.busy && showBusy)
          Text(
            'Сейчас выполняются два поиска. Попробуйте позже.',
            style: TextStyle(color: text),
          ),
        if (!value.unlimited || !value.enabled || value.busy)
          TextButton(
            onPressed: checking ? null : refresh,
            child: Text(checking ? 'Проверяем лимит…' : 'Обновить лимит'),
          ),
      ],
    );
  }
}

class _SourceLink extends StatelessWidget {
  const _SourceLink({required this.source, this.label});
  final Map source;
  final String? label;
  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(source['url']?.toString() ?? '');
    if (uri == null || uri.scheme != 'https') return const SizedBox.shrink();
    final title = source['title']?.toString() ?? uri.host;
    return TextButton(
      onPressed: () => launchUrl(uri),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(label == null ? title : '$label · $title'),
      ),
    );
  }
}
