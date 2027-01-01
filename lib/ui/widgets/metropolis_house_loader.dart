import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/house/geometry_canary.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/map/night_pilot.dart';

import 'night_pilot_panel.dart';

import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/research_provenance.dart';

import 'card_completion.dart';
import 'unified_building_research.dart';
import 'feature_house_loader.dart' show CityCardBuilder;
import 'feature_photo_panel.dart';
import 'building_data_disclosure.dart';
import 'city_controls.dart';
import 'geometry_canary_panel.dart';
import 'moscow_research_panel.dart';

import 'package:steriaf/ui/research/owner_research_trace_button.dart';

import 'package:steriaf/ui/glass/glass_house_morph_route.dart';

import 'package:url_launcher/url_launcher.dart';

/// City-scoped detail and persistent status polling. Moscow managed search
/// requires an explicit eligible owner action; opening a card never starts it.
class MetropolisHouseLoader extends StatefulWidget {
  const MetropolisHouseLoader({
    super.key,
    required this.seed,
    required this.builder,
    this.deferInitialLoad = false,
    this.initialDetail,this.settledEntry,
  });
  final HouseData seed;
  final bool deferInitialLoad;
  final FeatureDetail? initialDetail;
  final ValueListenable<bool>? settledEntry;
  final CityCardBuilder builder;

  @override
  State<MetropolisHouseLoader> createState() => _MetropolisHouseLoaderState();
}

class _MetropolisHouseLoaderState extends State<MetropolisHouseLoader> {
  late HouseData _house = widget.seed;
  FeatureDetail? _detail;
  int _generation = 0, _polls = 0;
  Timer? _timer;
  bool _pollPaused = false;
  bool _purposeBusy = false;
  bool _loading = true, _failed = false;
  bool _initialReadStarted = false;
  bool _researchSubmitting = false, _researchUnknown = false;
  String? _researchError;
  ResearchQuota? _moscowQuota;
  NightPilotQuota? _nightQuota;
  bool _quotaChecking = false;
  int _quotaGeneration = 0;
  final _researchDesk = GlobalKey();
  final _historyKey = GlobalKey();

  bool get _moscowEnabled {
    final cities = context.read<CityCubit>();
    return cities.enabled &&
        cities.metropolises &&
        cities.state.id == 'msk' &&
        widget.seed.cityId == 'msk' &&
        cities.state.researchEnabled == true;
  }

  bool get _moscowQuotaNeeded {
    final city = context.read<CityCubit>();
    return city.enabled &&
        city.metropolises &&
        city.state.id == 'msk' &&
        widget.seed.cityId == 'msk' &&
        _moscowEnabled;
  }

  bool get _researchActive =>
      _researchSubmitting ||
      _researchUnknown ||
      _detail?.moscowResearchRunning == true;

  bool get _canResearch =>
      _moscowEnabled &&
      !_loading &&
      !_failed &&
      !_researchActive &&
      !_purposeBusy &&
      !_quotaChecking &&
      _researchError == null &&
      context.read<AccountCubit>().state.signedIn &&
      _moscowQuota?.moscowManagedRetrievalAvailable == true &&
      (_moscowQuota?.moscowPilotRemaining ?? 0) > 0 &&
      _moscowQuota?.moscowPilotReservedMilliRub != null &&
      _moscowQuota!.moscowPilotReservedMilliRub! + 3000 <= 40000 &&
      _moscowQuota?.busy == false &&
      _detail?.managedRefreshAvailable == true &&
      _detail?.researchRefreshAvailable == true;

  Future<void> _refreshMoscowQuota() async {
    if (!mounted || !_moscowQuotaNeeded) return;
    if(!_sheetCanRead){_sheetQuotaPending=true;return;}
    final session = context.read<AccountCubit>().state.session;
    final generation = ++_quotaGeneration;
    if (session == null) {
      setState(() {
        _moscowQuota = null;
        _nightQuota = null;
        _quotaChecking = false;
      });
      return;
    }
    setState(() => _quotaChecking = true);
    ResearchQuota? quota;
    NightPilotQuota? night;
    try {
      quota = await CityFeatureRepository().researchQuota(session);
      if (quota?.unlimited == true && _sheetCanRead) night = await readNightPilot(session);
    } catch (_) {}
    if (!mounted ||
        !_moscowQuotaNeeded ||
        generation != _quotaGeneration ||
        context.read<AccountCubit>().state.session != session)
      return;
    if(!_sheetCanRead){_sheetQuotaPending=true;_quotaChecking=false;return;}
    _sheetQuotaPending=false;
    setState(() {
      _moscowQuota = quota;
      _nightQuota = night;
      _quotaChecking = false;
    });
  }

