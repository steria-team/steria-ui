import 'package:steriaf/ui/widgets/steria_feedback.dart';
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
  const OwnerMskPhotoExperiment({super.key, required this.session, this.stage = MskPhotoStage.first, this.unavailable});
  final String session;
  final MskPhotoStage stage;
  final Widget? unavailable;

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
  MskPhotoStage get _stage => widget.stage;
  bool get _second => _stage == MskPhotoStage.second;
  String get _prefix => _second ? 'msk-photo-v2' : 'msk-photo';

  bool _current(String session, MskPhotoStage stage) => mounted && widget.session == session && widget.stage == stage &&
      context.read<AccountCubit>().state.session == session;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  @override
  void didUpdateWidget(covariant OwnerMskPhotoExperiment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session || oldWidget.stage != widget.stage) {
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
    final stage = _stage;
    final request = ++_request;
    setState(() { _loading = true; _failed = false; });
    MskPhotoExperiment? status;
    String? pending;
    bool failed = false, storageReady = false;
    try {
      status = await MskPhotoExperiment.fetch(session, stage: stage);
    } catch (_) { failed = true; }
    if (!_current(session, stage) || request != _request) return;
    if (status != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.reload();
        if (!_current(session, stage) || request != _request) return;
        final raw = prefs.get(stage.pendingKey);
        pending = raw == null ? null : raw is String ? raw : 'unknown';
        // Only a matching terminal observed row releases the local ambiguity.
        if (pending != null && status.attempts[pending]?.state == MskPhotoAttemptState.completeUnverified) {
          if (await prefs.remove(stage.pendingKey)) pending = null;
        }
        storageReady = true;
      } catch (_) { storageReady = false; }
    }
    if (!_current(session, stage) || request != _request) return;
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
    final stage = _stage;
    final address = stage.targets[id]!;
    final confirmed = await showDialog<bool>(context: context, builder: (dialog) =>
      BlocBuilder<AccountCubit, AccountState>(builder: (context, account) => AlertDialog(
        title: const Text('Запустить платный поиск?'),
        content: SingleChildScrollView(child: Text(account.session == session
            ? 'Москва, $address\nВариант ${stage.variant} · резерв 1 ₽. Только непроверенные ссылки на возможные источники; фото не будет добавлено. Повтор запрещён.'
            : 'Аккаунт изменился. Запуск недоступен.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Отмена')),
          FilledButton(onPressed: account.session != session ? null : () => Navigator.of(dialog).pop(true), child: const Text('Подтвердить · 1 ₽')),
        ],
      )),
    );
    if (confirmed != true || !_current(session, stage) || stage != _stage || !_available(id)) return;
    _claimInFlight = true;
    setState(() => _launching = true);
    try {
      // Revalidate exact current server permission immediately before reserving.
      final fresh = await MskPhotoExperiment.fetch(session, stage: stage);
      if (!_current(session, stage) || fresh == null || !fresh.canStart(id)) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (!_current(session, stage) || prefs.get(stage.pendingKey) != null) return;
      // Persist no credential, only the already public ID. If storage fails,
      // do not send a request whose unknown result could be retried on restart.
      if (!await prefs.setString(stage.pendingKey, id) || !_current(session, stage)) return;
      try { await MskPhotoExperiment.start(session, id, stage: stage); } catch (_) {}
      // All responses, incl 409, timeout and success, are status GET only.
    } catch (_) {
      // Fail closed; the read below is the only possible recovery.
    } finally {
      if (_current(session, stage)) await _read();
      _claimInFlight = false;
      if (_current(session, stage)) setState(() => _launching = false);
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
    if (status == null && !_failed)
      return _loading ? const SizedBox.shrink() : widget.unavailable ?? const SizedBox.shrink();
    return ExpansionTile(
      key: PageStorageKey(_second ? 'owner-msk-photo-experiment-v2' : 'owner-msk-photo-experiment'),
      tilePadding: EdgeInsets.zero,
      title: Text(_second ? 'Москва · эксперимент поиска фото · этап 2' : 'Москва · эксперимент поиска фото'),
      subtitle: Text(status == null ? 'Статус недоступен' : status.enabled
          ? 'Включён · ${formatExpenseRub(status.reserved)} из ${formatExpenseRub(_stage.cap)} зарезервировано'
          : 'Выключен · ${formatExpenseRub(status.reserved)} из ${formatExpenseRub(_stage.cap)} зарезервировано'),
      children: [
        if (_loading || _launching) const LinearProgressIndicator(semanticsLabel: 'Читаю состояние эксперимента'),
        if (_failed) const Text('Нет достоверного состояния. Новые запуски запрещены.'),
        if (status != null) ...[
          Text(_second
              ? 'Второй отдельный этап: четыре точных здания, вариант 2 на каждое. Резерв 1 ₽ за запрос, лимит этого этапа 4 ₽. Первый этап не изменяется; общий резерв двух этапов не более 9 ₽. Это не фактический счёт.'
              : 'Первый этап: пять точных зданий, один вариант для каждого. 1 ₽ резерв на запрос, общий лимит 5 ₽. Резерв не является фактическим счётом.'),
          if (!_storageReady) const Text('Локальная защита недоступна. Новые запуски запрещены.'),
          if (_pending != null || status.blocked) const Text('Есть незавершённая или неопределённая попытка. Только проверка состояния, без повторов.'),
          for (final entry in _stage.targets.entries) ...[
            const Divider(),
            Align(alignment: Alignment.centerLeft, child: Text(entry.value, style: const TextStyle(fontWeight: FontWeight.w600))),
            Align(alignment: Alignment.centerLeft, child: Text(entry.key, style: Theme.of(context).textTheme.bodySmall)),
            Align(alignment: Alignment.centerLeft, child: Text(_pending == entry.key && status.attempts[entry.key] == null
                ? 'Исход неизвестен · повтор запрещён' : _label(status.attempts[entry.key]))),
            if (status.attempts[entry.key]?.diagnostics case final counts?) ...[
              Align(alignment: Alignment.centerLeft, child: Text('Получено: ${counts.returned} · просмотрено: ${counts.inspected} · оставлено кандидатов: ${counts.retained}')),
              Align(alignment: Alignment.centerLeft, child: Text('Повторы: ${counts.duplicates} · небезопасные: ${counts.unsafe} · неподходящий сайт: ${counts.host} · конфликт номера или корпуса: ${counts.identityHint} · за пределами лимита: ${counts.truncated}')),
            ],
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
                key: ValueKey('$_prefix-copy-${entry.key}-$source'),
                icon: const Icon(Icons.copy),
                label: const Text('Копировать ссылку'),
                onPressed: () async {
                  try {
                    await Clipboard.setData(ClipboardData(text: source.toString()));
                    if (context.mounted)
                      showSteriaNotice(context, 'Ссылка скопирована');
                  } catch (_) {
                    if (context.mounted)
                      showSteriaNotice(context, 'Не удалось скопировать ссылку');
                  }
                },
              )),
            ],
            Align(alignment: Alignment.centerLeft, child: Semantics(label: 'Вариант ${_stage.variant}, ${entry.value}, резерв 1 ₽', child: OutlinedButton(
              key: ValueKey('$_prefix-start-${entry.key}'),
              onPressed: _available(entry.key) ? () => _confirm(entry.key) : null,
              child: Text('Запустить вариант ${_stage.variant} · 1 ₽'),
            ))),
          ],
        ],
        Align(alignment: Alignment.centerLeft, child: TextButton(
          key: ValueKey('$_prefix-refresh'),
          onPressed: _loading || _launching ? null : _read,
          child: const Text('Проверить состояние'),
        )),
      ],
    );
  }
}
