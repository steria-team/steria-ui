import 'package:steriaf/ui/widgets/bird_settings.dart';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/api/owner_http.dart'
    show ownerActionsAllowed, publicGuest;
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/ui/glass/glass_my_drawings_page.dart';
import 'package:steriaf/ui/glass/glass_settings_page.dart';
import 'package:steriaf/ui/pages/my_drawings_page.dart';

import 'map_home_switch.dart';
import 'my_drawings.dart';
import 'press_feedback.dart';
import 'steria_sheet.dart';

/// The session carries a provider, but no public name or profile photograph.
class MapHomeAccountButton extends StatefulWidget {
  const MapHomeAccountButton({super.key, this.onOpening});
  final VoidCallback? onOpening;

  @override
  State<MapHomeAccountButton> createState() => _MapHomeAccountButtonState();
}

class _MapHomeAccountButtonState extends State<MapHomeAccountButton> {
  RawDialogRoute<void>? _route;

  Future<void> _open() async {
    if (_route != null) return;
    widget.onOpening?.call();
    final route = _route = RawDialogRoute<void>(
      settings: const RouteSettings(name: '/map/settings'),
      barrierColor: Colors.black38,
      barrierLabel: 'Закрыть настройки',
      // SteriaSheetHost owns all physical movement, including Reduce Motion.
      transitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => const _MapSettings(),
    );
    await Navigator.of(context).push(route);
    _route = null;
  }

  @override
  void dispose() {
    // Disabling the city catalogue from a detail page removes the map while
    // that page is still on top. Remove only our own underlying popup.
    final route = _route;
    if (route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SteriaPressable(
    key: const ValueKey('map-home-account'),
    label: 'Аккаунт и настройки',
    onTap: _open,
    child: Container(
      width: 44,
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: const BoxDecoration(
        color: Color(0xd9ffffff),
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: Color(0x24101840), blurRadius: 12)],
      ),
      child: const DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xff89baff), Color(0xff526ad4)],
          ),
        ),
        child: Icon(CupertinoIcons.person_fill, color: Colors.white, size: 22),
      ),
    ),
  );
}

class _MapSettings extends StatefulWidget {
  const _MapSettings();

  @override
  State<_MapSettings> createState() => _MapSettingsState();
}

class _MapSettingsState extends State<_MapSettings> {
  final _sheet = SteriaSheetController()..showMedium();
  final _focus = FocusNode();
  // The header joins the scroll view when the keyboard leaves little room.
  // Preserve the editable field, including its selection and composing text.
  final _headerKey = GlobalKey();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  void _focusChanged() {
    if (_focus.hasFocus) _sheet.showFull();
  }

  @override
  void dispose() {
    _focus.dispose();
    _sheet.dispose();
    super.dispose();
  }

  void _close() {
    if (ModalRoute.isCurrentOf(context) == true) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final height = math.max(
      44.0,
      media.size.height -
          keyboard -
          math.max(media.padding.top, media.size.height < 480 ? 8.0 : 52.0),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SteriaSheetHost(
        controller: _sheet,
        maxHeight: height,
        layout: SteriaSheetLayout(
          available: height,
          compactHeight: math.min(height, 300),
          compactBottom: 0,
          includeCompact: false,
          mediumHeight: media.size.height * .68,
          mediumLimit: 1,
          fullInset: mapSheetGutter,
          fullBottom: mapSheetGutter,
          partialBottom: mapSheetGutter,
        ),
        onSettled: (position) {
          if (position != SteriaSheetDetent.full) _focus.unfocus();
        },
        onDismissed: _close,
        builder: _body,
      ),
    );
  }

