import 'package:steriaf/ui/widgets/bird_settings.dart';
import 'package:steriaf/api/owner_http.dart' show publicGuest;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/app_version.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/bloc/onboarding/onboarding_cubit.dart';
import 'package:steriaf/ui/pages/my_drawings_page.dart';
import 'package:steriaf/ui/pages/releases_page.dart';
import 'package:steriaf/ui/version/versions_builder.dart';
import 'package:steriaf/ui/widgets/city_controls.dart';
import 'package:steriaf/ui/widgets/illustration_stats.dart';
import 'package:steriaf/ui/widgets/map_home_switch.dart';
import 'package:steriaf/ui/widgets/motion_settings.dart';
import 'package:steriaf/ui/widgets/my_drawings.dart';
import 'package:steriaf/ui/widgets/night_pilot_panel.dart';
import 'package:steriaf/ui/widgets/owner_expense_settings.dart';
import 'package:steriaf/ui/widgets/reset_illustrations.dart';

import 'adaptive_sheet.dart';
import 'glass_my_drawings_page.dart';
import 'glass_releases_page.dart';
import 'glass_route.dart';
import 'glass_settings_controls.dart';
import 'glass_surface.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';

/// Data-heavy panels are mounted only on their selected subpage.
class GlassSettingsPage extends StatelessWidget {
  const GlassSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<AppearanceCubit>().state;
    final account = context.watch<AccountCubit>().state;
    final cities = context.watch<CityCubit>();
    final colors = GlassColors.of(context);
    return GlassPage(
      title: 'Настройки',
      tabDestination: SteriaDestination.settings,
      titlePrefix: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            'STERIA',
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 2,
              fontWeight: FontWeight.w600,
              color: colors.secondaryLabel,
            ),
          ),
          Flexible(
            child: Text(
              'Настроить под себя',
              textAlign: TextAlign.end,
              style: TextStyle(fontSize: 12, color: colors.secondaryLabel),
            ),
          ),
        ],
      ),
      children: [
        if (account.signedIn || account.providers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: GlassSurface(
              radius: 26,
              blur: false,
              child: _Item(
                key: const ValueKey('settings-open-account'),
                icon: CupertinoIcons.person_crop_circle,
                avatar: true,
                title: account.signedIn ? 'Личный аккаунт' : 'Аккаунт',
                subtitle: account.signedIn
                    ? account.provider == null
                          ? publicGuest ? 'Вы вошли как гость' : 'Вы вошли'
                          : 'Вход через ${account.provider!.title}${publicGuest ? ', гость' : ''}'
                    : 'Войти в Steria',
                onTap: () => SettingsSection.account.open(context),
              ),
            ),
          ),
        _Group(
          title: 'Приложение',
          child: _Rows([
            if (cities.showControls || appearance.mapHome)
              const MapHomeSwitch(),
            if (!publicGuest) const BirdSettingsEntry(),
            _link(
              context,
              SettingsSection.appearance,
              CupertinoIcons.square_lefthalf_fill,
              '${_themeName(appearance.themeMode)} · Liquid Glass',
            ),
            _link(
              context,
              SettingsSection.map,
              CupertinoIcons.map,
              glassMapStyleName(appearance.mapStyle),
            ),
            _link(
              context,
              SettingsSection.research,
              CupertinoIcons.sparkles,
              cities.enabled
                  ? cities.accuracy.title
                  : 'Прежний режим Петербурга',
            ),
            if (!publicGuest) _Item(
              key: const ValueKey('settings-open-drawings'),
              icon: CupertinoIcons.paintbrush,
              title: myDrawingsTitle,
              subtitle: account.signedIn
                  ? 'Готовые и в работе'
                  : 'Войдите, чтобы увидеть рисунки',
              onTap: () => account.signedIn
                  ? GlassMyDrawingsPage.open(context)
                  : SettingsSection.account.open(context),
            ),
          ]),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The app mounts this page inside OwnerAccessGate. Subpanels still
            // validate their own current backend permissions before showing data.
            if (account.signedIn && !publicGuest)
              _Group(
                title: 'Для владельца',
                child: _link(
                  context,
                  SettingsSection.management,
                  CupertinoIcons.slider_horizontal_3,
                  'Расходы, эксперименты и журналы',
                ),
              ),
            _Group(
              child: _link(
                context,
                SettingsSection.about,
                CupertinoIcons.question_circle,
                publicGuest ? 'Что нового · Версии' : 'Как пользоваться · Что нового',
              ),
            ),
          ],
        ),
        Text(
          'Steria · $appVersion',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: colors.secondaryLabel),
        ),
      ],
    );
  }
}

