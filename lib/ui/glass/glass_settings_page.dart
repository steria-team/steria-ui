import 'package:steriaf/api/owner_http.dart' show publicGuest;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/app_version.dart';
import 'package:steriaf/ui/widgets/motion_settings.dart';
import 'package:steriaf/ui/widgets/map_style_settings.dart';
import 'package:steriaf/ui/widgets/owner_expense_settings.dart';
import 'package:steriaf/ui/widgets/night_pilot_panel.dart';
import 'package:steriaf/ui/widgets/city_controls.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/bloc/onboarding/onboarding_cubit.dart';
import 'package:steriaf/ui/version/versions_builder.dart';
import 'package:steriaf/ui/widgets/illustration_stats.dart';
import 'package:steriaf/ui/widgets/my_drawings.dart';
import 'package:steriaf/ui/widgets/reset_illustrations.dart';

import 'glass_my_drawings_page.dart';
import 'glass_releases_page.dart';
import 'glass_surface.dart';
import 'adaptive_sheet.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';

class GlassSettingsPage extends StatelessWidget {
  const GlassSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    final cubit = context.read<AppearanceCubit>();
    final appearance = context.watch<AppearanceCubit>().state;
    final caption = TextStyle(color: colors.secondaryLabel, fontSize: 13);

    return VersionsBuilder(
      builder: (context, lines) => GlassPage(
        title: 'Настройки',
        tabDestination: SteriaDestination.settings,
        children: [
          _Group(
            title: 'Тема',
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: GlassSegments<ThemeMode>(
                options: const {
                  ThemeMode.system: 'Авто',
                  ThemeMode.light: 'Светлая',
                  ThemeMode.dark: 'Тёмная',
                },
                value: appearance.themeMode,
                onChanged: cubit.setThemeMode,
              ),
            ),
          ),
          _Group(title: 'Стиль карты', child: MapStyleSettings()),
          _Group(
            title: 'Стекло',
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    label: 'Плотность стекла',
                    child: CupertinoSlider(
                      value: appearance.glassTint,
                      activeColor: colors.accent,
                      onChanged: cubit.setGlassTint,
                      onChangeEnd: (_) => cubit.saveGlassTint(),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 8, runSpacing: 4,
                      children: [
                        Text('Прозрачнее', style: caption),
                        Text('Плотнее', style: caption),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          _Group(
            title: 'Дизайн',
            child: _Item(
              icon: CupertinoIcons.arrow_uturn_left,
              title: 'Вернуть прошлый дизайн',
              subtitle: 'Новый можно снова включить в настройках',
              onTap: () => cubit.setDesign(AppDesign.classic),
            ),
          ),
          const _Account(),
          if (!publicGuest) const OwnerExpenseSettings(),
          if (!publicGuest) _Group(
            title: 'Рисунки ИИ',
            child: IllustrationStatsBuilder(
              builder: (context, lines, notes) => Column(
                children: [
                  if (context.watch<AccountCubit>().state.signedIn)
                    _Item(
                      icon: CupertinoIcons.paintbrush,
                      title: myDrawingsTitle,
                      subtitle: 'Что рисуется сейчас и что готово',
                      onTap: () => GlassMyDrawingsPage.open(context),
                    )
                  else
                    const SizedBox(height: 8),
                  for (final line in lines) _Version(line),
                  if (notes != null)
                    _Item(
                      icon: CupertinoIcons.exclamationmark_circle,
                      title: illustrationNotesTitle,
                      subtitle:
                          'Журнал генерации · недавних заметок: '
                          '${notes.length}',
                      onTap: () => showIllustrationNotes(context, notes),
                    ),
                  _Item(
                    icon: CupertinoIcons.trash,
                    title: resetIllustrationsTitle,
                    subtitle: 'Для владельца, нужен код',
                    onTap: () => resetIllustrations(context),
                  ),
                ],
              ),
            ),
          ),
          if (!publicGuest) const OwnerPilotSettings(),
          _Group(
            title: 'О приложении',
            child: Column(
              children: [
                _Item(
                  icon: CupertinoIcons.person_2,
                  title: 'Кто мы?',
                  onTap: () => _showSheet(context, 'Кто мы?', const [
                    'Steria рассказывает о домах: введите адрес и узнайте '
                        'архитектора, год постройки и стиль здания.',
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 54),
                  child: Container(height: 0.5, color: colors.separator),
                ),
                _Item(
                  icon: CupertinoIcons.sparkles,
                  title: 'Что нового?',
                  onTap: () => GlassReleasesPage.open(context),
                ),
              ],
            ),
          ),
          _Group(
            title: 'Версии',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [for (final line in lines) _Version(line)],
              ),
            ),
          ),
          if (context.watch<CityCubit>().available ||
              !context.watch<CityCubit>().enabled)
            _Group(
              title: 'Города и карта',
              child: Column(
                children: [
                  const CityModeSwitch(),
                  const MetropolisesSwitch(),
                  if (!publicGuest) const HiddenTreasuresSwitch(),
                  const ResearchAccuracySettings(),
                ],
              ),
            ),
          Text(dataCredit, textAlign: TextAlign.center, style: caption),
          const _Group(title: 'Движение', child: MotionSettings()),
          if (!publicGuest) _Group(
            title: 'Помощь',
            child: _Item(
              icon: CupertinoIcons.question_circle,
              title: 'Как пользоваться',
              onTap: () => context.read<OnboardingCubit>().open(),
            ),
          ),
        ],
      ),
    );
  }

