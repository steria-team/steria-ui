import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/ui/glass/adaptive_sheet.dart';

import 'night_batch_sheet.dart';
import 'night_batch_details.dart';

import 'package:steriaf/bloc/map/night_pilot.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

import 'city_controls.dart';
import 'card_completion.dart';

/// Owner cohort controls only. Nothing here sends POST automatically, and
/// the mode setting is a local preference independent from a reservation.
class NightPilotPanel extends StatelessWidget {
  const NightPilotPanel({
    super.key,
    required this.quota,
    required this.city,
    required this.feature,
    required this.allowed,
    this.batchAllowed = true,
    required this.onStart,
    required this.onRefresh,
  });
  const NightPilotPanel.settings({
    super.key,
    required this.quota,
    required this.onRefresh,
  }) : city = '',
       feature = '',
       allowed = false,
       batchAllowed = true,
       onStart = _noStart;

  static void _noStart() {}
  bool get _settings => city.isEmpty && feature.isEmpty;

  final NightPilotQuota quota;
  final String city, feature;
  final bool allowed, batchAllowed;
  final VoidCallback onStart, onRefresh;
  @override
  Widget build(BuildContext context) {
    final mode = context.watch<CityCubit>().accuracy;
    final glass = Theme.of(context).extension<GlassColors>();
    final deadline = quota.deadline.toLocal();
    final cutoff =
        '${deadline.day.toString().padLeft(2, '0')}.${deadline.month.toString().padLeft(2, '0')}, ${deadline.hour.toString().padLeft(2, '0')}:${deadline.minute.toString().padLeft(2, '0')}';
    final canResearch = allowed && quota.canResearch(city, feature, mode.name);
    Widget action(String label, VoidCallback tap) => glass == null
        ? OutlinedButton(onPressed: tap, child: Text(label))
        : Pressable(
            onTap: tap,
            child: GlassSurface(
              radius: 22,
              blur: false,
              minTint: .75,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    color: glass.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          );
    // On a building only the eligible, explicit current-object action belongs
    // here. Its financial disclosure is part of that action. Global reserves,
    // completed history, accuracy and batch tools live in owner settings.
    if (!_settings)
      return canResearch
          ? Padding(
              key: const ValueKey('night-pilot-card-action'),
              padding: const EdgeInsets.only(top: 8),
              child: action(
                'Поиск Яндекса · ${mode.title} (резерв 4 ₽)',
                onStart,
              ),
            )
          : const SizedBox.shrink();
    return Column(
      key: const ValueKey('night-pilot-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        const Text(
          'Исследовательский пилот · для владельца',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        Text(
          'Поиск: зарезервировано ${NightPilotQuota.rubles(quota.searchReserved)} из ${NightPilotQuota.rubles(quota.searchLimit)} ₽',
        ),
        Text(
          'Рисунки: зарезервировано ${NightPilotQuota.rubles(quota.drawingReserved)} из ${NightPilotQuota.rubles(quota.drawingLimit)} ₽',
        ),
        const Text('Это резервы, не фактические расходы.'),
        Text('До $cutoff по местному времени'),
        if (quota.batch case final batch?)
          NightBatchDetails(
            batch: batch,
            showReason: quota.stoppedReason == null,
          ),
        if (!quota.enabled ||
            quota.stoppedReason != null ||
            !DateTime.now().isBefore(quota.deadline))
          Text(
            nightStopMessage(
              quota.stoppedReason ??
                  (!DateTime.now().isBefore(quota.deadline)
                      ? 'night_deadline'
                      : null),
            ),
          )
        else ...[
          const ResearchAccuracySettings(forceVisible: true),
          if (quota.busy) const Text('Выполняется другой запрос пилота.'),
          if (quota.searchReserved + 4000 > quota.searchLimit)
            const Text('Бюджет поиска исчерпан.'),
        ],
        if (quota.enabled &&
            quota.stoppedReason == null &&
            DateTime.now().isBefore(quota.deadline) &&
            (quota.batch?.status == 'running' ||
                batchAllowed &&
                    quota.cohort.any((key) {
                      final parts = key.split('/');
                      return parts.length == 2 &&
                          quota.canResearch(parts[0], parts[1], mode.name);
                    })))
          action(
            quota.batch?.status == 'running'
                ? 'Состояние пакета'
                : 'Выбрать пакет до 5 объектов',
            () async {
              final session = context.read<AccountCubit>().state.session;
              if (session == null) return;
              await showSteriaSheet<void>(
                context: context,
                builder: (_) =>
                    NightBatchSheet(quota: quota, mode: mode, session: session),
              );
              if (context.mounted) onRefresh();
            },
          ),
        if (quota.batch?.terminal == true)
          action('Состояние завершённого пакета', () async {
            final session = context.read<AccountCubit>().state.session;
            if (session == null) return;
            await showSteriaSheet<void>(
              context: context,
              builder: (_) => NightBatchSheet(
                quota: quota,
                mode: mode,
                session: session,
                readOnly: true,
              ),
            );
            if (context.mounted) onRefresh();
          }),
        action('Проверить резерв пилота', onRefresh),
      ],
    );
  }
}

/// Show owner tools only after the current session succeeds against the
/// protected ledger. No role or capability is inferred from local settings.
class OwnerPilotSettings extends StatelessWidget {
  const OwnerPilotSettings({super.key});
  @override
  Widget build(BuildContext context) {
    final session = context.watch<AccountCubit>().state.session;
    return session == null
        ? const SizedBox.shrink()
        : _OwnerPilotEntry(key: ValueKey(session), session: session);
  }
}

class _OwnerPilotEntry extends StatefulWidget {
  const _OwnerPilotEntry({super.key, required this.session});
  final String session;
  @override
  State<_OwnerPilotEntry> createState() => _OwnerPilotEntryState();
}

class _OwnerPilotEntryState extends State<_OwnerPilotEntry> {
  NightPilotQuota? _quota;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final request = ++_request;
    NightPilotQuota? quota;
    try {
      quota = await readNightPilot(widget.session);
    } catch (_) {
      // Failed/denied reads never grant access.
    }
    if (!mounted ||
        request != _request ||
        context.read<AccountCubit>().state.session != widget.session)
      return;
    setState(() => _quota = quota);
  }

