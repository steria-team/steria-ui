import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/account/ai_expenses.dart';
import 'package:steriaf/bloc/account/msk_smart_experiment.dart';

/// Separate owner settings experiment; never touches a normal building card,
/// city settings, photo trials, external sources or their caches.
class OwnerMskSmartExperiment extends StatefulWidget {
  const OwnerMskSmartExperiment({super.key, required this.session, this.unavailable});
  final String session;
  final Widget? unavailable;

  @override
  State<OwnerMskSmartExperiment> createState() => _OwnerMskSmartExperimentState();
}

class _OwnerMskSmartExperimentState extends State<OwnerMskSmartExperiment> {
  static bool _claimInFlight = false;
  MskSmartExperiment? _status;
  String? _pending;
  bool _loading = true, _failed = false, _launching = false, _storageReady = false;
  int _request = 0;
  bool _current(String session) => mounted && widget.session == session &&
      context.read<AccountCubit>().state.session == session;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }
  @override
  void didUpdateWidget(covariant OwnerMskSmartExperiment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      _status = null;
      _pending = null;
      _storageReady = false;
      unawaited(_read());
    }
  }
  @override
  void dispose() {
    _request++;
    super.dispose();
  }

  Future<void> _read() async {
    final session = widget.session;
    final request = ++_request;
    setState(() { _loading = true; _failed = false; });
    MskSmartExperiment? status;
    String? pending;
    bool failed = false, storageReady = false;
    try { status = await MskSmartExperiment.fetch(session); } catch (_) { failed = true; }
    if (!_current(session) || request != _request) return;
    if (status != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.reload();
        if (!_current(session) || request != _request) return;
        final raw = prefs.get(mskSmartPendingKey);
        pending = raw == null ? null : raw is String ? raw : 'unknown';
        if (pending != null && status.attempts[pending]?.state == MskSmartAttemptState.completeUnverified) {
          if (await prefs.remove(mskSmartPendingKey)) pending = null;
        }
        storageReady = true;
      } catch (_) { storageReady = false; }
    }
    if (!_current(session) || request != _request) return;
    setState(() {
      _status = status; _pending = pending; _storageReady = storageReady;
      _failed = failed; _loading = false;
    });
  }

  bool _available(String id) => !_loading && !_launching && !_claimInFlight &&
      _storageReady && _pending == null && (_status?.canStart(id) ?? false);

  Future<void> _confirm(String id) async {
    if (!_available(id)) return;
    final session = widget.session;
    final address = mskSmartTargets[id]!;
    final confirmed = await showDialog<bool>(context: context, builder: (dialog) =>
      BlocBuilder<AccountCubit, AccountState>(builder: (context, account) => AlertDialog(
        title: const Text('Запустить платный SMART-поиск?'),
        content: SingleChildScrollView(child: Text(account.session == session
            ? 'Москва, $address\nОдин экспериментальный запрос · резерв 2 ₽. Только счётчики возможных источников, не новые сведения о здании. Повтор запрещён.'
            : 'Аккаунт изменился. Запуск недоступен.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Отмена')),
          FilledButton(onPressed: account.session != session ? null : () => Navigator.of(dialog).pop(true), child: const Text('Подтвердить · 2 ₽')),
        ],
      )),
    );
    if (confirmed != true || !_current(session) || !_available(id)) return;
    _claimInFlight = true;
    setState(() => _launching = true);
    try {
      final fresh = await MskSmartExperiment.fetch(session);
      if (!_current(session) || fresh == null || !fresh.canStart(id)) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (!_current(session) || prefs.get(mskSmartPendingKey) != null) return;
      // A non-secret durable local claim is required before sending once.
      if (!await prefs.setString(mskSmartPendingKey, id) || !_current(session)) return;
      try { await MskSmartExperiment.start(session, id); } catch (_) {}
      // Every response (success, rejection, or lost transport) is GET-only.
    } catch (_) {
      // Fail closed, never retry the dispatch.
    } finally {
      if (_current(session)) await _read();
      _claimInFlight = false;
      if (_current(session)) setState(() => _launching = false);
    }
  }

  String _label(MskSmartAttempt? attempt) => switch (attempt?.state) {
    MskSmartAttemptState.reserved => 'Зарезервировано · исход не подтверждён',
    MskSmartAttemptState.completeUnverified => 'Ответ получен · сведения не подтверждены',
    MskSmartAttemptState.unknown => 'Исход неизвестен · повтор запрещён',
    null => 'Не запускали',
  };

  @override
  Widget build(BuildContext context) {
    if (context.watch<AccountCubit>().state.session != widget.session) return const SizedBox.shrink();
    final status = _status;
    if (status == null && !_failed)
      return _loading ? const SizedBox.shrink() : widget.unavailable ?? const SizedBox.shrink();
    return ExpansionTile(
      key: const PageStorageKey('owner-msk-smart-experiment'),
      tilePadding: EdgeInsets.zero,
      title: const Text('Москва · SMART-эксперимент поиска источников'),
      subtitle: Text(status == null ? 'Статус недоступен' : status.enabled
          ? 'Включён · ${formatExpenseRub(status.reserved)} из 8 ₽ зарезервировано'
          : 'Недоступен · ${formatExpenseRub(status.reserved)} из 8 ₽ зарезервировано'),
      children: [
        if (_loading || _launching) const LinearProgressIndicator(semanticsLabel: 'Читаю состояние SMART-эксперимента'),
        if (_failed) const Text('Нет достоверного состояния. Новые запуски запрещены.'),
        if (status != null) ...[
          const Text('Четыре точных здания, один SMART-запрос на каждое. Резерв 2 ₽ за запрос, общий лимит 8 ₽. Резерв не является фактическим счётом. Этот эксперимент не меняет сведения карточек и поиск фото.'),
          if (!_storageReady) const Text('Локальная защита недоступна. Новые запуски запрещены.'),
          if (_pending != null || status.blocked) const Text('Есть незавершённая или неопределённая попытка. Только проверка состояния, без повторов.'),
          for (final entry in mskSmartTargets.entries) ...[
            const Divider(),
            Align(alignment: Alignment.centerLeft, child: Text(entry.value, style: const TextStyle(fontWeight: FontWeight.w600))),
            Align(alignment: Alignment.centerLeft, child: Text(entry.key, style: Theme.of(context).textTheme.bodySmall)),
            Align(alignment: Alignment.centerLeft, child: Text(_pending == entry.key && status.attempts[entry.key] == null
                ? 'Исход неизвестен · повтор запрещён' : _label(status.attempts[entry.key]))),
            if (status.attempts[entry.key]?.diagnostics case final counts?) ...[
              Align(alignment: Alignment.centerLeft, child: Text('Получено результатов: ${counts.returned} · фрагментов: ${counts.snippets} · подсказок точного адреса: ${counts.exactClues}')),
              Align(alignment: Alignment.centerLeft, child: Text(counts.knownRank == 0
                  ? 'Известный источник не найден среди полученных'
                  : 'Известный источник на позиции ${counts.knownRank}')),
              Align(alignment: Alignment.centerLeft, child: Text('PDF: ${counts.pdf} · маршрутов с проверенными правилами: ${counts.reviewedRoutes} · без проверенных правил: ${counts.unreviewedRoutes} · небезопасных: ${counts.unsafe}')),
              const Text('Подсказки и классификация маршрутов не означают чтение страниц или подтверждение фактов.'),
            ] else if (status.attempts[entry.key]?.state == MskSmartAttemptState.completeUnverified)
              const Text('Подробные счётчики не записаны.'),
            Align(alignment: Alignment.centerLeft, child: Semantics(label: 'SMART-поиск, ${entry.value}, резерв 2 ₽', child: OutlinedButton(
              key: ValueKey('msk-smart-start-${entry.key}'),
              onPressed: _available(entry.key) ? () => _confirm(entry.key) : null,
              child: const Text('Запустить SMART · 2 ₽'),
            ))),
          ],
        ],
        Align(alignment: Alignment.centerLeft, child: TextButton(
          key: const ValueKey('msk-smart-refresh'),
          onPressed: _loading || _launching ? null : _read,
          child: const Text('Проверить состояние SMART'),
        )),
      ],
    );
  }
}
