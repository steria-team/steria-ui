import 'package:steriaf/ui/widgets/bird_settings.dart';
import 'package:steriaf/api/owner_http.dart' show publicGuest, ownerActionsAllowed;
import 'package:flutter/material.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/app_version.dart';
import 'package:steriaf/ui/widgets/map_home_switch.dart';
import 'package:steriaf/ui/widgets/motion_settings.dart';
import 'package:steriaf/ui/widgets/map_style_settings.dart';
import 'package:steriaf/ui/widgets/tab_reselect_scroll.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'package:steriaf/ui/widgets/press_feedback.dart';
import 'package:steriaf/ui/widgets/owner_expense_settings.dart';
import 'package:steriaf/ui/widgets/night_pilot_panel.dart';
import 'package:steriaf/ui/widgets/city_controls.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/onboarding/onboarding_cubit.dart';
import 'package:steriaf/ui/pages/my_drawings_page.dart';
import 'package:steriaf/ui/pages/releases_page.dart';
import 'package:steriaf/ui/version/versions_builder.dart';
import 'package:steriaf/ui/widgets/illustration_stats.dart';
import 'package:steriaf/ui/widgets/my_drawings.dart';
import 'package:steriaf/ui/widgets/reset_illustrations.dart';
import 'package:steriaf/ui/widgets/steria_bottom_app_bar.dart';

class SettingsPage extends StatelessWidget {
  SettingsPage({super.key, this.showBottomBar = true});
  final bool showBottomBar;

  final TextStyle _textStyle = const TextStyle(fontSize: 30);

