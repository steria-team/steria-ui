import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

import 'card_completion.dart';
import 'research_desk.dart';

/// Explicit purpose lookup. Normal cards do not have a photo mutation path.
/// Opening/reopening a card only reads status.
class FeaturePurposePanel extends StatefulWidget {
  const FeaturePurposePanel({
    super.key,
    required this.house,
    required this.detail,
    required this.onChanged,
    this.onBusy,
    this.blocked = false,
    this.pollPaused = false,this.settledEntry,
  });
  final HouseData house;
  final FeatureDetail detail;
  final ValueChanged<FeatureDetail> onChanged;
  final ValueChanged<bool>? onBusy;
  final bool blocked, pollPaused;
  final ValueListenable<bool>? settledEntry;

  /// Whether there is anything to say or to do here.
  static bool offers(FeatureDetail detail) =>
      detail.purposeLookupRunning ||
      detail.purposeSearchAvailable ||
      detail.purposeStatus != 'ready';

  @override
  State<FeaturePurposePanel> createState() => _FeaturePurposePanelState();
}

class _FeaturePurposePanelState extends State<FeaturePurposePanel>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  bool _request = false,
      _unknown = false,
      _paused = false;
  String? _error;
  final _desk = GlobalKey();

  bool get _running => widget.detail.purposeLookupRunning;
  bool get _available => widget.detail.purposeSearchAvailable;
  String get _stage => widget.detail.purposeStage;
  String get _reason => widget.detail.purposeReason;
  String get _status => widget.detail.purposeStatus;

  Future<void> _read({String? session}) async {
    if (_request || !mounted || widget.settledEntry?.value==false) return;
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
        purposeOnly: session != null,
        enrichment: city.hiddenTreasures,
      );
      if (!mounted || !city.enabled || city.state.id != widget.house.cityId)
        return;
      final running = detail.purposeLookupRunning;
      setState(() {
        _request = false;
        _unknown = false;
      });
      widget.onChanged(detail);
      widget.onBusy?.call(running);
      if (widget.settledEntry?.value!=false && !running &&
          detail.purposeStatus == 'ready')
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
          'unidentified_building' ||
          'ambiguous_building' => 'Здание нельзя определить однозначно.',
          _ =>
            error.code == 401
                ? 'Войдите снова, чтобы начать поиск.'
                : 'Не удалось подтвердить состояние поиска назначения.',
        };
      });
      widget.onBusy?.call(_running || _unknown);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _request = false;
        _paused = true;
        _unknown = _unknown || session != null;
        _error = 'Не удалось подтвердить состояние поиска назначения.';
      });
      widget.onBusy?.call(_running || _unknown);
    }
  }

  void _start() {
    if (widget.settledEntry?.value==false || _request ||
        _running ||
        _unknown ||
        widget.blocked ||
        !_available)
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
    final status = _status;
    final active = _request || _running || _unknown;
    if (!active && !_available && _status == 'ready')
      return const SizedBox.shrink();
    Widget action(String title, VoidCallback callback) =>
        CardAction(title, callback);
    return Column(
      key: const ValueKey('feature-purpose-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Text(
          'Назначение',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        if (active)
          ResearchDesk(
            key: _desk,
            stage: _stage,
            awaitingStart: _unknown,
            active: !_paused && !widget.pollPaused && (_request || _running),
            label: _unknown
                ? (_request ? 'Отправляю запрос…' : 'Запуск не подтверждён')
                : switch (_stage) {
                    'research' => 'Ищу назначение',
                    'checking_sources' => 'Сверяю источники',
                    'saving' => 'Сохраняю назначение',
                    _ => 'Ищу назначение',
                  },
          ),
        if (_error != null) Text(_error!),
        if (widget.pollPaused ||
            _paused ||
            (_unknown && !_request) ||
            _error != null)
          action('Проверить состояние назначения', () {
            _read();
          }),
        if (!active && (_available || status != 'ready')) ...[
          Text(switch (status) {
                    'not_found' => 'Подтверждённое назначение пока не найдено.',
                    'failed' => 'Поиск назначения не завершился. Повторная попытка доступна после ожидания.',
                    _ =>
                      _available
                          ? 'Можно поискать недостающее текущее или первоначальное назначение.'
                          : 'Поиск назначения для этого здания пока недоступен.',
                  }),
          if (['unidentified_building', 'ambiguous_building'].contains(_reason))
            Text(
              'Нельзя безопасно определить назначение: здание не идентифицировано.',
            ),
          // A guest gets one invitation to sign in below all the searches.
          if (!widget.blocked && _available && account.state.signedIn)
            action(
              'Найти назначение',
              _start,
            ),
        ],
      ],
    );
  }
}