  Widget _body(BuildContext context, ScrollController scroll) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final header = Column(
      key: _headerKey,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const SizedBox(width: 55),
            Expanded(
              child: Semantics(
                header: true,
                child: const Text(
                  'Настройки',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    height: 22 / 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            SteriaPressable(
              key: const ValueKey('map-home-settings-close'),
              label: 'Закрыть настройки',
              onTap: _sheet.dismiss,
              child: Center(
                child: CircleAvatar(
                  radius: 17,
                  backgroundColor: dark
                      ? const Color(0xff393a40)
                      : const Color(0xffe7e7e8),
                  child: Icon(
                    CupertinoIcons.xmark,
                    size: 18,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 11),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: CupertinoSearchTextField(
              key: const ValueKey('map-home-settings-search'),
              focusNode: _focus,
              placeholder: 'Поиск по настройкам',
              decoration: BoxDecoration(
                color: dark ? const Color(0xff2e3034) : const Color(0xfffafaf8),
                border: Border.all(color: Theme.of(context).dividerColor),
                borderRadius: BorderRadius.circular(28),
              ),
              prefixInsets: const EdgeInsets.only(left: 13),
              onChanged: (value) {
                if (scroll.hasClients) scroll.jumpTo(0);
                setState(() => _query = value.trim().toLowerCase());
              },
            ),
          ),
        ),
      ],
    );
    final content = _groups(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final fixed =
            bounds.maxHeight >= 260 &&
            MediaQuery.textScalerOf(context).scale(17) <= 28;
        return Column(
          children: [
            if (fixed) header,
            Expanded(
              child: SingleChildScrollView(
                controller: scroll,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!fixed) header,
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        16,
                        16,
                        30 + MediaQuery.paddingOf(context).bottom,
                      ),
                      child: content,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _groups(BuildContext context) {
    final account = context.watch<AccountCubit>().state;
    final appearance = context.watch<AppearanceCubit>().state;
    final city = context.watch<CityCubit>();
    final palette = Theme.of(context).colorScheme;
    final dark = palette.brightness == Brightness.dark;
    final owner = account.signedIn && ownerActionsAllowed;
    final groups = <Widget>[];
    bool matches(String text) => text.toLowerCase().contains(_query);

    void group(List<Widget> rows, {String? title}) {
      if (rows.isEmpty) return;
      if (title != null) {
        groups.add(
          Padding(
            padding: const EdgeInsets.only(left: 16, bottom: 7),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  height: 20 / 15,
                  fontWeight: FontWeight.w600,
                  color: palette.onSurfaceVariant,
                ),
              ),
            ),
          ),
        );
      }
      groups.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: Material(
            color: dark ? const Color(0xff25262b) : Colors.white,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      thickness: .5,
                      indent: 51,
                      endIndent: 17,
                    ),
                  rows[i],
                ],
              ],
            ),
          ),
        ),
      );
    }

    final provider = account.provider?.title;
    final details = [
      if (publicGuest) 'Гость',
      if (provider != null) 'Вход через $provider',
      if (!account.signedIn) 'Войти в Steria',
    ].join(' · ');
    if (matches('Аккаунты Личный аккаунт $details Войти Выйти')) {
      group([
        _Entry(
          section: SettingsSection.account,
          title: account.signedIn ? 'Личный аккаунт' : 'Аккаунт',
          subtitle: details.isEmpty ? null : details,
          icon: CupertinoIcons.person_fill,
          checked: account.signedIn,
        ),
      ], title: 'Аккаунты');
    }
    if (matches('${MapHomeSwitch.title} ${MapHomeSwitch.subtitle} интерфейс')) {
      group([MapHomeSwitch(onDisabled: _close)]);
    }
    if (!publicGuest && matches('Птицы Таиланда источники лицензии статистика запросов')) {
      group([const BirdSettingsEntry()]);
    }
    group([
      if (matches(
        'Оформление Тема Авто Светлая Тёмная Темная Дизайн Стекло Анимации',
      ))
        _Entry(
          section: SettingsSection.appearance,
          icon: CupertinoIcons.moon,
          value: switch (appearance.themeMode) {
            ThemeMode.light => 'Светлая',
            ThemeMode.dark => 'Тёмная',
            ThemeMode.system => 'Авто',
          },
        ),
      if (matches('Карта и города Стиль карты Мегаполисы'))
        const _Entry(section: SettingsSection.map, icon: CupertinoIcons.map),
      if (matches(
        'Поиск сведений Точность ${city.accuracy.title} ${publicGuest ? '' : 'Спрятанные сокровища'}',
      ))
        _Entry(
          section: SettingsSection.research,
          icon: CupertinoIcons.search,
          subtitle: '${city.accuracy.title} точность',
        ),
    ]);
    group([
      if (owner && matches(myDrawingsTitle))
        _Entry(
          title: myDrawingsTitle,
          icon: CupertinoIcons.paintbrush,
          onTap: () => appearance.design == AppDesign.glass
              ? GlassMyDrawingsPage.open(context)
              : MyDrawingsPage.open(context),
        ),
      if (owner &&
          matches(
            'Управление Расходы и лимиты Эксперименты Журналы Рисунки ИИ Автоматическое дополнение Ход поиска',
          ))
        const _Entry(
          section: SettingsSection.management,
          icon: CupertinoIcons.slider_horizontal_3,
        ),
      if (matches('О Steria Помощь Версии Что нового Кто мы Как пользоваться'))
        const _Entry(
          section: SettingsSection.about,
          icon: CupertinoIcons.book,
          title: 'О Steria',
        ),
    ]);
    return groups.isEmpty
        ? const Text('Настройки не найдены', textAlign: TextAlign.center)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: groups,
          );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({
    this.section,
    this.title,
    this.subtitle,
    this.value,
    required this.icon,
    this.onTap,
    this.checked = false,
  });

  final SettingsSection? section;
  final String? title, subtitle, value;
  final IconData icon;
  final VoidCallback? onTap;
  final bool checked;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final account = section == SettingsSection.account;
    final secondary = TextStyle(
      fontSize: 13,
      height: 18 / 13,
      color: colors.onSurfaceVariant,
    );
    final stacked =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(17) > 21;
    return SteriaPressable(
      key: ValueKey('settings-open-${section?.key ?? 'drawings'}'),
      onTap: () {
        FocusScope.of(context).unfocus();
        if (onTap != null) {
          onTap!();
        } else {
          section!.open(context);
        }
      },
      scale: 1,
      highlight: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 53),
        padding: EdgeInsets.symmetric(
          horizontal: 17,
          vertical: account ? 15 : 12,
        ),
        child: Row(
          children: [
            if (account)
              CircleAvatar(
                radius: 22,
                backgroundColor: colors.surfaceContainerHighest,
                child: Icon(icon, color: colors.onSurface),
              )
            else
              Icon(icon, size: 20),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title ?? section!.title,
                    style: TextStyle(
                      fontSize: 17,
                      height: 22 / 17,
                      fontWeight: account ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  if (subtitle != null || (stacked && value != null))
                    Text(subtitle ?? value!, style: secondary),
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (value != null && !stacked)
              Text(value!, style: secondary.copyWith(fontSize: 15)),
            if (checked)
              Icon(CupertinoIcons.check_mark, size: 20, color: colors.primary)
            else
              Icon(
                CupertinoIcons.chevron_forward,
                size: 16,
                color: colors.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
  }
}