enum SettingsSection {
  appearance('Оформление'),
  map('Карта и города'),
  research('Поиск сведений'),
  management('Управление'),
  account('Аккаунт'),
  about('Помощь и о Steria'),
  expenses('Расходы и лимиты'),
  automatic('Автоматическое дополнение'),
  experiments('Эксперименты'),
  logs('Журналы'),
  drawingStats('Рисунки ИИ'),
  searchHistory('Ход поиска');

  const SettingsSection(this._title);

  final String _title;
  String get title =>
      this == research && publicGuest ? 'Точность сведений' : _title;
  String get key => this == drawingStats ? 'drawing-stats' : name;

  Future<void> open(BuildContext context) =>
    Navigator.of(context).push(
      GlassRoute<void>(
        settings: RouteSettings(name: '/settings/$key'),
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        builder: (context) {
          Widget page = _SettingsSectionPage(section: this);
          // Data panels gate their first GET on the settings destination.
          // Scope it to this route so the old tab selection stays intact.
          if (context.read<AppearanceCubit>().state.mapHome) {
            page = BlocProvider(
              create: (_) => NavigatorBloc(initialDestination: SteriaDestination.settings),
              child: page,
            );
          }
          final theme = Theme.of(context);
          // The map also opens these lazy sections from the Classic shell.
          if (theme.extension<GlassColors>() != null) return page;
          return Theme(data: glassThemeData(theme.brightness), child: page);
        },
      ),
    );
}

String _themeName(ThemeMode mode) => switch (mode) {
  ThemeMode.system => 'Авто',
  ThemeMode.light => 'Светлая',
  ThemeMode.dark => 'Тёмная',
};

Widget _link(
  BuildContext context,
  SettingsSection section,
  IconData icon, [
  String? subtitle,
]) => _Item(
  key: ValueKey('settings-open-${section.key}'),
  icon: icon,
  title: section.title,
  subtitle: subtitle,
  onTap: () => section.open(context),
);

