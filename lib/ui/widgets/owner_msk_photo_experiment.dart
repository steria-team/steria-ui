import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/account/ai_expenses.dart';
import 'package:steriaf/bloc/account/msk_photo_experiment.dart';
import 'package:url_launcher/url_launcher.dart';

/// Child of the backend-authorized expense settings; the photo ledger itself
/// must also return an authorized status before any action can be rendered.
class OwnerMskPhotoExperiment extends StatefulWidget {
  const OwnerMskPhotoExperiment({super.key, required this.session});
  final String session;

  @override
  State<OwnerMskPhotoExperiment> createState() => _OwnerMskPhotoExperimentState();
}

class _OwnerMskPhotoExperimentState extends State<OwnerMskPhotoExperiment> {
  // A single local owner action in this isolate; the server is authoritative
  // across windows/devices. A persisted non-secret ID prevents uncertain
  // attempts from being retried after closing/reopening the app.
  static bool _claimInFlight = false;
  MskPhotoExperiment? _status;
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
  void didUpdateWidget(covariant OwnerMskPhotoExperiment oldWidget) {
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
    MskPhotoExperiment? status;
    String? pending;
    bool failed = false, storageReady = false;
    try {
      status = await MskPhotoExperiment.fetch(session);
    } catch (_) { failed = true; }
    if (!_current(session) || request != _request) return;
    if (status != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.reload();
        final raw = prefs.get(mskPhotoPendingKey);
        pending = raw == null ? null : raw is String ? raw : 'unknown';
        // Only a matching terminal observed row releases the local ambiguity.
        if (pending != null && status.attempts[pending]?.state == MskPhotoAttemptState.completeUnverified) {
          if (await prefs.remove(mskPhotoPendingKey)) pending = null;
        }
        storageReady = true;
      } catch (_) { storageReady = false; }
    }
    if (!_current(session) || request != _request) return;
    setState(() {
      _status = status;
      _pending = pending;
      _storageReady = storageReady;
      _failed = failed;
      _loading = false;
    });
  }

  bool _available(String id) => !_loading && !_launching && !_claimInFlight &&
      _storageReady && _pending == null && (_status?.canStart(id) ?? false);

  Future<void> _confirm(String id) async {
    if (!_available(id)) return;
    final session = widget.session;
    final address = mskPhotoTargets[id]!;
    final confirmed = await showDialog<bool>(context: context, builder: (dialog) =>
      BlocBuilder<AccountCubit, AccountState>(builder: (context, account) => AlertDialog(
        title: const Text('Запустить платный поиск?'),
        content: SingleChildScrollView(child: Text(account.session == session
            ? 'Москва, $address\nВариант 1 · резерв 1 ₽. Только непроверенные ссылки на возможные источники; фото не будет добавлено. Повтор запрещён.'
            : 'Аккаунт изменился. Запуск недоступен.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Отмена')),
          FilledButton(onPressed: account.session != session ? null : () => Navigator.of(dialog).pop(true), child: const Text('Подтвердить · 1 ₽')),
        ],
      )),
    );
    if (confirmed != true || !_current(session) || !_available(id)) return;
    _claimInFlight = true;
    setState(() => _launching = true);
    try {
      // Revalidate exact current server permission immediately before reserving.
      final fresh = await MskPhotoExperiment.fetch(session);
      if (!_current(session) || fresh == null || !fresh.canStart(id)) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (!_current(session) || prefs.get(mskPhotoPendingKey) != null) return;
      // Persist no credential, only the already public ID. If storage fails,
      // do not send a request whose unknown result could be retried on restart.
      if (!await prefs.setString(mskPhotoPendingKey, id) || !_current(session)) return;
      try { await MskPhotoExperiment.start(session, id); } catch (_) {}
      // All responses, incl 409, timeout and success, are status GET only.
    } catch (_) {
      // Fail closed; the read below is the only possible recovery.
    } finally {
      if (_current(session)) await _read();
      _claimInFlight = false;
      if (_current(session)) setState(() => _launching = false);
    }
  }

  String _label(MskPhotoAttempt? attempt) => switch (attempt?.state) {
    MskPhotoAttemptState.reserved => 'Зарезервировано · ожидаем результат',
    MskPhotoAttemptState.completeUnverified => 'Ответ получен · источники не проверены',
    MskPhotoAttemptState.unknown => 'Исход неизвестен · повтор запрещён',
    null => 'Не запускали',
  };

  @override
  Widget build(BuildContext context) {
    if (context.watch<AccountCubit>().state.session != widget.session) return const SizedBox.shrink();
    final status = _status;
    if (status == null && !_failed) return const SizedBox.shrink();
    return ExpansionTile(
      key: const PageStorageKey('owner-msk-photo-experiment'),
      tilePadding: EdgeInsets.zero,
      title: const Text('Москва · эксперимент поиска фото'),
      subtitle: Text(status == null ? 'Статус недоступен' : status.enabled
          ? 'Включён · ${formatExpenseRub(status.reserved)} из 5 ₽ зарезервировано'
          : 'Выключен · ${formatExpenseRub(status.reserved)} из 5 ₽ зарезервировано'),
      children: [
        if (_loading || _launching) const LinearProgressIndicator(semanticsLabel: 'Читаю состояние эксперимента'),
        if (_failed) const Text('Нет достоверного состояния. Новые запуски запрещены.'),
        if (status != null) ...[
          const Text('Первый этап: пять точных зданий, один вариант для каждого. 1 ₽ резерв на запрос, общий лимит 5 ₽. Резерв не является фактическим счётом.'),
          if (!_storageReady) const Text('Локальная защита недоступна. Новые запуски запрещены.'),
          if (_pending != null || status.blocked) const Text('Есть незавершённая или неопределённая попытка. Только проверка состояния, без повторов.'),
          for (final entry in mskPhotoTargets.entries) ...[
            const Divider(),
            Align(alignment: Alignment.centerLeft, child: Text(entry.value, style: const TextStyle(fontWeight: FontWeight.w600))),
            Align(alignment: Alignment.centerLeft, child: Text(entry.key, style: Theme.of(context).textTheme.bodySmall)),
            Align(alignment: Alignment.centerLeft, child: Text(_pending == entry.key && status.attempts[entry.key] == null
                ? 'Исход неизвестен · повтор запрещён' : _label(status.attempts[entry.key]))),
            for (final source in status.attempts[entry.key]?.sources ?? <Uri>[]) ...[
              Align(alignment: Alignment.centerLeft, child: TextButton(
                onPressed: () => launchUrl(source, mode: LaunchMode.externalApplication),
                child: Text('Непроверенный источник: ${source.host}'))),
              // Only the parser's validated public path. This is a candidate,
              // not an attachment, licence check or confirmed photograph.
              Text(source.host == 'commons.wikimedia.org'
                  ? source.pathSegments.last.replaceAll('_', ' ')
                  : source.toString()),
              Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                key: ValueKey('msk-photo-copy-${entry.key}-$source'),
                icon: const Icon(Icons.copy),
                label: const Text('Копировать ссылку'),
                onPressed: () async {
                  try {
                    await Clipboard.setData(ClipboardData(text: source.toString()));
                    if (context.mounted)
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Ссылка скопирована')));
                  } catch (_) {
                    if (context.mounted)
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Не удалось скопировать ссылку')));
                  }
                },
              )),
            ],
            Align(alignment: Alignment.centerLeft, child: Semantics(label: 'Вариант 1, ${entry.value}, резерв 1 ₽', child: OutlinedButton(
              key: ValueKey('msk-photo-start-${entry.key}'),
              onPressed: _available(entry.key) ? () => _confirm(entry.key) : null,
              child: const Text('Запустить вариант 1 · 1 ₽'),
            ))),
          ],
        ],
        Align(alignment: Alignment.centerLeft, child: TextButton(
          key: const ValueKey('msk-photo-refresh'),
          onPressed: _loading || _launching ? null : _read,
          child: const Text('Проверить состояние'),
        )),
      ],
    );
  }
}
