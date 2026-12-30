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
        else if (!quota.contains(city, feature))
          const Text('Объект не входит в выборку пилота.')
        else ...[
          const ResearchAccuracySettings(forceVisible: true),
          if (quota.attempts.containsKey('$city/$feature/${mode.name}'))
            const Text('Попытка с этой точностью уже зарезервирована.'),
          if (quota.busy) const Text('Выполняется другой запрос пилота.'),
          if (quota.searchReserved + 4000 > quota.searchLimit)
            const Text('Бюджет поиска исчерпан.'),
          if (canResearch)
            action('Поиск Яндекса · ${mode.title} (резерв 4 ₽)', onStart),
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