class _SettingsSectionPage extends StatelessWidget {
  const _SettingsSectionPage({required this.section});
  final SettingsSection section;

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
    },
    child: Actions(
      actions: {
        DismissIntent: CallbackAction<DismissIntent>(
          onInvoke: (_) {
            Navigator.maybePop(context);
            return null;
          },
        ),
      },
      child: Focus(
        autofocus: true,
        child: GlassBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: GlassPage(
              title: section.title,
              backLabel: switch (section) {
                SettingsSection.appearance ||
                SettingsSection.map ||
                SettingsSection.research ||
                SettingsSection.management ||
                SettingsSection.account ||
                SettingsSection.about => 'Настройки',
                _ => 'Назад',
              },
              onBack: () => Navigator.maybePop(context),
              children: _children(context),
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _children(BuildContext context) {
    final appearance = context.watch<AppearanceCubit>();
    final cities = context.watch<CityCubit>();
    final signedIn = context.watch<AccountCubit>().state.signedIn;
    // A guest only reads; the server refuses these panels as well.
    if (publicGuest && const {
      SettingsSection.management, SettingsSection.expenses, SettingsSection.automatic,
      SettingsSection.experiments, SettingsSection.logs, SettingsSection.drawingStats,
      SettingsSection.searchHistory,
    }.contains(section)) {
      return const [];
    }
    switch (section) {
      case SettingsSection.appearance:
        return [
          const _Group(
            title: 'Тема',
            child: Padding(
              padding: EdgeInsets.all(14),
              child: GlassThemeSettings(),
            ),
          ),
          const _Group(
            title: 'Дизайн',
            child: Padding(
              padding: EdgeInsets.all(16),
              child: GlassDesignSettings(),
            ),
          ),
          if (appearance.state.design == AppDesign.glass)
            _Group(
              title: 'Плотность стекла',
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Плотность ${(appearance.state.glassTint * 100).round()}%',
                      style: TextStyle(
                        color: GlassColors.of(context).secondaryLabel,
                        fontSize: 13,
                      ),
                    ),
                    Semantics(
                      label: 'Плотность стекла',
                      child: CupertinoSlider(
                        key: const ValueKey('settings-glass-tint'),
                        value: appearance.state.glassTint,
                        activeColor: GlassColors.of(context).accent,
                        onChanged: appearance.setGlassTint,
                        onChangeEnd: (_) => appearance.saveGlassTint(),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _caption(context, 'Прозрачнее'),
                        _caption(context, 'Плотнее'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          const _Group(title: 'Движение', child: MotionSettings()),
        ];
      case SettingsSection.map:
        return [
          const GlassMapStylePreview(),
          const SizedBox(height: 22),
          const _Group(
            title: 'Стиль карты',
            bare: true,
            child: GlassMapStyleSettings(),
          ),
          const _Group(
            title: 'Города',
            child: _Rows([CityModeSwitch(), MetropolisesSwitch()]),
          ),
        ];
      case SettingsSection.research:
        return [
          if (cities.enabled) ...[
            const _Group(
              title: 'Точность сведений',
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: ResearchAccuracySettings(
                  forceVisible: true,
                  verticalChoices: true,
                ),
              ),
            ),
            if (!publicGuest) const _Group(
              title: 'Дополнительные сведения',
              child: HiddenTreasuresSwitch(),
            ),
          ] else ...[
            _Group(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Text(
                  'Настройки точности и «Спрятанные сокровища» доступны в новом режиме городов и карты.',
                  style: TextStyle(
                    color: GlassColors.of(context).secondaryLabel,
                  ),
                ),
              ),
            ),
            _Group(
              child: _link(
                context,
                SettingsSection.map,
                CupertinoIcons.map,
                'Изменить режим',
              ),
            ),
          ],
          if (signedIn && !publicGuest)
            _Group(
              child: _link(
                context,
                SettingsSection.automatic,
                CupertinoIcons.sparkles,
                'Сведения, рисунки и общий бюджет',
              ),
            ),
        ];
      case SettingsSection.management:
        return [
          if (signedIn) ...[
            _Group(
              title: 'Расходы и работа ИИ',
              child: _Rows([
                _link(
                  context,
                  SettingsSection.expenses,
                  CupertinoIcons.creditcard,
                  'Оценка, резерв и история обращений',
                ),
                _link(
                  context,
                  SettingsSection.automatic,
                  CupertinoIcons.sparkles,
                  'Сведения, рисунки и общий бюджет',
                ),
                _link(
                  context,
                  SettingsSection.drawingStats,
                  CupertinoIcons.paintbrush,
                  'Статистика и управление рисунками',
                ),
              ]),
            ),
            _Group(
              title: 'Исследование',
              child: _Rows([
                _link(
                  context,
                  SettingsSection.experiments,
                  CupertinoIcons.lab_flask,
                  'Пилоты и проверка фотографий',
                ),
                _link(
                  context,
                  SettingsSection.logs,
                  CupertinoIcons.clock,
                  'Ход поиска и ошибки рисунков',
                ),
              ]),
            ),
          ] else
            _signInMessage(context),
        ];
      case SettingsSection.expenses:
      case SettingsSection.searchHistory:
        return [
          OwnerExpenseSettings(
            content: OwnerSettingsContent.expenses,
            initiallyExpandHistory: section == SettingsSection.searchHistory,
          ),
        ];
      case SettingsSection.automatic:
        return const [
          OwnerExpenseSettings(content: OwnerSettingsContent.automatic),
        ];
      case SettingsSection.experiments:
        return const [
          OwnerPilotSettings(),
          SizedBox(height: 16),
          OwnerExpenseSettings(content: OwnerSettingsContent.experiments),
        ];
      case SettingsSection.logs:
        return [
          if (signedIn) ...[
            _Group(
              child: _link(
                context,
                SettingsSection.searchHistory,
                CupertinoIcons.clock,
                'Откройте поиск в истории обращений',
              ),
            ),
            IllustrationStatsBuilder(
              builder: (context, lines, notes) => _Group(
                child: _Item(
                  icon: CupertinoIcons.exclamationmark_circle,
                  title: illustrationNotesTitle,
                  subtitle: 'Журнал генерации рисунков',
                  onTap: () =>
                      showIllustrationNotes(context, notes ?? const []),
                ),
              ),
            ),
          ] else
            _signInMessage(context),
        ];
      case SettingsSection.drawingStats:
        return [
          IllustrationStatsBuilder(
            builder: (context, lines, notes) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Group(
                  title: 'Статистика',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      children: [for (final line in lines) _Version(line)],
                    ),
                  ),
                ),
                if (signedIn)
                  _Group(
                    child: _Item(
                      icon: CupertinoIcons.paintbrush,
                      title: myDrawingsTitle,
                      onTap: () => appearance.state.design == AppDesign.glass
                          ? GlassMyDrawingsPage.open(context)
                          : MyDrawingsPage.open(context),
                    ),
                  ),
                if (notes != null)
                  _Group(
                    child: _Item(
                      icon: CupertinoIcons.exclamationmark_circle,
                      title: illustrationNotesTitle,
                      subtitle: 'Журнал генерации',
                      onTap: () => showIllustrationNotes(context, notes),
                    ),
                  ),
                if (signedIn)
                  _Group(
                    child: _Item(
                      icon: CupertinoIcons.trash,
                      title: resetIllustrationsTitle,
                      subtitle: 'Для владельца, нужен код',
                      destructive: true,
                      onTap: () => resetIllustrations(context),
                    ),
                  ),
              ],
            ),
          ),
        ];
      case SettingsSection.account:
        final account = context.watch<AccountCubit>();
        return [
          if (account.state.signedIn)
            _Group(
              child: _Item(
                icon: CupertinoIcons.person_crop_circle,
                title: 'Выйти',
                destructive: true,
                subtitle: account.state.provider == null
                    ? publicGuest ? 'Вы вошли как гость' : 'Вы вошли в Steria'
                    : 'Вы вошли через ${account.state.provider!.title}${publicGuest ? ' как гость' : ''}',
                onTap: account.signOut,
              ),
            )
          else if (account.state.providers.isNotEmpty)
            _Group(
              child: _Rows([
                for (final provider in account.state.providers)
                  _Item(
                    icon: CupertinoIcons.person_crop_circle,
                    title: 'Войти через ${provider.title}',
                    subtitle: account.state.problem,
                    onTap: () => account.signIn(provider),
                  ),
              ]),
            )
          else
            Padding(
              padding: const EdgeInsets.all(18),
              child: Text(
                account.state.problem ??
                    'Вход сейчас недоступен. Попробуйте позже.',
              ),
            ),
        ];
      case SettingsSection.about:
        return [
          _Group(
            child: _Rows([
              if (!publicGuest) _Item(
                icon: CupertinoIcons.question_circle,
                title: 'Как пользоваться',
                onTap: () => context.read<OnboardingCubit>().open(),
              ),
              _Item(
                icon: CupertinoIcons.sparkles,
                title: 'Что нового?',
                onTap: () => appearance.state.design == AppDesign.glass
                    ? GlassReleasesPage.open(context)
                    : ReleasesPage.open(context),
              ),
              _Item(
                icon: CupertinoIcons.person_2,
                title: 'Кто мы?',
                onTap: () => _about(context),
              ),
            ]),
          ),
          VersionsBuilder(
            builder: (context, lines) => _Group(
              title: 'Версии',
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [for (final line in lines) _Version(line)],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              dataCredit,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: GlassColors.of(context).secondaryLabel,
                fontSize: 13,
              ),
            ),
          ),
        ];
    }
  }
}

