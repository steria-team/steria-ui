import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

import 'research_desk.dart';
import 'photo_lookup_scope.dart';

/// Explicit city lookup. Opening/reopening a card only reads status; same
/// request/loader/check behavior for photos and building purpose.
class FeaturePhotoPanel extends StatefulWidget {
  const FeaturePhotoPanel({
    super.key,
    required this.house,
    required this.detail,
    required this.onChanged,
    this.onBusy,
    this.blocked = false,
    this.pollPaused = false,
    this.purpose = false,
    this.allowYandexDiscovery = false,
  });
  final HouseData house;
  final FeatureDetail detail;
  final ValueChanged<FeatureDetail> onChanged;
  final ValueChanged<bool>? onBusy;
  final bool blocked, pollPaused, purpose, allowYandexDiscovery;

  @override
  State<FeaturePhotoPanel> createState() => _FeaturePhotoPanelState();
}

class _FeaturePhotoPanelState extends State<FeaturePhotoPanel>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  bool _request = false, _unknown = false, _paused = false;
  String? _error;
  final _desk = GlobalKey();

  bool get _purpose => widget.purpose;
  bool get _running => _purpose
      ? widget.detail.purposeLookupRunning
      : widget.detail.photoLookupRunning;
  bool get _available => _purpose
      ? widget.detail.purposeSearchAvailable
      : widget.detail.photoSearchAvailable;
  bool get _yandexAvailable =>
      !_purpose &&
      widget.house.cityId == 'msk' &&
      widget.allowYandexDiscovery &&
      widget.detail.yandexPhotoSearchAvailable;
  String get _stage =>
      _purpose ? widget.detail.purposeStage : widget.detail.photoStage;
  String get _reason =>
      _purpose ? widget.detail.purposeReason : widget.detail.photoReason;
  String get _status =>
      _purpose ? widget.detail.purposeStatus : widget.detail.photoStatus;
  String get _subject => _purpose ? 'назначения' : 'фото';

  Future<void> _read({String? session, bool yandex = false}) async {
    if (_request || !mounted) return;
    setState(() {
      _request = true;
      _paused = false;
      _error = null;
      if (session != null) _unknown = true;
    });
    widget.onBusy?.call(true);
    final city = context.read<CityCubit>();
    try {
      final detail = await CityFeatureRepository().detail(
        widget.house.cityId,
        widget.house.featureId!,
        session: session,
        photoOnly: session != null && !_purpose,
        yandexPhotoDiscovery: session != null && yandex,
        purposeOnly: session != null && _purpose,
        enrichment: city.hiddenTreasures,
      );
      if (!mounted || !city.enabled || city.state.id != widget.house.cityId)
        return;
      final running = _purpose
          ? detail.purposeLookupRunning
          : detail.photoLookupRunning;
      setState(() {
        _request = false;
        _unknown = false;
      });
      widget.onChanged(detail);
      widget.onBusy?.call(running);
      if (!running &&
          (_purpose ? detail.purposeStatus : detail.photoStatus) == 'ready')
        city.notifyFeedChanged();
    } on FeatureRequestFailure catch (error) {
      if (!mounted) return;
      if (error.code == 401) await context.read<AccountCubit>().expired();
      if (!mounted) return;
      setState(() {
        _request = false;
        _unknown =
            error.code >= 500 &&
            ![
              'photo_search_disabled',
              'purpose_search_disabled',
            ].contains(error.reason);
        _paused = _running;
        _error = switch (error.reason) {
          'busy' => 'Поиск уже выполняется. Проверьте состояние.',
          'daily_limit' => 'Дневной лимит поиска исчерпан.',
          'catalog_limit' => 'Лимит поиска для этого каталога исчерпан.',
          'moscow_pilot_limit' => 'Общий бюджет Московского пилота исчерпан.',
          'managed_retrieval_owner_only' =>
            'Этот режим поиска доступен только владельцу.',
          'purpose_search_disabled' => 'Поиск назначения выключен на сервере.',
          'photo_search_disabled' => 'Поиск фото выключен на сервере.',
          'unidentified_building' ||
          'ambiguous_building' => 'Здание нельзя определить однозначно.',
          _ =>
            error.code == 401
                ? 'Войдите снова, чтобы начать поиск.'
                : 'Не удалось подтвердить состояние поиска $_subject.',
        };
      });
      widget.onBusy?.call(_running || _unknown);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _request = false;
        _paused = true;
        _unknown = _unknown || session != null;
        _error = 'Не удалось подтвердить состояние поиска $_subject.';
      });
      widget.onBusy?.call(_running || _unknown);
    }
  }

  String _retryTime(DateTime date) {
    final local = date.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.day)}.${two(local.month)} в ${two(local.hour)}:${two(local.minute)}';
  }

  void _start({bool yandex = false}) {
    if (_request ||
        _running ||
        _unknown ||
        widget.blocked ||
        !(yandex ? _yandexAvailable : _available))
      return;
    final session = context.read<AccountCubit>().state.session;
    if (session == null) return;
    _read(session: session, yandex: yandex);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _desk.currentContext == null) return;
      Scrollable.ensureVisible(
        _desk.currentContext!,
        alignment: .35,
        duration: GlassMotion.of(context, 220),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final account = context.watch<AccountCubit>();
    final colors = Theme.of(context).extension<GlassColors>();
    final status = _status;
    final active = _request || _running || _unknown;
    final headerShowing =
        !_purpose && PhotoLookupScope.of(context)?.showHeader == true;
    if (headerShowing &&
        active &&
        !_paused &&
        !_unknown &&
        !widget.pollPaused &&
        _error == null)
      return const SizedBox.shrink();
    if (_purpose && !active && !_available && _status == 'ready')
      return const SizedBox.shrink();
    Widget action(String title, VoidCallback callback) => colors == null
        ? OutlinedButton(onPressed: callback, child: Text(title))
        : Pressable(
            onTap: callback,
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
    return Column(
      key: ValueKey(_purpose ? 'feature-purpose-panel' : 'feature-photo-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Text(
          _purpose ? 'Поиск назначения здания' : 'Фотография здания',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        if (active && !headerShowing)
          ResearchDesk(
            key: _desk,
            stage: _stage,
            awaitingStart: _unknown,
            active: !_paused && !widget.pollPaused && (_request || _running),
            label: _unknown
                ? (_request ? 'Отправляю запрос…' : 'Запуск не подтверждён')
                : _purpose
                ? switch (_stage) {
                    'research' => 'Ищу назначение',
                    'checking_sources' => 'Сверяю источники',
                    'saving' => 'Сохраняю назначение',
                    _ => 'Ищу назначение',
                  }
                : _stage == 'saving'
                ? 'Сохраняю фото'
                : 'Ищу лицензированное фото',
          ),
        if (_error != null) Text(_error!),
        if (widget.pollPaused ||
            _paused ||
            (_unknown && !_request) ||
            _error != null)
          action('Проверить состояние $_subject', () {
            _read();
          }),
        if (!active &&
            (_purpose
                ? _available || status != 'ready'
                : widget.house.photo == null ||
                      widget.house.photo?.displayOnly == true)) ...[
          Text(
            _purpose
                ? switch (status) {
                    'not_found' => 'Подтверждённое назначение пока не найдено.',
                    'failed' => 'Поиск назначения не завершился. Повторная попытка доступна после ожидания.',
                    _ =>
                      _available
                          ? 'Можно поискать недостающее текущее или первоначальное назначение.'
                          : 'Поиск назначения для этого здания пока недоступен.',
                  }
                : widget.house.photo?.displayOnly == true
                ? 'Это оригинал для просмотра. Для рисунка ИИ нужно фото с подходящей лицензией.'
                : switch (status) {
                    'not_found' => 'Не найдено подходящее лицензированное фото именно этого здания.',
                    'failed' => 'Не удалось завершить поиск фото. Повторная попытка доступна после ожидания.',
                    _ => 'Фото с подтверждённой лицензией пока нет. Рисунок ИИ недоступен.',
                  },
          ),
          if (['unidentified_building', 'ambiguous_building'].contains(_reason))
            Text(
              _purpose
                  ? 'Нельзя безопасно определить назначение: здание не идентифицировано.'
                  : 'Нельзя безопасно подобрать фото: здание не определено однозначно.',
            ),
          if (!_purpose && !_available)
            if (widget.detail.photoRetryAt case final date?)
              Text(
                'Повторная попытка после ${_retryTime(date)} (местное время).',
              ),
          if (!widget.blocked && _available)
            if (account.state.signedIn)
              action(
                _purpose
                    ? 'Найти назначение'
                    : widget.house.photo?.displayOnly == true
                    ? 'Найти фото для ИИ'
                    : 'Найти фото',
                _start,
              )
            else ...[
              Text(
                _purpose
                    ? 'Войдите, чтобы найти назначение здания.'
                    : 'Войдите, чтобы найти фото здания.',
              ),
              for (final provider in account.state.providers)
                action(
                  'Войти через ${provider.title}',
                  () => account.signIn(
                    provider,
                    house: widget.house.signInTarget,
                  ),
                ),
            ],
        ],
        if (!active &&
            !_paused &&
            !widget.pollPaused &&
            _error == null &&
            _status != 'failed' &&
            !widget.blocked &&
            _yandexAvailable &&
            account.state.signedIn) ...[
          const SizedBox(height: 8),
          const Text(
            'Пилот владельца: до 0,915 ₽ за запрос Яндекса (резерв 1 ₽). Сначала проверяется бесплатный источник.',
          ),
          action('Поиск Яндекса', () => _start(yandex: true)),
        ],
      ],
    );
  }
}
