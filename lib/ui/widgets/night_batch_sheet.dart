import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/bloc/map/night_pilot.dart';

import 'research_desk.dart';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

/// Only an explicit, owner-authenticated batch action can reserve work.
/// Titles are read lazily from existing exact feature IDs; no paid lookup.
class NightBatchSheet extends StatefulWidget {
  const NightBatchSheet({
    super.key,
    required this.quota,
    required this.mode,
    required this.session,
  });
  final NightPilotQuota quota;
  final ResearchAccuracy mode;
  final String session;
  @override
  State<NightBatchSheet> createState() => _NightBatchSheetState();
}

class _NightBatchSheetState extends State<NightBatchSheet> {
  late NightPilotQuota _quota = widget.quota;
  final _selected = <String>{};
  final _titles = <String, Future<String>>{};
  Timer? _timer;
  bool _submitting = false,
      _checking = false,
      _unknown = false,
      _started = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    if (_quota.batch?.status == 'running') {
      _started = true;
      _schedule();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool get _sameAccount =>
      context.read<AccountCubit>().state.session == widget.session;
  bool get _running => _quota.batch?.status == 'running';
  bool get _locked =>
      _submitting ||
      _checking ||
      _unknown ||
      _started ||
      _running ||
      !_sameAccount;
  bool _eligible(String key) {
    final parts = key.split('/');
    return parts.length == 2 &&
        _quota.canResearch(parts[0], parts[1], widget.mode.name);
  }

  int get _max =>
      ((_quota.searchLimit - _quota.searchReserved) ~/ 4000).clamp(0, 5);
  bool get _canStart =>
      !_locked &&
      _selected.isNotEmpty &&
      _selected.length <= _max &&
      _selected.every(_eligible);
  String _city(String value) => switch (value) {
    'msk' => 'Москва',
    'samui' => 'Самуи',
    _ => value,
  };
  Future<String> _title(String key) async {
    final parts = key.split('/');
    try {
      final detail = await CityFeatureRepository().detail(parts[0], parts[1]);
      final name = detail.name.trim(), address = detail.address.trim();
      if (name.isNotEmpty || address.isNotEmpty)
        return [
          name,
          if (address != name) address,
        ].where((v) => v.isNotEmpty).join(' · ');
    } catch (_) {}
    return 'Контур ${parts[1].split('-').last}';
  }

  void _schedule() {
    _timer?.cancel();
    if (mounted && _running)
      _timer = Timer(const Duration(seconds: 3), _refresh);
  }

  Future<void> _refresh() async {
    if (!mounted || _checking || !_sameAccount) return;
    setState(() => _checking = true);
    try {
      final next = await readNightPilot(widget.session);
      if (!mounted || !_sameAccount) return;
      setState(() {
        if (next != null) {
          _quota = next;
          if (next.batch?.status == 'running') _started = true;
          _selected.removeWhere((key) => !_eligible(key));
        } else {
          _message = 'Не удалось проверить состояние. Повторный запуск не выполняется.';
        }
      });
    } catch (_) {
      if (mounted) setState(() => _message = 'Не удалось проверить состояние.');
    } finally {
      if (mounted) {
        setState(() => _checking = false);
        _schedule();
      }
    }
  }

  Future<void> _submit() async {
    if (!_canStart) return;
    final selected = Set<String>.of(_selected);
    setState(() {
      _submitting = true;
      _message = null;
    });
    try {
      // Refresh exact budget/cohort and account immediately before the single
      // POST. A mismatch is never repaired by an automatic paid retry.
      final fresh = await readNightPilot(widget.session);
      if (!mounted || !_sameAccount) return;
      if (fresh == null ||
          fresh.searchReserved + selected.length * 4000 > fresh.searchLimit ||
          selected.any((key) {
            final p = key.split('/');
            return !fresh.canResearch(p[0], p[1], widget.mode.name);
          })) {
        setState(() {
          if (fresh != null) _quota = fresh;
          _message = 'Доступ или резерв изменился. Проверьте состояние и выберите объекты заново.';
          _selected.clear();
        });
        return;
      }
      final result = await startNightBatch(
        widget.session,
        fresh,
        selected,
        widget.mode.name,
      );
      if (!mounted || !_sameAccount) return;
      setState(() {
        if (result.quota != null) _quota = result.quota!;
        if (result.accepted) {
          _started = true;
          _message = 'Пакет принят. Карточку можно закрыть.';
        } else {
          _unknown =
              result.status >= 500 &&
                  ![
                    'night_disabled',
                    'night_deadline',
                    'night_stopped',
                  ].contains(result.reason) ||
              result.status == 202;
          _message = switch (result.reason) {
            'night_already_reserved' =>
              'Один из запросов уже зарезервирован. Пакет не запущен.',
            'night_busy' => 'Выполняется другой запрос. Пакет не запущен.',
            'night_budget' => 'Недостаточно бюджета. Пакет не запущен.',
            'night_disabled' ||
            'night_deadline' ||
            'night_stopped' => 'Пилот завершён или выключен.',
            'night_not_in_cohort' => 'Объект больше не входит в выборку.',
            _ =>
              _unknown
                  ? 'Запуск не подтверждён. Проверьте состояние, не повторяйте запрос.'
                  : 'Сервер отклонил пакет.',
          };
          _selected.clear();
        }
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _unknown = true;
          _message = 'Запуск не подтверждён. Проверьте состояние, не повторяйте запрос.';
        });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
        _schedule();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_submitting || _running || _started || _unknown) {
      final phase = _quota.batch;
      return SizedBox(
        height: MediaQuery.sizeOf(context).height * .68,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Пакет исследований',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
              ),
              Text('Режим: ${widget.mode.title}'),
              if (_submitting || _running)
                ResearchDesk(
                  stage: '',
                  awaitingStart: _submitting,
                  active: true,
                  label: _submitting
                      ? 'Отправляю пакет…'
                      : 'Запрос ${(phase!.current + 1).clamp(1, phase.count)} из ${phase.count}',
                ),
              if (_message != null) Text(_message!),
              if (phase != null && !_running)
                Text(switch (phase.status) {
                  'completed' => 'Пакет завершён',
                  'stopped' => 'Пакет остановлен',
                  'interrupted_unknown' =>
                    'Пакет прерван, исход последнего запроса неизвестен',
                  _ => 'Пакет ожидает',
                }),
              Text(
                'Поиск: зарезервировано ${NightPilotQuota.rubles(_quota.searchReserved)} ₽',
              ),
              Text(
                'Свободный резерв: ${NightPilotQuota.rubles(_quota.searchLimit - _quota.searchReserved)} ₽',
              ),
              const Text(
                'Карточку можно закрыть. Повторный запуск не выполняется.',
              ),
              if (!_submitting)
                TextButton(
                  onPressed: _checking ? null : _refresh,
                  child: Text(_checking ? 'Проверяю…' : 'Проверить состояние'),
                ),
            ],
          ),
        ),
      );
    }
    final keys = _quota.cohort.where((key) {
      final parts = key.split('/');
      return parts.length == 2 && ['msk', 'samui'].contains(parts[0]);
    }).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .68,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Пакет исследований',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
            ),
            Text(
              'Режим: ${widget.mode.title}. До 5 объектов, резерв 4 ₽ за каждый.',
            ),
            if (_message != null) Text(_message!),
            if (_quota.batch case final batch? when !_running)
              Text(switch (batch.status) {
                'completed' => 'Пакет завершён',
                'stopped' => 'Пакет остановлен',
                'interrupted_unknown' =>
                  'Пакет прерван, исход последнего запроса неизвестен',
                _ => 'Пакет ожидает',
              }),
            Expanded(
              child: ListView.builder(
                itemCount: keys.length,
                itemBuilder: (context, index) {
                  final key = keys[index], parts = key.split('/');
                  final chosen = _selected.contains(key);
                  final selectable =
                      !_locked &&
                      _eligible(key) &&
                      (chosen || _selected.length < _max);
                  void toggle() => setState(() {
                    if (chosen) {
                      _selected.remove(key);
                    } else {
                      _selected.add(key);
                    }
                  });
                  final title = FutureBuilder(
                    future: _titles.putIfAbsent(key, () => _title(key)),
                    builder: (context, snapshot) => Text(
                      snapshot.data ?? 'Контур ${parts[1].split('-').last}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                  final subtitle = Text(
                    '${_city(parts[0])} · ${parts[1]}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  );
                  final colors = Theme.of(context).extension<GlassColors>();
                  if (colors == null)
                    return CheckboxListTile(
                      key: ValueKey('night-batch-$key'),
                      value: chosen,
                      onChanged: selectable ? (_) => toggle() : null,
                      title: title,
                      subtitle: subtitle,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    );
                  final body = GlassSurface(
                    radius: 18,
                    blur: false,
                    shadow: false,
                    minTint: .65,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          chosen
                              ? CupertinoIcons.check_mark_circled_solid
                              : CupertinoIcons.circle,
                          color: chosen ? colors.accent : colors.secondaryLabel,
                          size: 25,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [title, subtitle],
                          ),
                        ),
                      ],
                    ),
                  );
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Semantics(
                      checked: chosen,
                      enabled: selectable,
                      child: selectable
                          ? Pressable(
                              key: ValueKey('night-batch-$key'),
                              onTap: toggle,
                              child: body,
                            )
                          : Opacity(
                              key: ValueKey('night-batch-$key'),
                              opacity: .5,
                              child: body,
                            ),
                    ),
                  );
                },
              ),
            ),
            Text(
              'Выбрано: ${_selected.length}/5 · резерв ${_selected.length * 4} ₽',
            ),
            Text(
              'Свободный резерв: ${NightPilotQuota.rubles(_quota.searchLimit - _quota.searchReserved)} ₽',
            ),
            if (_canStart)
              FilledButton(
                key: const ValueKey('night-batch-start'),
                onPressed: _submit,
                child: Text('Запустить пакет · ${_selected.length * 4} ₽'),
              ),
            if (!_submitting)
              TextButton(
                onPressed: _checking ? null : _refresh,
                child: Text(_checking ? 'Проверяю…' : 'Проверить состояние'),
              ),
          ],
        ),
      ),
    );
  }
}
