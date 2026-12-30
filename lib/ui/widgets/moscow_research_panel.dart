import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

import 'research_desk.dart';

/// Owner-only explicit Moscow pilot. The surrounding card owns the job
/// lifecycle so polling continues when the scroll view disposes this panel.
class MoscowResearchPanel extends StatelessWidget {
  const MoscowResearchPanel({
    super.key,
    required this.house,
    required this.detail,
    required this.quota,
    required this.quotaChecking,
    required this.submitting,
    required this.unknown,
    required this.paused,
    required this.eligible,
    required this.onStart,
    required this.onCheck,
    required this.onQuota,
    required this.deskKey,
    this.error,
  });
  final HouseData house;
  final FeatureDetail detail;
  final ResearchQuota? quota;
  final bool quotaChecking, submitting, unknown, paused, eligible;
  final String? error;
  final VoidCallback onStart, onCheck, onQuota;
  final GlobalKey deskKey;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    final account = context.watch<AccountCubit>();
    final running = detail.moscowResearchRunning;
    final active = submitting || running || unknown;
    final owner = quota?.moscowManagedRetrievalAvailable == true;
    Widget action(String title, VoidCallback tap) => colors == null
        ? OutlinedButton(onPressed: tap, child: Text(title))
        : Pressable(
            onTap: tap,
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
      key: const ValueKey('moscow-research-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        const Text(
          'Управляемый поиск',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const Text(
          'Экспериментальный поиск · строгая проверка источников. Уже известные факты сохраняются; на попытку резервируется 3 ₽.',
        ),
        if (active)
          ResearchDesk(
            key: deskKey,
            stage: submitting ? '' : detail.stage,
            algorithm: 'managed',
            awaitingStart: submitting || unknown,
            active: !paused && (submitting || running),
            label: submitting
                ? 'Отправляю запрос…'
                : unknown
                ? 'Запуск не подтверждён'
                : null,
          ),
        if (error != null) Text(error!),
        if ((unknown && !submitting) || paused || error != null)
          action('Проверить состояние поиска', onCheck),
        if (!active && !account.state.signedIn) ...[
          const Text('Поиск пока доступен только владельцу после входа.'),
          if (detail.managedRefreshAvailable)
            for (final provider in account.state.providers)
              action(
                'Войти через ${provider.title}',
                () => account.signIn(provider, house: house.signInTarget),
              ),
        ] else if (account.state.signedIn && quotaChecking)
          const Text('Проверяю доступ к пилоту…')
        else if (account.state.signedIn && !owner && !active) ...[
          const Text(
            'Управляемый поиск пока недоступен для этой учётной записи.',
          ),
          action('Проверить доступ', onQuota),
        ] else if (owner) ...[
          Text('Осталось объектов в пилоте: ${quota!.moscowPilotRemaining}'),
          if (quota!.moscowPilotReservedMilliRub case final reserved?)
            Text(
              'Зарезервировано: ${(reserved / 1000).toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '').replaceAll('.', ',')} ₽ (не фактические расходы)',
            ),
          if (quota!.moscowPilotReservedMilliRub == null) ...[
            const Text('Не удалось проверить общий бюджет пилота.'),
            action('Проверить доступ', onQuota),
          ],
          if ((quota!.moscowPilotReservedMilliRub ?? 0) + 3000 > 40000)
            const Text('Недостаточно свободного бюджета для поиска сведений.'),

          if (quota!.moscowPilotRemaining == 0)
            const Text('Лимит Московского пилота исчерпан.'),
          if (quota!.busy && !active) ...[
            const Text('Сейчас выполняются другие исследования.'),
            action('Проверить доступ', onQuota),
          ],
          if (!active && !detail.managedRefreshAvailable)
            Text(switch (detail.reason) {
              'moscow_not_in_pilot' =>
                'Этот объект не входит в ограниченную выборку пилота.',
              'moscow_pilot_already_used' =>
                'Этот объект уже использовал попытку пилота.',
              'unidentified_building' || 'ambiguous_building' =>
                'Здание нельзя однозначно определить по номерному адресу.',
              _ => 'Новая попытка для этого объекта пока недоступна.',
            }),
        ],
        if (!active &&
            detail.researchAlgorithm == 'managed' &&
            detail.researchScope == 'building')
          Text(switch (detail.status) {
            'known' || 'partial' => 'Результат сохранён. Сверенные и конфликтующие источники показаны отдельно.',
            'not_found' => 'Дополнительные подтверждённые сведения не найдены.',
            'failed' =>
              'Поиск не завершился успешно. Уже известные сведения сохранены.',
            _ => 'Сведения из открытых источников остаются доступны.',
          }),
        if (eligible && !active) action('Поиск сведений', onStart),
      ],
    );
  }
}