  bool get _canNightResearch =>
      _moscowEnabled &&
      !_loading &&
      !_failed &&
      !_researchActive &&
      !_purposeBusy &&
      !_quotaChecking &&
      _researchError == null &&
      _detail != null &&
      context.read<AccountCubit>().state.signedIn &&
      widget.seed.featureId != null &&
      _nightQuota?.canResearch(
            'msk',
            widget.seed.featureId!,
            context.read<CityCubit>().accuracy.name,
          ) ==
          true;

  void _startMoscowResearch({bool night = false}) {
    if (!_sheetCanRead || (night ? !_canNightResearch : !_canResearch)) return;
    final session = context.read<AccountCubit>().state.session;
    if (session == null) return;
    _timer?.cancel();
    _polls = 0;
    setState(() {
      _researchSubmitting = true;
      _researchUnknown = false;
      _researchError = null;
    });
    _load(
      researchSession: session,
      nightAccuracy: night ? context.read<CityCubit>().accuracy.name : null,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_researchActive || _researchDesk.currentContext == null)
        return;
      Scrollable.ensureVisible(
        _researchDesk.currentContext!,
        alignment: .35,
        duration: GlassMotion.of(context, 220),
        curve: GlassMotion.curve,
      );
    });
  }

  void _checkMoscowResearch() {
    if(!_sheetCanRead)return;
    _polls = 0;
    setState(() {
      _researchError = null;
      _pollPaused = false;
    });
    _load(poll: true);
    _refreshMoscowQuota();
  }

  bool _sheetInFlight=false,_sheetRefreshPending=false,_sheetQuotaPending=false;
  bool get _sheetCanRead=>widget.settledEntry?.value!=false;
  void _gateChanged(){
    if(!mounted)return;
    final scheduled=_timer?.isActive==true;
    _timer?.cancel();
    if(!_sheetCanRead){
      _sheetRefreshPending=_sheetRefreshPending||scheduled||_sheetInFlight||_researchActive || _purposeBusy;
      if(_researchSubmitting)_researchUnknown=true;
      return;
    }
    if(!_initialReadStarted){_initialRead();return;}
    _sheetRefreshPending=_sheetRefreshPending||scheduled;
    if(_sheetRefreshPending&&!_sheetInFlight){_sheetRefreshPending=false;unawaited(_load());}
    if(_sheetQuotaPending&&!_quotaChecking){_sheetQuotaPending=false;unawaited(_refreshMoscowQuota());}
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
  @override void didUpdateWidget(covariant MetropolisHouseLoader oldWidget){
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
    if (!widget.deferInitialLoad) _initialRead();
  }

  bool _arrivalBound = false;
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
    if (!widget.deferInitialLoad || _arrivalBound) return;
    _arrivalBound = true;
    final route = ModalRoute.of(context);
    if (route is GlassHouseMorphRoute) {
      route.arrival.then((arrived) {
        if (arrived && mounted) _initialRead();
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _initialRead();
      });
    }
  }

  void _initialRead() {
    if (_initialReadStarted || !mounted || !_sheetCanRead) return;
    _initialReadStarted = true;
    // Only the map host may supply the exact already-read feature. Ordinary
    // page/share routes keep their former first read and authorization path.
    final cached = widget.initialDetail;
    final city = context.read<CityCubit>();
    if (cached != null && city.enabled && city.metropolises &&
        city.state.id == widget.seed.cityId && cached.json['city'] == widget.seed.cityId &&
        cached.json['id'] == widget.seed.featureId) {
      _applyDetail(cached);
    } else {
      // Ordinary cards never authorize photo lookup, even on stale servers.
      _load();
    }
    if (!_quotaChecking) _refreshMoscowQuota();
  }

  @override
  void dispose() {
    widget.settledEntry?.removeListener(_gateChanged);
    _generation++;
    _quotaGeneration++;
    _timer?.cancel();
    super.dispose();
  }

  void _applyDetail(FeatureDetail detail) {
    final moscowCompleted =
        (_researchSubmitting ||
            _researchUnknown ||
            _detail?.moscowResearchRunning == true) &&
        !detail.moscowResearchRunning;
    final ready =
        (moscowCompleted && ['known', 'partial'].contains(detail.status)) ||
        (_detail?.purposeLookupRunning == true &&
            detail.purposeStatus == 'ready');
    _timer?.cancel();
    setState(() {
      if (detail.house != null ||
          _detail == null ||
          detail.json['building_facts'] is Map) {
        _house = detail.displayHouse(_house);
      }
      _detail = detail;
      _researchSubmitting = false;
      _researchUnknown = false;
      _researchError = null;
      _purposeBusy = detail.purposeLookupRunning;
      _loading = false;
      _failed = false;
      _pollPaused = false;
      if ((detail.purposeLookupRunning ||
          detail.moscowResearchRunning) && _sheetCanRead) {
        if (++_polls <= 100)
          _timer = Timer(const Duration(seconds: 3), () => _load(poll: true));
        else
          _pollPaused = true;
      }
    });
    if (ready) context.read<CityCubit>().notifyFeedChanged();
    if (moscowCompleted ||
        (_moscowQuotaNeeded && _moscowQuota == null && !_quotaChecking))
      _refreshMoscowQuota();
  }

  Future<void> _load({
    bool poll = false,
    String? researchSession,
    String? nightAccuracy,
  }) async {
    final cities = context.read<CityCubit>();
    if (!mounted ||
        !cities.enabled ||
        !cities.metropolises ||
        cities.state.id != widget.seed.cityId ||
        widget.seed.featureId == null)
      return;
    if(!_sheetCanRead){_sheetRefreshPending=true;return;}
    if(widget.settledEntry!=null){if(_sheetInFlight)return;_sheetInFlight=true;}
    final generation = ++_generation;
    setState(() {
      if (!poll && researchSession == null) _loading = true;
      _failed = false;
    });
    try {
      final detail = await CityFeatureRepository().detail(
        widget.seed.cityId,
        widget.seed.featureId!,
        session: researchSession,
        moscowManaged: researchSession != null,
        night: nightAccuracy != null,
        accuracy: nightAccuracy,
      );
      if (!mounted ||
          generation != _generation ||
          cities.state.id != widget.seed.cityId ||
          !cities.metropolises || !_acceptSheetRead())
        return;
      _applyDetail(detail);
      if (researchSession != null && detail.moscowResearchRunning)
        _refreshMoscowQuota();
    } on FeatureRequestFailure catch (failure) {
      if (!mounted ||
          generation != _generation ||
          cities.state.id != widget.seed.cityId || !_acceptSheetRead())
        return;
      if (researchSession != null) {
        if (failure.code == 401 &&
            context.read<AccountCubit>().state.session == researchSession)
          await context.read<AccountCubit>().expired();
        if (!mounted || generation != _generation) return;
        setState(() {
          _loading = false;
          _researchSubmitting = false;
          _researchUnknown =
              failure.code >= 500 &&
              failure.reason != 'city_research_not_enabled';
          _researchError = switch (failure.reason) {
            'moscow_pilot_limit' => 'Лимит Московского пилота исчерпан.',
            'night_budget' => 'Бюджет пилота исчерпан.',
            'night_already_reserved' =>
              'Попытка уже зарезервирована. Проверьте состояние.',
            'night_busy' => 'Выполняется другой запрос пилота.',
            'night_disabled' ||
            'night_deadline' ||
            'night_stopped' => 'Пилот завершён или выключен.',
            'night_not_in_cohort' => 'Объект не входит в выборку пилота.',
            'busy' =>
              'Сейчас выполняются другие исследования. Попробуйте позже.',
            'managed_retrieval_owner_only' =>
              'Поиск доступен только владельцу.',
            'city_research_not_enabled' =>
              'Поиск сведений выключен на сервере.',
            _ =>
              failure.code == 401
                  ? 'Войдите снова для поиска.'
                  : 'Не удалось подтвердить запуск. Проверьте состояние.',
          };
        });
        _refreshMoscowQuota();
        return;
      }
      setState(() {
        _loading = false;
        _failed = true;
      });
    } catch (_) {
      if (!mounted ||
          generation != _generation ||
          cities.state.id != widget.seed.cityId || !_acceptSheetRead())
        return;
      setState(() {
        _loading = false;
        if (researchSession != null) {
          _researchSubmitting = false;
          _researchUnknown = true;
          _researchError =
              'Не удалось подтвердить запуск. Проверьте состояние.';
        } else {
          _failed = true;
        }
      });
      if (researchSession != null) _refreshMoscowQuota();
    } finally {_finishSheetRead();}
  }

  @override
  Widget build(BuildContext context) {
    final cities = context.watch<CityCubit>();
    final metro = cities.cities
        .where((c) => c.id == widget.seed.cityId)
        .firstOrNull;
    final detail = _detail;
    final colors = Theme.of(context).extension<GlassColors>();
    final muted =
        colors?.secondaryLabel ??
        Theme.of(context).colorScheme.onSurfaceVariant;
    final unified = UnifiedResearchScope.of(context);
    final purposeSearch =
        (unified == null || _purposeBusy) &&
        metro?.purposeSearchEnabled == true &&
        detail != null;
    // The pilot costs the owner money: nobody else has a use for it.
    final pilot =
        (unified == null || _researchActive) &&
        _moscowEnabled &&
        detail != null &&
        (_moscowQuota?.unlimited == true ||
            _moscowQuota?.moscowManagedRetrievalAvailable == true ||
            _researchActive ||
            _researchError != null);
    final history = detail != null && widget.seed.featureId != null &&
            (!widget.deferInitialLoad || _initialReadStarted)
        ? OwnerResearchTraceButton(
            key: _historyKey, city: widget.seed.cityId,
            feature: widget.seed.featureId!, title: _house.name)
        : null;
    final panel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (unified == null &&
            (pilot ||
                purposeSearch &&
                    FeaturePurposePanel.offers(detail)))
          const CardCompletionTitle(),
        if (purposeSearch)
          FeaturePurposePanel(
            settledEntry:widget.settledEntry,
            key: const ValueKey('city-purpose-lookup'),
            house: _house,
            detail: detail,
            blocked: _researchActive || unified != null,
            pollPaused: _pollPaused || _failed,
            onBusy: (value) {
              if (_purposeBusy != value) setState(() => _purposeBusy = value);
            },
            onChanged: (value) {
              if(!_sheetCanRead){_sheetRefreshPending=true;return;}
              _polls = 0;
              _applyDetail(value);
            },
          ),
        if (detail != null &&
            !_loading &&
            GeometryCanaryRepository.isTarget(_house))
          GeometryCanaryPanel(
            house: _house,settledEntry:widget.settledEntry,
            blocked:
                _purposeBusy ||
                _researchActive ||
                _failed,
          ),
        if (unified?.signInShown != true &&
            purposeSearch && detail.purposeSearchAvailable)
          CardSignIn(house: _house),
        if (pilot)
          MoscowResearchPanel(
            house: _house,
            detail: detail,
            quota: _moscowQuota,
            quotaChecking: _quotaChecking,
            submitting: _researchSubmitting,
            unknown: _researchUnknown,
            paused: (_pollPaused || _failed) && _researchActive,
            error: _researchError,
            eligible: unified == null && _canResearch,
            deskKey: _researchDesk,
            onStart: () => _startMoscowResearch(),
            onCheck: _checkMoscowResearch,
            onQuota: _refreshMoscowQuota,
          ),
        if (unified == null &&
            _moscowEnabled &&
            _nightQuota != null &&
            widget.seed.featureId != null)
          NightPilotPanel(
            quota: _nightQuota!,
            city: 'msk',
            feature: widget.seed.featureId!,
            allowed: _canNightResearch,
            batchAllowed:
                !_researchActive &&
                !_purposeBusy &&
                !_loading &&
                !_quotaChecking &&
                !_failed,
            onStart: () => _startMoscowResearch(night: true),
            onRefresh: _refreshMoscowQuota,
          ),
        if (unified == null && history != null) history,
        if (_failed) ...[
          const Text(
            'Не удалось загрузить сведения. Показаны только ранее доступные данные.',
          ),
          TextButton(onPressed: _load, child: const Text('Повторить проверку')),
        ],
        if (detail != null)
          _MetropolisSiteInfo(
            info: detail.siteInfo,
            scope: detail.json['site_scope'] == 'organization'
                ? 'organization'
                : 'site',
          ),
        BuildingDataDisclosure(
          children: [
            if (metro != null)
              Text(
                '${metro.coverageLabel}. Полнота базы не подтверждена.',
                key: const ValueKey('metropolis-card-coverage'),
                style: TextStyle(color: muted),
              ),
            if (!_moscowEnabled && metro?.purposeSearchEnabled != true)
              Text(
                metro?.illustrationEnabled == true
                    ? 'Поиск исторических сведений ИИ пока недоступен.'
                    : 'Поиск ИИ и создание рисунков пока недоступны.',
                style: TextStyle(color: muted),
              ),
            if (metro?.id == 'nyc') ...[
              if (metro!.snapshot case final snapshot?)
                Text(
                  'Снимок: ${snapshot.day}.${snapshot.month}.${snapshot.year}',
                ),
              const NycDataAttribution(),
            ],
            if (detail != null)
              _ImportedSourceIdentity(info: detail.json['info']),
            if (metro?.coverageNote?.isNotEmpty == true)
              Text(metro!.coverageNote!, style: TextStyle(color: muted)),
            if (detail != null)
              for (final source in detail.sources)
                if (_safeSource(source['url']) case final Uri uri)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => launchUrl(uri),
                      child: Text(
                        source['title'] is String &&
                                (source['title'] as String).isNotEmpty
                            ? source['title'] as String
                            : uri.host,
                      ),
                    ),
                  ),
            if (_house.lat != null && _house.lon != null)
              Text(
                'Координаты: ${_house.lat!.toStringAsFixed(5)}, ${_house.lon!.toStringAsFixed(5)}',
                style: TextStyle(color: muted, fontSize: 13),
              ),
          ],
        ),
      ],
    );
    return BlocListener<AccountCubit, AccountState>(
      listenWhen: (old, next) => old.session != next.session,
      listener: (_, __) {
        _quotaGeneration++;
        setState(() {
          _moscowQuota = null;
          _nightQuota = null;
          _quotaChecking = false;
        });
        _refreshMoscowQuota();
      },
      child: BlocListener<CityCubit, City>(
        listener: (context, city) {
          if (!cities.enabled ||
              !cities.metropolises ||
              city.id != widget.seed.cityId) {
            _generation++;
            _quotaGeneration++;
            _timer?.cancel();
            if (ModalRoute.of(context)?.isCurrent == true)
              Navigator.maybePop(context);
          } else if (city.id == 'msk' && !_moscowQuotaNeeded) {
            _quotaGeneration++;
            setState(() {
              _moscowQuota = null;
              _nightQuota = null;
              _quotaChecking = false;
            });
          } else if (_moscowQuotaNeeded &&
              _moscowQuota == null &&
              !_quotaChecking) {
            _refreshMoscowQuota();
          }
        },
        child: Builder(
            builder: (context) => widget.builder(
              context,
              _house,
              panel,
              _loading && detail == null,
              unified == null ? null : history,
            ),
        ),
      ),
    );
  }

  static Uri? _safeSource(Object? value) {
    final uri = value is String ? Uri.tryParse(value) : null;
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? uri
        : null;
  }
}