  @override
  Widget build(BuildContext context) {
    if (_quota == null ||
        context.watch<AccountCubit>().state.session != widget.session)
      return const SizedBox.shrink();
    return CardAction('Исследовательский пилот', () async {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => _OwnerPilotPage(session: widget.session),
        ),
      );
      if (mounted) _read();
    });
  }
}

class _OwnerPilotPage extends StatefulWidget {
  const _OwnerPilotPage({required this.session});
  final String session;
  @override
  State<_OwnerPilotPage> createState() => _OwnerPilotPageState();
}

class _OwnerPilotPageState extends State<_OwnerPilotPage> {
  NightPilotQuota? _quota;
  bool _loading = true;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _quota = null;
    });
    NightPilotQuota? quota;
    try {
      quota = await readNightPilot(widget.session);
    } catch (_) {
      // A failed check never leaves old balances visible.
    }
    if (!mounted ||
        request != _request ||
        context.read<AccountCubit>().state.session != widget.session)
      return;
    setState(() {
      _loading = false;
      _quota = quota;
    });
  }

  @override
  Widget build(BuildContext context) {
    final same = context.watch<AccountCubit>().state.session == widget.session;
    final quota = same ? _quota : null;
    return Scaffold(
      appBar: AppBar(title: const Text('Исследовательский пилот')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (quota != null)
                  NightPilotPanel.settings(quota: quota, onRefresh: _read)
                else if (same && _loading)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Читаю состояние пилота',
                  )
                else ...[
                  const Text('Сведения пилота недоступны.'),
                  if (same) CardAction('Проверить доступ', _read),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
