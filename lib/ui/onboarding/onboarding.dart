import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/onboarding/onboarding_cubit.dart';

/// Inside the existing navigator area (not a second navigator), so the
/// update banner is still reachable and closing never changes the route.
class OnboardingGate extends StatelessWidget {
  const OnboardingGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final open = context.watch<OnboardingCubit>().state;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: open,
          child: ExcludeSemantics(
            excluding: open,
            child: IgnorePointer(ignoring: open, child: child),
          ),
        ),
        if (open) const _OnboardingTour(key: ValueKey('onboarding-tour')),
      ],
    );
  }
}

class _OnboardingTour extends StatefulWidget {
  const _OnboardingTour({super.key});

  @override
  State<_OnboardingTour> createState() => _OnboardingTourState();
}

typedef _Step = ({IconData icon, String title, String body});

class _OnboardingTourState extends State<_OnboardingTour> {
  static const List<_Step> _steps = [
    (
      icon: Icons.search_rounded,
      title: 'Узнайте историю здания',
      body:
          'Введите адрес или выберите интересный дом на главной. '
          'В карточке — год постройки, архитектурный стиль и назначение, '
          'если они известны.',
    ),
    (
      icon: Icons.apartment_rounded,
      title: 'Познакомьтесь с архитекторами',
      body:
          'Откройте имя архитектора в карточке, чтобы узнать о нём '
          'больше и увидеть другие здания, которые он спроектировал.',
    ),
    (
      icon: Icons.auto_awesome_rounded,
      title: 'Посмотрите на дом по-новому',
      body:
          'Переключайтесь между настоящей фотографией и рисунком ИИ, '
          'в том числе экспериментальным вариантом «ИИ Бета». Рисунки '
          'могут содержать неточности; для создания нового может понадобиться вход.',
    ),
    (
      icon: Icons.map_outlined,
      title: 'Исследуйте город',
      body:
          'Смотрите ближайшие здания на карте в карточке. '
          'Переходите к другим домам и сверяйтесь с доступными '
          'источниками, чтобы узнавать город глубже.',
    ),
  ];

  int _index = 0;

  void _close() => context.read<OnboardingCubit>().closeTour();

  @override
  Widget build(BuildContext context) {
    final step = _steps[_index];
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final last = _index == _steps.length - 1;
    return Material(
      color: colors.scrim.withValues(alpha: 0.55),
      child: SafeArea(
        minimum: const EdgeInsets.all(12),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Material(
              color: colors.surface,
              borderRadius: BorderRadius.circular(28),
              clipBehavior: Clip.antiAlias,
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          height: 4,
                          width: 36,
                          decoration: BoxDecoration(
                            color: colors.outlineVariant,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Icon(
                            step.icon,
                            size: 38,
                            color: colors.onPrimaryContainer,
                            semanticLabel: step.title,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Знакомство со Steria • ${_index + 1} из ${_steps.length}',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Semantics(
                        header: true,
                        liveRegion: true,
                        child: Text(
                          step.title,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(step.body, style: theme.textTheme.bodyLarge),
                      const SizedBox(height: 24),
                      LinearProgressIndicator(
                        value: (_index + 1) / _steps.length,
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: last
                            ? _close
                            : () => setState(() => _index++),
                        child: Text(last ? 'Начать' : 'Далее'),
                      ),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          if (_index > 0)
                            TextButton(
                              onPressed: () => setState(() => _index--),
                              child: const Text('Назад'),
                            ),
                          TextButton(
                            onPressed: _close,
                            child: const Text('Пропустить'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