Widget _signInMessage(BuildContext context) => _Group(
  child: _link(
    context,
    SettingsSection.account,
    CupertinoIcons.person_crop_circle,
    'Войдите в аккаунт владельца',
  ),
);

Widget _caption(BuildContext context, String text) => Flexible(
  child: Text(
    text,
    style: TextStyle(
      color: GlassColors.of(context).secondaryLabel,
      fontSize: 13,
    ),
  ),
);

void _about(BuildContext context) => showSteriaSheet<void>(
  context: context,
  builder: (context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Кто мы?',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        Text(
          'Steria рассказывает о домах: введите адрес и узнайте архитектора, год постройки и стиль здания.',
          style: TextStyle(fontSize: 17, color: GlassColors.of(context).label),
        ),
      ],
    ),
  ),
);

class _Group extends StatelessWidget {
  const _Group({this.title, required this.child, this.bare = false});
  final String? title;
  final Widget child;
  final bool bare;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 9),
            child: Semantics(
              // Keep a heading separate from an adjacent single control.
              container: true,
              header: true,
              child: Text(
                title!,
                style: TextStyle(
                  color: GlassColors.of(context).secondaryLabel,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        bare ? child : GlassSurface(radius: 26, blur: false, child: child),
      ],
    ),
  );
}

class _Rows extends StatelessWidget {
  const _Rows(this.children);
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0)
          Padding(
            padding: const EdgeInsets.only(left: 52, right: 16),
            child: Container(
              height: .5,
              color: GlassColors.of(context).separator,
            ),
          ),
        children[i],
      ],
    ],
  );
}

class _Item extends StatelessWidget {
  const _Item({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.avatar = false,
    this.destructive = false,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final bool avatar, destructive;
  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    final accent = destructive
        ? CupertinoColors.systemRed.resolveFrom(context)
        : colors.accent;
    return Pressable(
      onTap: onTap,
      scale: 1,
      highlight: true,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 17,
          vertical: avatar ? 16 : 13,
        ),
        child: Row(
          children: [
            if (avatar)
              Container(
                width: 43,
                height: 43,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.accent.withValues(alpha: .12),
                ),
                child: Icon(icon, size: 27, color: accent),
              )
            else
              Icon(icon, size: 22, color: accent),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: destructive ? accent : colors.label,
                      fontSize: avatar ? 17 : 16,
                      height: 1.3,
                      fontWeight: avatar ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                  if (subtitle case final text?) ...[
                    const SizedBox(height: 4),
                    Text(
                      text,
                      style: TextStyle(
                        color: colors.secondaryLabel,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              CupertinoIcons.chevron_forward,
              size: 13,
              color: colors.secondaryLabel,
            ),
          ],
        ),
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
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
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
            if (line.version case final version?) ...[
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  version,
                  textAlign: TextAlign.end,
                  style: TextStyle(color: colors.secondaryLabel, fontSize: 17),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