/// This endpoint may identify a public place inside the contour. A place's
/// identity/use is separate, never inserted into the building's HouseData.
class _MetropolisSiteInfo extends StatelessWidget {
  const _MetropolisSiteInfo({required this.info, required this.scope});
  final String scope;
  final Map<String, dynamic> info;
  @override
  Widget build(BuildContext context) {
    if (info.isEmpty) return const SizedBox.shrink();
    final facts = ResearchFact.parseMap(info);
    final rows = <Widget>[];
    for (final key in const ['name', 'purpose']) {
      final raw = info[key];
      final fact = facts[key];
      if (raw is! Map ||
          raw['value'] is! String ||
          fact?.sourceReported != true ||
          fact!.source == null ||
          fact.source!.scheme != 'https')
        continue;
      rows.addAll([
        const SizedBox(height: 8),
        Text(key == 'name' ? 'Название места' : 'Категория места'),
        Text(raw['value'] as String),
        ResearchProvenance(fact: fact),
      ]);
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            scope == 'organization'
                ? 'Организация в здании'
                : 'Объект в здании',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const Text(
            'Это данные о месте, а не о назначении или истории здания целиком.',
          ),
          ...rows,
        ],
      ),
    );
  }
}

/// A historical source's alternative name/address is not the current map
/// identity. Keep both and label the alternate exactly as reported.
class _ImportedSourceIdentity extends StatelessWidget {
  const _ImportedSourceIdentity({required this.info});
  final Object? info;
  @override
  Widget build(BuildContext context) {
    if (info is! Map) return const SizedBox.shrink();
    final raw = info as Map;
    final facts = ResearchFact.parseMap(raw);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final key in const [
          'imported_name',
          'imported_address',
          'historical_address',
          'historical_secondary_use',
        ])
          if (raw[key] case final Map value)
            if (value['value'] case final String text when text.isNotEmpty)
              if (facts[key]?.sourceReported == true) ...[
                const SizedBox(height: 8),
                Text(switch (key) {
                  'imported_name' => 'Название по другому источнику',
                  'historical_address' => 'Адрес по историческому реестру',
                  'historical_secondary_use' => 'Дополнительное назначение на момент охранной записи (не текущее)',
                  _ => 'Адрес по другому источнику',
                }, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(text),
                ResearchProvenance(fact: facts[key]),
              ],
      ],
    );
  }
}