  Widget _themeButtonSelector(BuildContext context) {
    final appearance = context.watch<AppearanceCubit>().state;
    final cubit = context.read<AppearanceCubit>();
    return Row(
      children: [
        Expanded(child: Text('Тема', style: _textStyle)),
        Expanded(
          child: Semantics(
            label: 'Тема приложения',
            child: DropdownButton<ThemeMode>(
              key: const ValueKey('classic-theme-mode'),
              value: appearance.themeMode,
              isExpanded: true,
              items: const [
                DropdownMenuItem(value: ThemeMode.system, child: Text('Авто')),
                DropdownMenuItem(value: ThemeMode.light, child: Text('Светлая')),
                DropdownMenuItem(value: ThemeMode.dark, child: Text('Тёмная')),
              ],
              onChanged: (mode) {
                if (mode != null) cubit.setThemeMode(mode);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _designButtonSelecter(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(child: Text('Дизайн', style: _textStyle)),
        Flexible(
          child: OutlinedButton(
            onPressed: () =>
                context.read<AppearanceCubit>().setDesign(AppDesign.glass),
            child: SizedBox(
              width: 150,
              height: 40,
              child: Center(
                child: Text(
                  'Новый',
                  style: _textStyle.copyWith(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Theme.of(context).colorScheme.onPrimaryContainer
                        : Colors.white,
                    fontSize: 25,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _menuItem(
    String text,
    IconData iconData,
    ThemeData theme, {
    VoidCallback? onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        border: Border.symmetric(
          horizontal: BorderSide(
            color: theme.brightness == Brightness.dark
                ? theme.colorScheme.outline
                : Colors.black,
            width: 2,
          ),
        ),
      ),
      child: SizedBox(
        height: 70,
        child: SteriaPressable(scale: 1, highlight: true,
          onTap:
              onTap ??
              () {
                print('Tap on menu item');
              },
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(text, style: _textStyle),
                ),
              ),
              Icon(iconData, size: 50),
            ],
          ),
        ),
      ),
    );
  }

  /// Hidden while the backend needs no sign-in.
  Widget _account(BuildContext context) {
    final account = context.watch<AccountCubit>().state;
    final cubit = context.read<AccountCubit>();
    return Column(
      children: [
        for (final (title, onPressed) in [
          if (account.signedIn)
            (
              'Выйти',
              () {
                cubit.signOut();
              },
            )
          else
            for (final provider in account.providers)
              (
                'Войти через ${provider.title}',
                () {
                  cubit.signIn(provider);
                },
              ),
        ])
          TextButton(
            onPressed: onPressed,
            child: Text(title, style: _textStyle.copyWith(fontSize: 20)),
          ),
      ],
    );
  }

  Widget _illustrationStats() {
    return IllustrationStatsBuilder(
      builder: (context, lines, notes) => Column(
        children: [
          for (final line in lines)
            Text(
              [
                [line.title, ?line.version].join(' '),
                if (line.updated.isNotEmpty) line.updated,
              ].join(', '),
              textAlign: TextAlign.center,
              style: _textStyle.copyWith(fontSize: 15),
            ),
          if (notes != null)
            TextButton(
              onPressed: () => showIllustrationNotes(context, notes),
              child: Text(
                illustrationNotesTitle,
                style: _textStyle.copyWith(fontSize: 17),
              ),
            ),
        ],
      ),
    );
  }

  Widget _versionInfo() {
    return VersionsBuilder(
      builder: (context, lines) => Column(
        children: [
          for (final line in lines)
            Text(
              [
                [line.title, ?line.version].join(' '),
                if (line.updated.isNotEmpty) line.updated,
              ].join(', '),
              textAlign: TextAlign.center,
              style: _textStyle.copyWith(fontSize: 15),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ThemeData themeData = Theme.of(context);
    final compact =
        MediaQuery.sizeOf(context).height < 750 ||
        MediaQuery.sizeOf(context).width <= 430 ||
        MediaQuery.textScalerOf(context).scale(16) > 19.2 ||
        context.watch<CityCubit>().available ||
        !context.watch<CityCubit>().enabled;
    return Scaffold(
      body: TabReselectScroll(destination: SteriaDestination.settings,
        builder: (scroll) => _Scrolling(
        controller: scroll,
        compact: compact,
        padding: EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        child: Column(
          children: [
            // On short screens the versions and the update need this space.
            SizedBox(height: compact ? 0 : 120),
            _themeButtonSelector(context),
            if (context.watch<CityCubit>().showControls ||
                context.watch<AppearanceCubit>().state.mapHome)
              const MapHomeSwitch(),
            if (!publicGuest) const BirdSettingsEntry(),
            const SizedBox(height: 24),
            Text('Стиль карты', style: _textStyle),
            const MapStyleSettings(),
            SizedBox(height: 24),
            _designButtonSelecter(context),
            _account(context),
            if (!publicGuest) const OwnerExpenseSettings(),
            if (compact) const SizedBox(height: 14) else const Spacer(),
            _menuItem('Кто мы?', Icons.people, themeData),
            if (!publicGuest) _menuItem(
              'Как пользоваться',
              Icons.help_outline,
              themeData,
              onTap: () => context.read<OnboardingCubit>().open(),
            ),
            _menuItem(
              'Что нового?',
              Icons.web_rounded,
              themeData,
              onTap: () => ReleasesPage.open(context),
            ),
            if (ownerActionsAllowed && context.watch<AccountCubit>().state.signedIn)
              _menuItem(
                myDrawingsTitle,
                Icons.brush,
                themeData,
                onTap: () => MyDrawingsPage.open(context),
              ),
            if (!publicGuest) _menuItem(
              resetIllustrationsTitle,
              Icons.delete_outline,
              themeData,
              onTap: () => resetIllustrations(context),
            ),
            SizedBox(height: 10),
            if (!publicGuest) _illustrationStats(),
            SizedBox(height: 10),
            if (compact) const SizedBox(height: 14) else const Spacer(),
            _versionInfo(),
            const MotionSettings(),
            if (!publicGuest) const OwnerPilotSettings(),
            if (context.watch<CityCubit>().available ||
                !context.watch<CityCubit>().enabled)
              Column(
                children: [
                  const CityModeSwitch(),
                  const MetropolisesSwitch(),
                  if (!publicGuest) const HiddenTreasuresSwitch(),
                  const ResearchAccuracySettings(),
                ],
              ),
            Text(
              dataCredit,
              textAlign: TextAlign.center,
              style: _textStyle.copyWith(fontSize: 12),
            ),
          ],
        ),
      )),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      bottomNavigationBar: showBottomBar
          ? SteriaBottomAppBar(
              fabLocation: FloatingActionButtonLocation.miniCenterFloat,
              shape: CircularNotchedRectangle(),
            )
          : null,
    );
  }
}

/// Fills the screen, and scrolls when the screen is too short.
class _Scrolling extends StatelessWidget {
  const _Scrolling({
    required this.padding,
    required this.child,
    required this.compact,
    required this.controller,
  });

  final bool compact;
  final EdgeInsets padding;
  final Widget child;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      controller: controller,
      child: compact
          ? Padding(padding: padding, child: child)
          : ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Padding(padding: padding, child: child),
              ),
            ),
    ),
  );
}
