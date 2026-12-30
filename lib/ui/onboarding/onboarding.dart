import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/onboarding/onboarding_cubit.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';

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

typedef _Step = ({
  String title,
  String body,
  String asset,
  String imageLabel,
  bool photoCredit,
});

class _OnboardingTourState extends State<_OnboardingTour> {
  static const List<_Step> _steps = [
    (
      asset: 'building.webp',
      imageLabel: 'Год постройки 1818–1858, стиль Классицизм.',
      photoCredit: false,
      title: 'Узнайте историю здания',
      body:
          'Введите адрес или выберите интересный дом на главной. '
          'В карточке — год постройки, архитектурный стиль и назначение, '
          'если они известны.',
    ),
    (
      asset: 'architect.webp',
      imageLabel: 'Синяя ссылка «Монферран О.» со стрелкой.',
      photoCredit: false,
      title: 'Познакомьтесь с архитекторами',
      body:
          'Откройте имя архитектора в карточке, чтобы узнать о нём '
          'больше и увидеть другие здания, которые он спроектировал.',
    ),
    (
      asset: 'switch.webp',
      imageLabel: 'Переключатель изображения: Фото, ИИ и ИИ Бета.',
      photoCredit: true,
      title: 'Посмотрите на дом по-новому',
      body:
          'Переключайтесь между настоящей фотографией и рисунком ИИ, '
          'в том числе экспериментальным вариантом «ИИ Бета». Рисунки '
          'могут содержать неточности; для создания нового может понадобиться вход.',
    ),
    (
      asset: 'nearby.webp',
      imageLabel: 'Нумерованные карточки ближайших зданий с расстояниями.',
      photoCredit: false,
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
    final glass = theme.extension<GlassColors>();
    final last = _index == _steps.length - 1;
    final label = glass?.label ?? colors.onSurface;
    final secondary = glass?.secondaryLabel ?? colors.onSurfaceVariant;
    final accent = glass?.accent ?? colors.primary;
    final dark = theme.brightness == Brightness.dark;
    final compact = MediaQuery.sizeOf(context).height < 600;
    final description = Text(
      step.body,
      style: theme.textTheme.bodyLarge?.copyWith(color: label),
    );
    final asset = dark ? 'dark-${step.asset}' : step.asset;
    void forward() => last ? _close() : setState(() => _index++);

    final content = Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              height: 4,
              width: 36,
              decoration: BoxDecoration(
                color: glass?.separator ?? colors.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Знакомство со Steria • ${_index + 1} из ${_steps.length}',
            style: theme.textTheme.labelLarge?.copyWith(color: secondary),
          ),
          const SizedBox(height: 8),
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(
              step.title,
              style: theme.textTheme.headlineSmall?.copyWith(
                color: label,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (!compact) ...[const SizedBox(height: 10), description],
          const SizedBox(height: 16),
          Semantics(
            image: true,
            label: step.imageLabel,
            child: ExcludeSemantics(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: glass?.edge ?? colors.outlineVariant,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(17),
                  child: Image.asset(
                    'lib/data/onboarding/$asset',
                    key: ValueKey('onboarding-image-$_index'),
                    fit: BoxFit.contain,
                    width: double.infinity,
                    filterQuality: FilterQuality.high,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          ),
          if (glass == null || step.photoCredit) ...[
            const SizedBox(height: 6),
            Text(
              [
                if (glass == null) 'Пример нового дизайна',
                if (step.photoCredit) 'Фото: Florstein · CC BY-SA 4.0',
              ].join(' · '),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: secondary),
            ),
          ],
          if (compact) ...[const SizedBox(height: 10), description],
        ],
      ),
    );
    final controls = Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (glass != null)
            ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _steps.length; i++)
                    AnimatedContainer(
                      duration: GlassMotion.of(context, 210),
                      curve: GlassMotion.curve,
                      width: i == _index ? 19 : 7,
                      height: 7,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: i == _index ? accent : glass.separator,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
            )
          else
            LinearProgressIndicator(value: (_index + 1) / _steps.length),
          const SizedBox(height: 16),
          if (glass != null)
            Pressable(
              onTap: forward,
              child: GlassSurface(
                radius: 24,
                minTint: 0.65,
                shadow: false,
                blur: false,
                child: SizedBox(
                  height: 48,
                  child: Center(
                    child: Text(
                      last ? 'Начать' : 'Далее',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ),
                ),
              ),
            )
          else
            FilledButton(
              onPressed: forward,
              child: Text(last ? 'Начать' : 'Далее'),
            ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              if (_index > 0)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: accent),
                  onPressed: () => setState(() => _index--),
                  child: const Text('Назад'),
                ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: accent),
                onPressed: _close,
                child: const Text('Пропустить'),
              ),
            ],
          ),
        ],
      ),
    );
    // Leave navigation within reach even when the content must scroll on
    // small screens or with enlarged text.
    final scrolling = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            key: ValueKey('onboarding-scroll-$_index'),
            child: glass == null || MediaQuery.disableAnimationsOf(context)
                ? content
                : TweenAnimationBuilder<double>(
                    key: ValueKey('onboarding-transition-$_index'),
                    tween: Tween(begin: .65, end: 1),
                    duration: GlassMotion.of(context, 180),
                    builder: (_, opacity, child) =>
                        Opacity(opacity: opacity, child: child),
                    child: content,
                  ),
          ),
        ),
        controls,
      ],
    );
    return Material(
      color: glass != null
          ? Colors.black.withValues(alpha: 0.17)
          : colors.scrim.withValues(alpha: 0.55),
      child: SafeArea(
        minimum: const EdgeInsets.all(12),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: glass != null
                ? GlassSurface(radius: 36, minTint: 0.78, child: scrolling)
                : Material(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(28),
                    clipBehavior: Clip.antiAlias,
                    child: scrolling,
                  ),
          ),
        ),
      ),
    );
  }
}
