import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/map/night_pilot.dart';

import 'night_pilot_panel.dart';

import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_house_morph_route.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

import 'research_desk.dart';
import 'feature_photo_panel.dart';
import 'photo_lookup_scope.dart';
import 'osm_evidence_panel.dart';

import 'package:steriaf/ui/research/owner_research_trace_button.dart';

typedef FeatureHouseBuilder = Widget Function(
  BuildContext context,
  HouseData house,
  Widget? research,
  Widget readStatus,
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
  });
  final HouseData seed;
  final FeatureHouseBuilder builder;

  /// For a verified photo flight, keep the synchronous feed seed unchanged
  /// until the entrance is complete. An ordinary/text route loads immediately.
  final bool deferInitialLoad;
  @override
  State<FeatureHouseLoader> createState() => _FeatureHouseLoaderState();
}

class _FeatureHouseLoaderState extends State<FeatureHouseLoader> {
  late HouseData _house = widget.seed;
  FeatureDetail? _detail;
  FeatureDetail? _cardDetail;
  bool _busy = true;
  bool _autoPhotoPending = false;
  bool _photoBusy = false, _purposeBusy = false;
  bool _submitting = false;
  bool _awaitingStatus = false;
  bool _pollPaused = false;
  final _deskKey = GlobalKey();
  String? _error;
  bool _pilotLimitHit = false;
  ResearchQuota? _quota;
  NightPilotQuota? _nightQuota;
  int _quotaGeneration = 0;
  bool _quotaChecking = false;

