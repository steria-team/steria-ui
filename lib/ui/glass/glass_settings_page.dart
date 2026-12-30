import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/app_version.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/version/versions_builder.dart';
import 'package:steriaf/ui/widgets/illustration_stats.dart';
import 'package:steriaf/ui/widgets/reset_illustrations.dart';

import 'glass_surface.dart';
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
      builder: (context, lines, update) => GlassPage(
        title: 'Настройки',
        children: [
          if (update != null) _Update(update),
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
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
          _Group(
            title: 'Рисунки ИИ',
            child: IllustrationStatsBuilder(
              builder: (context, lines, notes) => Column(
                children: [
                  const SizedBox(height: 8),
                  for (final line in lines) _Version(line),
                  if (notes != null)
                    _Item(
                      icon: CupertinoIcons.exclamationmark_circle,
                      title: illustrationNotesTitle,
                      subtitle: 'Последние рисунки с ошибками: '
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
                  onTap: () => _showSheet(context, 'Версия $appVersion', const [
                    'Статистика рисунков ИИ в настройках.',
                    'Кнопка «Обновить» в настройках, '
                        'когда выходит новая версия.',
                    'Вход, чтобы ИИ рисовал новые здания.',
                    'ИИ рисует здания по фотографиям из интернета, '
                        'а карточка показывает ход работы и промпт.',
                    'Переключатель между фотографией и рисунком ИИ.',
                    'Фотографии на карточках из поиска и соседних зданий.',
                    'Версии приложения и сервера и время '
                        'с последнего обновления в настройках.',
                    'Известные здания Петербурга с фотографиями '
                        'на главной странице.',
                    'Приложение меньше нагружает телефон, '
                        'а прокрутка стала легче.',
                    'Новый дизайн из стекла в стиле iOS 27.',
                    'Плавные переходы между экранами.',
                    'Светлая и тёмная темы.',
                    'Настройка прозрачности стекла.',
                    'Прошлый дизайн остался в настройках.',
                  ]),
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
          Text(
            dataCredit,
            textAlign: TextAlign.center,
            style: caption,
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
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      elevation: 0,
      isScrollControlled: true,
      builder: (context) {
        final colors = GlassColors.of(context);
        return SafeArea(
          minimum: const EdgeInsets.all(10),
          child: GlassSurface(
            radius: 36,
            minTint: 0.55,
            padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 5,
                      decoration: BoxDecoration(
                        color: colors.separator,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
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
            ),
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

class _Update extends StatelessWidget {
  const _Update(this.update);

  final UpdateOffer update;

  @override
  Widget build(BuildContext context) {
    final colors = GlassColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: GlassSurface(
        radius: 26,
        blur: false,
        padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    update.title,
                    style: TextStyle(color: colors.label, fontSize: 17),
                  ),
                  if (update.status case final status?)
                    Text(
                      status,
                      style: TextStyle(
                        color: colors.secondaryLabel,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            CupertinoButton(
              color: colors.accent,
              disabledColor: colors.separator,
              borderRadius: BorderRadius.circular(22),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              onPressed: update.onUpdate,
              child: const Text(
                'Обновить',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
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
      title: 'Аккаунт',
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
                    title: 'Войти через ${provider.title}',
                    subtitle: account.problem ?? 'Чтобы ИИ рисовал здания',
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