  static void _showSheet(
    BuildContext context,
    String title,
    List<String> lines,
  ) {
    showSteriaSheet<void>(
      context: context,
      builder: (context) {
        final colors = GlassColors.of(context);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: colors.label,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
              for (final line in lines)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    line,
                    style: TextStyle(color: colors.label, fontSize: 17),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: Text(
              title,
              style: TextStyle(
                color: GlassColors.of(context).secondaryLabel,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          GlassSurface(radius: 26, blur: false, child: child),
        ],
      ),
    );
  }
}

/// Hidden while the backend needs no sign-in.
class _Account extends StatelessWidget {
  const _Account();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<AccountCubit>();
    final account = context.watch<AccountCubit>().state;
    if (account.providers.isEmpty && !account.signedIn) {
      return const SizedBox.shrink();
    }
    return _Group(
      title: publicGuest ? 'Доступ владельца' : 'Аккаунт',
      child: account.signedIn
          ? _Item(
              icon: CupertinoIcons.person_crop_circle_badge_xmark,
              title: 'Выйти',
              subtitle: switch (account.provider) {
                final provider? => 'Вы вошли через ${provider.title}',
                null => 'Вы вошли',
              },
              onTap: cubit.signOut,
            )
          : Column(
              children: [
                for (final provider in account.providers)
                  _Item(
                    icon: CupertinoIcons.person_crop_circle,
                    title: publicGuest ? 'Вход владельца через ${provider.title}' : 'Войти через ${provider.title}',
                    subtitle: account.problem ?? (publicGuest ? 'Обычный просмотр доступен без входа' : 'Чтобы ИИ рисовал здания'),
                    onTap: () => cubit.signIn(provider),
                  ),
              ],
            ),
    );
  }
}

class _Version extends StatelessWidget {
  const _Version(this.line);

  final VersionLine line;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.title,
                    style: TextStyle(color: colors.label, fontSize: 17),
                  ),
                  if (line.updated.isNotEmpty)
                    Text(
                      line.updated,
                      style: TextStyle(
                        color: colors.secondaryLabel,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
            if (line.version case final version?)
              Text(
                version,
                style: TextStyle(color: colors.secondaryLabel, fontSize: 17),
              ),
          ],
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return Pressable(
      onTap: onTap,
      scale: 1,
      highlight: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        child: Row(
          children: [
            Icon(icon, size: 22, color: colors.accent),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(color: colors.label, fontSize: 17),
                  ),
                  if (subtitle case final text?)
                    Text(
                      text,
                      style: TextStyle(
                        color: colors.secondaryLabel,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
            Icon(
              CupertinoIcons.chevron_forward,
              size: 16,
              color: colors.secondaryLabel,
            ),
          ],
        ),
      ),
    );
  }
}