  Future<void> _refreshQuota({ResearchQuota? supplied}) async {
    if (!mounted || widget.seed.cityId != 'samui') return;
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
      if (quota?.unlimited == true) night = await readNightPilot(session);
    } catch (_) {
      // Optional older-server endpoint; never authorizes a new paid attempt.
    }
    if (!await _stableForUpdate() ||
        !mounted ||
        request != _quotaGeneration ||
        context.read<AccountCubit>().state.session != session)
      return;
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
  @override
  void initState() {
    super.initState();
    if (!widget.deferInitialLoad) _startInitialLoad();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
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
    if (_initialLoadStarted || !mounted) return;
    if (widget.deferInitialLoad) {
      // The owner button must not resize the glass panel mid-flight.
      setState(() => _initialLoadStarted = true);
    } else {
      _initialLoadStarted = true;
    }
    final cities = context.read<CityCubit>();
    final session = context.read<AccountCubit>().state.session;
    final autoSession =
        session != null &&
            widget.seed.photo == null &&
            cities.claimAutoPhotoOpen(widget.seed.cityId, widget.seed.featureId)
        ? session
        : null;
    if (autoSession != null) setState(() => _autoPhotoPending = true);
    _load(autoPhotoSession: autoSession);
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
    _opening?.removeStatusListener(_routeStatus);
    _settled?.complete(false);
    _settled = null;
    _generation++;
    _quotaGeneration++;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({
    String? session,
    String? accuracy,
    bool night = false,
    String? autoPhotoSession,
  }) async {
    if (!mounted) return;
    final city = context.read<CityCubit>();
    if (!city.enabled ||
        city.state.id != widget.seed.cityId ||
        widget.seed.featureId == null)
      return;
    final generation = ++_generation;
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
        autoPhotoSession: autoPhotoSession,
        accuracy: accuracy,
        night: night,
        enrichment: city.enabled && city.hiddenTreasures,
      );
      if (!await _stableForUpdate() || !mounted || generation != _generation)
        return;
      city.noteCommonsPhotoGate(
        detail.photoReason,
        autoAvailable: detail.autoPhotoAvailable,
      );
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
      final photoCompleted =
          (_detail?.photoLookupRunning == true &&
              detail.photoStatus == 'ready') ||
          (_detail?.purposeLookupRunning == true &&
              detail.purposeStatus == 'ready');
      setState(() {
        _detail = detail;
        if (!statusOnly) {
          _house = detail.displayHouse(widget.seed);
          _cardDetail = detail;
        }
        _autoPhotoPending = false;
        _photoBusy = detail.photoLookupRunning;
        _purposeBusy = detail.purposeLookupRunning;
        _busy = false;
        _submitting = false;
        _awaitingStatus = false;
        _pollPaused = false;
        _error = null;
        _pilotLimitHit = false;
      });
      if (firstRead && _researching) _revealDesk(onOpen: true);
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
      if (photoCompleted) context.read<CityCubit>().notifyFeedChanged();
      if (_researching ||
          detail.photoLookupRunning ||
          detail.purposeLookupRunning) {
        if (++_polls <= 100)
          _timer = Timer(const Duration(seconds: 3), _load);
        else
          setState(() {
            _pollPaused = true;
            _error = 'Поиск ещё идёт. Проверьте состояние позже.';
          });
      }
    } on FeatureRequestFailure catch (failure) {
      if (!await _stableForUpdate() || !mounted || generation != _generation)
        return;
      if (failure.code == 401 && autoPhotoSession != null) {
        // A guest can still read the shared cached photo and facts.
        if (context.read<AccountCubit>().state.session == autoPhotoSession) {
          await context.read<AccountCubit>().expired();
        }
        if (!mounted || generation != _generation) return;
        setState(() => _autoPhotoPending = false);
        await _load();
        return;
      }
      if (failure.code == 401 && session != null)
        await context.read<AccountCubit>().expired();
      if (!mounted || generation != _generation) return;
      setState(() {
        _busy = false;
        _autoPhotoPending = false;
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
      if (!await _stableForUpdate() || !mounted || generation != _generation)
        return;
      setState(() {
        _busy = false;
        _autoPhotoPending = false;
        _submitting = false;
        _pollPaused = _researching;
        _awaitingStatus = session != null || _awaitingStatus;
        _error = _awaitingStatus
            ? 'Не удалось подтвердить запуск поиска. Проверьте состояние перед повторным запросом.'
            : 'Не удалось получить сведения. Повторите проверку.';
      });
    }
  }

  void _retry() {
    if (_busy) return;
    _polls = 0;
    setState(() {
      _busy = true;
      _error = null;
    });
    _load();
    _refreshQuota();
  }

  void _research({bool managed = false, bool night = false}) {
    if (_busy ||
        _photoBusy ||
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
      !_photoBusy &&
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
      !_photoBusy &&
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
      !_photoBusy &&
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
    final colors = Theme.of(context).extension<GlassColors>();
    final detail = _detail;
    final status = detail?.buildingStatus;
    final photoEnabled = city.state.photoSearchEnabled == true;
    final photoOnly =
        city.state.photoSearchEnabled == null &&
        detail?.photoStatus == 'not_tried' &&
        status == 'partial';
    final info = _cardDetail?.json['info'];
    final sources = _cardDetail?.sources ?? const <Map<String, dynamic>>[];
    final photo = _house.photo;
    final canResearch =
        !_busy &&
        !_photoBusy &&
        !_purposeBusy &&
        !_researching &&
        !_awaitingStatus &&
        (_error == null || _pilotLimitHit) &&
        !_unidentified &&
        detail?.siteIdentityUnresolved != true &&
        detail != null &&
        (photoOnly ||
            status == 'metadata_only' ||
            status == 'failed' ||
            (detail.researchRefreshAvailable != false &&
                ['partial', 'not_found'].contains(status)));
    Widget button(String title, VoidCallback action) {
      if (colors == null)
        return OutlinedButton(onPressed: action, child: Text(title));
      return Pressable(
        onTap: action,
        child: GlassSurface(
          radius: 22,
          blur: false,
          minTint: .75,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Center(
            child: Text(
              title,
              style: TextStyle(
                color: colors.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }

    final panel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        const Text(
          'Сведения об объекте',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (city.enabled &&
            city.hiddenTreasures &&
            widget.seed.cityId == 'samui' &&
            widget.seed.featureId != null &&
            (!widget.deferInitialLoad || _initialLoadStarted))
          OsmEvidencePanel(
            key: ValueKey('osm-${widget.seed.featureId}'),
            feature: widget.seed.featureId!,
            siteSourceId: detail?.siteSourceId,
            siteInfo: detail?.siteInfo ?? const {},
            siteStatus: detail?.siteStatus,
            siteReason: detail?.siteReason,
            siteAction:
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
        if (widget.seed.cityId == 'samui' &&
            widget.seed.featureId != null &&
            (!widget.deferInitialLoad || _initialLoadStarted))
          OwnerResearchTraceButton(
            city: widget.seed.cityId,
            feature: widget.seed.featureId!,
            title: _house.name,
          ),
        if (_quota != null &&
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
        if (_unidentified)
          Text(
            detail?.siteSourceId != null && city.hiddenTreasures
                ? 'Название самого здания не определено. Сведения о публичном объекте показаны отдельно, без архитектурных выводов.'
                : 'Объект нельзя однозначно определить по названию или адресу. Чтобы не перепутать здания, поиск сведений пока недоступен.',
          )
        else if (!_submitting &&
            !_researching &&
            !_awaitingStatus &&
            status == 'metadata_only')
          const Text('Дополнительных сведений пока нет.')
        else if (!_submitting &&
            !_researching &&
            !_awaitingStatus &&
            status == 'partial')
          Text(
            _house.hasCanonicalFacts
                ? 'Найдена часть сведений. Точность указана рядом с каждым полем.'
                : _house.hasAiFound
                ? 'Найдены сведения. Данные с пометкой ИИ требуют проверки.'
                : 'Найдены подтверждённые сведения. Остальное пока неизвестно.',
          )
        else if (!_submitting &&
            !_researching &&
            !_awaitingStatus &&
            status == 'not_found')
          const Text('Сведений пока не найдено.')
        else if (!_submitting &&
            !_researching &&
            !_awaitingStatus &&
            status == 'failed')
          const Text(
            'Поиск не завершился успешно. Можно проверить состояние повторно.',
          ),
        if (photoEnabled && detail != null)
          FeaturePhotoPanel(
            key: const ValueKey('city-photo-lookup'),
            house: _house,
            detail: detail,
            blocked: _busy || _researching || _awaitingStatus || _purposeBusy,
            pollPaused:
                detail.photoLookupRunning && (_pollPaused || _error != null),
            onBusy: (value) {
              if (_photoBusy != value) setState(() => _photoBusy = value);
            },
            onChanged: (value) {
              _timer?.cancel();
              setState(() {
                _detail = value;
                _cardDetail = value;
                _house = value.displayHouse(widget.seed);
                _photoBusy = value.photoLookupRunning;
              });
              _polls = 0;
              if (value.photoLookupRunning)
                _timer = Timer(const Duration(seconds: 3), _load);
            },
          ),
        if (city.state.purposeSearchEnabled == true && detail != null)
          FeaturePhotoPanel(
            key: const ValueKey('city-purpose-lookup'),
            purpose: true,
            house: _house,
            detail: detail,
            blocked: _busy || _researching || _awaitingStatus || _photoBusy,
            pollPaused:
                detail.purposeLookupRunning && (_pollPaused || _error != null),
            onBusy: (value) {
              if (_purposeBusy != value) setState(() => _purposeBusy = value);
            },
            onChanged: (value) {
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
        if (!photoEnabled &&
            photo == null &&
            !_busy &&
            !_researching &&
            !_awaitingStatus)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Фото с подтверждённым разрешением пока нет. Рисунок ИИ недоступен до его появления.',
            ),
          ),
        if (!_submitting &&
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
              photoOnly
                  ? 'Найти фото'
                  : status == 'partial'
                  ? 'Дополнить сведения'
                  : status == 'not_found' &&
                        detail.researchRefreshAvailable == true
                  ? 'Повторить поиск сведений'
                  : 'Найти сведения',
              () => _research(),
            )
          else ...[
            const Text('Войдите, чтобы запустить поиск сведений.'),
            for (final provider in account.state.providers)
              button(
                'Войти через ${provider.title}',
                () => account.signIn(provider, house: widget.seed.signInTarget),
              ),
          ],
        ],
        if (account.state.signedIn &&
            _quotaAvailable(city) &&
            _managedEligible) ...[
          const SizedBox(height: 10),
          const Text('Экспериментальный вариант поиска (для владельца)'),
          Text(
            'Точность: ${city.accuracy.title}. Обычный поиск остаётся без изменений.',
          ),
          button('Управляемый поиск · Бета', () => _research(managed: true)),
        ],
        if (city.hiddenTreasures &&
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
                !_photoBusy &&
                !_purposeBusy &&
                !_awaitingStatus &&
                !_quotaChecking,
            onStart: () => _research(managed: true, night: true),
            onRefresh: () => _refreshQuota(),
          ),
        if (_house.hasCanonicalFacts) ...[
          if (sources.isNotEmpty ||
              (info is Map &&
                  info.keys.any(
                    (key) => !BuildingFact.fields.contains(
                      BuildingFact.canonicalField(key.toString()),
                    ),
                  )))
            ExpansionTile(
              title: const Text('Другие источники'),
              children: [
                if (info is Map)
                  for (final entry in info.entries)
                    if (!BuildingFact.fields.contains(
                          BuildingFact.canonicalField(entry.key.toString()),
                        ) &&
                        entry.value is Map)
                      if ((entry.value as Map)['source'] case final Map source)
                        _SourceLink(source: source),
                for (final source in sources) _SourceLink(source: source),
              ],
            ),
        ] else ...[
          if (info is Map || sources.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'Источники',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ],
          if (info is Map)
            for (final entry in info.entries)
              if (entry.value is Map)
                if ((entry.value as Map)['source'] case final Map source)
                  _SourceLink(
                    source: source,
                    label: switch (entry.key) {
                      'purpose' => 'Назначение',
                      'original_purpose' => 'Первоначальное назначение',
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
          for (final source in sources) _SourceLink(source: source),
        ],
        if (_house.lat != null && _house.lon != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Координаты: ${_house.lat!.toStringAsFixed(5)}, ${_house.lon!.toStringAsFixed(5)}',
            ),
          ),
        const SizedBox(height: 12),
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
        child: PhotoLookupScope(
          enabled: city.state.autoPhotoEnabled == true && _house.photo == null,
          pending: _autoPhotoPending,
          running: _detail?.photoLookupRunning == true,
          paused: _pollPaused || _error != null,
          stage: _detail?.photoStage ?? '',
          child: Builder(
            builder: (context) {
              final reading =
                  _generation > 0 &&
                  _busy &&
                  _detail == null &&
                  PhotoLookupScope.of(context)?.showHeader != true;
              // Keep one line under the title while the seed becomes a full card.
              return widget.builder(
                context,
                _house,
                panel,
                Semantics(
                  liveRegion: reading,
                  child: Text(
                    reading ? 'Загружаю сведения…' : '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              );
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
