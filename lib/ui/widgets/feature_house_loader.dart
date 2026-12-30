import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_house_morph_route.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

import 'research_desk.dart';

import 'package:steriaf/ui/research/owner_research_trace_button.dart';

typedef FeatureHouseBuilder = Widget Function(
  BuildContext context,
  HouseData house,
  Widget? research,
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
  bool _busy = true;
  bool _submitting = false;
  bool _awaitingStatus = false;
  bool _pollPaused = false;
  final _deskKey = GlobalKey();
  String? _error;
  ResearchQuota? _quota;
  int _quotaGeneration = 0;
  bool _quotaChecking = false;

  Future<void> _refreshQuota({ResearchQuota? supplied}) async {
    if (!mounted || widget.seed.cityId != 'samui') return;
    final request = ++_quotaGeneration;
    final session = context.read<AccountCubit>().state.session;
    if (session == null) {
      setState(() {
        _quota = null;
        _quotaChecking = false;
      });
      return;
    }
    if (supplied != null) {
      setState(() {
        _quota = supplied;
        _quotaChecking = false;
      });
      return;
    }
    setState(() => _quotaChecking = true);
    ResearchQuota? quota;
    try {
      quota = await CityFeatureRepository().researchQuota(session);
    } catch (_) {
      // Optional in older deployments; quota failure never prevents reading
      // the building or authorizes paid work.
    }
    if (!await _stableForUpdate() ||
        !mounted ||
        request != _quotaGeneration ||
        context.read<AccountCubit>().state.session != session)
      return;
    setState(() {
      _quota = quota;
      _quotaChecking = false;
    });
  }

  int _generation = 0, _polls = 0;
  Timer? _timer;
  Animation<double>? _opening;
  Completer<bool>? _settled;
  bool _initialLoadStarted = false;
  bool _arrivalBound = false;
  bool get _researching => _detail?.status == 'researching';
  bool get _unidentified =>
      _detail?.reason == 'unidentified_building' ||
      _detail?.reason == 'ambiguous_building';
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
    _load();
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

  Future<void> _load({String? session}) async {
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
      });
    }
    try {
      final detail = await CityFeatureRepository().detail(
        widget.seed.cityId,
        widget.seed.featureId!,
        session: session,
      );
      if (!await _stableForUpdate() || !mounted || generation != _generation)
        return;
      final data = detail.displayHouse(widget.seed);
      final completed = _researching || session != null;
      setState(() {
        _detail = detail;
        _house = data;
        _busy = false;
        _submitting = false;
        _awaitingStatus = false;
        _pollPaused = false;
        _error = null;
      });
      if (session != null || completed && !_researching) {
        _refreshQuota(
          supplied: context.read<AccountCubit>().state.session == session
              ? detail.quota
              : null,
        );
      }
      if (completed &&
          !_researching &&
          ['partial', 'known'].contains(detail.status)) {
        context.read<CityCubit>().notifyFeedChanged();
      }
      if (_researching) {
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
      if (failure.code == 401 && session != null)
        await context.read<AccountCubit>().expired();
      if (!mounted || generation != _generation) return;
      setState(() {
        _busy = false;
        _submitting = false;
        _pollPaused = _researching;
        _awaitingStatus =
            session != null && failure.code >= 500 || _awaitingStatus;
        _error = switch (failure.code) {
          401 => 'Войдите снова, чтобы начать поиск.',
          429 => switch (failure.reason) {
            'busy' => 'Сейчас выполняются два поиска. Попробуйте позже.',
            'daily_limit' => 'Дневной лимит поиска исчерпан.',
            _ => 'Поиск временно недоступен. Попробуйте позже.',
          },
          403 => 'Поиск для этого объекта сейчас недоступен.',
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
    _polls = 0;
    setState(() {
      _busy = true;
      _pollPaused = false;
      _error = null;
    });
    _load();
    _refreshQuota();
  }

  void _research() {
    if (_busy ||
        _researching ||
        _awaitingStatus ||
        _unidentified ||
        _detail == null)
      return;
    final session = context.read<AccountCubit>().state.session;
    if (session == null) return;
    _polls = 0;
    _load(session: session);
    // The old button may have been at the bottom of a long card. Bring the
    // actual progress panel into the viewport once, only while research is
    // still active. A synchronous cached result doesn't cause a fake delay.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _deskKey.currentContext;
      if (!mounted || target == null || !(_submitting || _researching)) return;
      Scrollable.ensureVisible(
        target,
        alignment: .35,
        duration: GlassMotion.of(context, 220),
        curve: GlassMotion.curve,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountCubit>();
    final colors = Theme.of(context).extension<GlassColors>();
    final detail = _detail;
    final status = detail?.status;
    final photoOnly = detail?.photoStatus == 'not_tried' && status == 'partial';
    final info = detail?.json['info'];
    final photo = _house.photo;
    final canResearch =
        !_busy &&
        !_researching &&
        !_awaitingStatus &&
        _error == null &&
        !_unidentified &&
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
              showBusy:
                  _error != 'Сейчас выполняются два поиска. Попробуйте позже.',
              refresh: () => _refreshQuota(),
            ),
          ),
        if (_submitting || _researching || _awaitingStatus)
          ResearchDesk(
            key: _deskKey,
            stage: _submitting ? '' : detail?.stage ?? '',
            label: _submitting
                ? 'Отправляем запрос на поиск…'
                : _awaitingStatus
                ? (_busy
                      ? 'Проверяем, был ли запущен поиск'
                      : 'Запуск поиска не подтверждён')
                : _pollPaused
                ? 'Последний известный этап: ${ResearchDesk.stages[detail?.stage] ?? 'поиск'}'
                : null,
            active: !_pollPaused && (!_awaitingStatus || _busy),
          )
        else if (_busy)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: LinearProgressIndicator(),
          ),
        if (_error != null) ...[
          Text(_error!),
          button('Проверить состояние', _retry),
        ],
        if (_unidentified)
          const Text(
            'Объект нельзя однозначно определить по названию или адресу. Чтобы не перепутать здания, поиск сведений пока недоступен.',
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
            _house.hasAiFound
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
        if (photo == null && !_busy && !_researching && !_awaitingStatus)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Фото с подтверждённым разрешением пока нет. Рисунок ИИ недоступен до его появления.',
            ),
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
              _research,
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
        if (info is Map || detail?.sources.isNotEmpty == true) ...[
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
                    'year' || 'years' || 'construction_year' => 'Год постройки',
                    'name' => 'Название',
                    'address' => 'Адрес',
                    'architect' => 'Архитектор',
                    'style' => 'Стиль',
                    _ => 'Сведения',
                  },
                ),
        if (detail != null)
          for (final source in detail.sources) _SourceLink(source: source),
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
        child: widget.builder(context, _house, panel),
      ),
    );
  }
}

class _ResearchQuotaStatus extends StatelessWidget {
  const _ResearchQuotaStatus({
    required this.quota,
    required this.checking,
    required this.showBusy,
    required this.refresh,
  });
  final ResearchQuota? quota;
  final bool checking, showBusy;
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
            'Лимит поиска для администратора не установлен',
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
