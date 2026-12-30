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

/// Explicit building-photo lookup. Opening/reopening a card only reads status.
class FeaturePhotoPanel extends StatefulWidget {
  const FeaturePhotoPanel({
    super.key,
    required this.house,
    required this.detail,
    required this.onChanged,
    this.onBusy,
    this.blocked = false,
    this.pollPaused = false,
  });
  final HouseData house;
  final FeatureDetail detail;
  final ValueChanged<FeatureDetail> onChanged;
  final ValueChanged<bool>? onBusy;
  final bool blocked, pollPaused;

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

  bool get _running => widget.detail.photoLookupRunning;

  Future<void> _read({String? session}) async {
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
        photoOnly: session != null,
        enrichment: city.hiddenTreasures,
      );
      if (!mounted || !city.enabled || city.state.id != widget.house.cityId)
        return;
      final running = detail.photoLookupRunning;
      setState(() {
        _request = false;
        _unknown = false;
      });
      widget.onChanged(detail);
      widget.onBusy?.call(running);
      if (!running && detail.photoStatus == 'ready') city.notifyFeedChanged();
    } on FeatureRequestFailure catch (error) {
      if (!mounted) return;
      if (error.code == 401) await context.read<AccountCubit>().expired();
      if (!mounted) return;
      setState(() {
        _request = false;
        _unknown = error.code >= 500 && error.reason != 'photo_search_disabled';
        _paused = _running;
        _error = switch (error.reason) {
          'busy' => 'Поиск уже выполняется. Проверьте состояние.',
          'daily_limit' => 'Дневной лимит поиска исчерпан.',
          'photo_search_disabled' => 'Поиск фото выключен на сервере.',
          'unidentified_building' ||
          'ambiguous_building' => 'Здание нельзя определить однозначно.',
          _ =>
            error.code == 401
                ? 'Войдите снова, чтобы найти фото.'
                : 'Не удалось подтвердить состояние поиска фото.',
        };
      });
      widget.onBusy?.call(_running || _unknown);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _request = false;
        _paused = true;
        _unknown = _unknown || session != null;
        _error = 'Не удалось подтвердить состояние поиска фото.';
      });
      widget.onBusy?.call(_running || _unknown);
    }
  }

  void _start() {
    if (_request ||
        _running ||
        _unknown ||
        widget.blocked ||
        !widget.detail.photoSearchAvailable)
      return;
    final session = context.read<AccountCubit>().state.session;
    if (session == null) return;
    _read(session: session);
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
    final status = widget.detail.photoStatus;
    final active = _request || _running || _unknown;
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
      key: const ValueKey('feature-photo-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        const Text(
          'Фотография здания',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        if (active)
          ResearchDesk(
            key: _desk,
            stage: widget.detail.photoStage,
            awaitingStart: _unknown,
            active: !_paused && !widget.pollPaused && (_request || _running),
            label: _unknown
                ? (_request ? 'Отправляю запрос…' : 'Запуск не подтверждён')
                : widget.detail.photoStage == 'saving'
                ? 'Сохраняю фото'
                : 'Ищу лицензированное фото',
          ),
        if (_error != null) Text(_error!),
        if (widget.pollPaused ||
            _paused ||
            (_unknown && !_request) ||
            _error != null)
          action('Проверить состояние фото', () {
            _read();
          }),
        if (!active && widget.house.photo == null) ...[
          Text(switch (status) {
            'not_found' =>
              'Не найдено подходящее лицензированное фото именно этого здания.',
            'failed' => 'Не удалось завершить поиск фото. Повторная попытка доступна после ожидания.',
            _ => 'Фото с подтверждённой лицензией пока нет. Рисунок ИИ недоступен.',
          }),
          if ([
            'unidentified_building',
            'ambiguous_building',
          ].contains(widget.detail.photoReason))
            const Text(
              'Нельзя безопасно подобрать фото: здание не определено однозначно.',
            ),
          if (!widget.blocked && widget.detail.photoSearchAvailable)
            if (account.state.signedIn)
              action('Найти фото', _start)
            else ...[
              const Text('Войдите, чтобы найти фото здания.'),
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
      ],
    );
  }
}
