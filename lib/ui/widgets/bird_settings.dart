import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/api/owner_http.dart'
    show
        OwnerAccessTransport,
        ownerActionsAllowed,
        accessEpoch,
        accessEpochIsCurrent;
import 'package:steriaf/bloc/birds/birds.dart';

import 'bird_sources.dart';
import 'catalogue_loading.dart';
import 'press_feedback.dart';

/// This entry and its requests only exist for a verified owner with a
/// supported server. Turning off the preference keeps the entry available.
class BirdSettingsEntry extends StatefulWidget {
  const BirdSettingsEntry({super.key});
  @override
  State<BirdSettingsEntry> createState() => _BirdSettingsEntryState();
}

class _BirdSettingsEntryState extends State<BirdSettingsEntry> {
  final epoch = accessEpoch;
  late final BirdApi api;
  bool? enabled;
  bool saving = false;
  @override
  void initState() {
    super.initState();
    final injected = context.read<BirdApi?>();
    if (!ownerActionsAllowed ||
        injected == null && OwnerAccessTransport.active?.isOpen != true)
      return;
    api = injected ?? BirdApi();
    _read();
  }

  Future<void> _read() async {
    try {
      final settings = await api.settings();
      if (mounted && accessEpochIsCurrent(epoch) && settings.available)
        setState(() => enabled = settings.enabled);
    } catch (_) {
      /* Old servers do not advertise this capability. */
    }
  }

  Future<void> _change(bool value) async {
    if (!accessEpochIsCurrent(epoch) || saving) return;
    setState(() => saving = true);
    try {
      final next = await api.setEnabled(value);
      if (mounted && accessEpochIsCurrent(epoch))
        setState(() => enabled = next.available ? next.enabled : null);
    } catch (_) {
      if (mounted && accessEpochIsCurrent(epoch))
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('Изменение не сохранено. Проверьте подключение.'),
          ),
        );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (enabled == null || !ownerActionsAllowed || !accessEpochIsCurrent(epoch))
      return const SizedBox.shrink();
    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: const Text('Птицы Таиланда'),
            subtitle: const Text('Режим на главной карте'),
            trailing: SteriaSwitchFeedback(
              child: CupertinoSwitch(
                key: const ValueKey('bird-setting'),
                value: enabled!,
                onChanged: saving ? null : _change,
              ),
            ),
          ),
          ListTile(
            title: const Text('Источники и лицензии'),
            trailing: const Icon(CupertinoIcons.chevron_right, size: 18),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const BirdSourcesPage()),
            ),
          ),
          ListTile(
            title: const Text('Статистика запросов птиц'),
            trailing: const Icon(CupertinoIcons.chart_bar),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => _Stats(api: api)),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stats extends StatefulWidget {
  const _Stats({required this.api});
  final BirdApi api;
  @override
  State<_Stats> createState() => _StatsState();
}

class _StatsState extends State<_Stats> {
  int days = 1;
  late Future<List<Map<String, dynamic>>> report = widget.api.stats(days);
  void load(int d) => setState(() {
    days = d;
    report = widget.api.stats(d);
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Запросы к источникам')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 1, label: Text('Сутки')),
              ButtonSegment(value: 7, label: Text('Неделя')),
            ],
            selected: {days},
            onSelectionChanged: (s) => load(s.single),
          ),
          FutureBuilder(
            future: report,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done)
                return const DelayedStaticLoading(child: Text('Загрузка…'));
              if (snap.hasError)
                return TextButton(
                  onPressed: () => load(days),
                  child: const Text('Не удалось загрузить. Повторить'),
                );
              final rows = snap.data ?? [];
              if (rows.isEmpty)
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('За этот период запросов нет'),
                );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final r in rows) ...[
                    const SizedBox(height: 22),
                    Text(
                      const {
                            'ebird': 'eBird',
                            'inaturalist': 'iNaturalist',
                            'xeno-canto': 'xeno-canto',
                            'commons': 'Wikimedia Commons',
                          }[r['source']] ??
                          r['source'].toString(),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      'Запросов: ${r["requests"]}. Среднее время ответа: ${r["avg_ms"]} мс.',
                    ),
                    for (final item in const [
                      ('hits', 'Из кэша'),
                      ('errors', 'Ошибки'),
                      ('rate_limited', 'Ограничения частоты'),
                      ('denied', 'Отказы в доступе'),
                    ]) ...[
                      const SizedBox(height: 10),
                      Text('${item.$2}: ${r[item.$1] ?? 0}'),
                      LinearProgressIndicator(
                        minHeight: 7,
                        borderRadius: BorderRadius.circular(4),
                        value: _ratio(r, item.$1),
                      ),
                    ],
                  ],
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
  double _ratio(Map<String, dynamic> row, String key) {
    num value(String key) => row[key] is num ? row[key] as num : 0;
    final total = value('requests') + (key == 'hits' ? value('hits') : 0);
    return total <= 0 ? 0 : (value(key) / total).clamp(0.0, 1.0);
  }
}
