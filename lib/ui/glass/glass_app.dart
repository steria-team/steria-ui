import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';

import 'package:steriaf/ui/version/update_banner.dart';
import 'package:steriaf/ui/widgets/motion_settings.dart';
import 'package:steriaf/ui/version/release_sheet.dart';
import 'package:steriaf/ui/onboarding/onboarding.dart';

import 'glass_home_page.dart';
import 'glass_settings_page.dart';
import 'glass_tab_bar.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';

/// The iOS 27 style interface.
class GlassApp extends StatelessWidget {
  const GlassApp({super.key});

  static Route<void> _shell() => CupertinoPageRoute(
    settings: const RouteSettings(name: '/'),
    builder: (_) => const _GlassShell(),
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Steria',
      theme: glassThemeData(Brightness.light),
      darkTheme: glassThemeData(Brightness.dark),
      themeMode: context.select(
        (AppearanceCubit cubit) => cubit.state.themeMode,
      ),
      themeAnimationDuration: GlassMotion.of(context, 450),
      themeAnimationCurve: GlassMotion.curve,
      // The classic design leaves addresses such as #/settings in the browser;
      // here every one of them opens the shell.
      onGenerateRoute: (_) => _shell(),
      onGenerateInitialRoutes: (_) => [_shell()],
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Theme.of(context).brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        child: MotionScope(
          child: AppUpdateBanner(
            child: OnboardingGate(child: ReleaseGate(child: child!)),
          ),
        ),
      ),
    );
  }
}

class _GlassShell extends StatelessWidget {
  const _GlassShell();

  static const _tabs = [
    GlassTab(CupertinoIcons.search, CupertinoIcons.search, 'Поиск'),
    GlassTab(CupertinoIcons.gear, CupertinoIcons.gear_solid, 'Настройки'),
  ];
  static const _pages = [GlassHomePage(), GlassSettingsPage()];

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<NavigatorBloc, int>(
      builder: (context, index) => GlassBackground(
        shift: index.toDouble(),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: [
              for (var i = 0; i < _pages.length; i++)
                Positioned.fill(
                  child: _TabPage(offset: i - index, child: _pages[i]),
                ),
              Align(
                alignment: Alignment.bottomCenter,
                child: SafeArea(
                  minimum: GlassTabBar.margin,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: GlassTabBar(
                      tabs: _tabs,
                      index: index,
                      onChanged: (i) {
                        FocusManager.instance.primaryFocus?.unfocus();
                        context.read<NavigatorBloc>().add(
                          NavigatorChangePageByIndex(i),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Keeps a tab alive and cross-fades it with a short slide when it changes.
class _TabPage extends StatelessWidget {
  const _TabPage({required this.offset, required this.child});

  /// 0 for the open tab, negative for the ones to its left.
  final int offset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final active = offset == 0;
    return IgnorePointer(
      ignoring: !active,
      child: ExcludeSemantics(
        excluding: !active,
        child: ExcludeFocus(
          excluding: !active,
          child: AnimatedOpacity(
            opacity: active ? 1 : 0,
            duration: GlassMotion.of(context, active ? 320 : 180),
            curve: Curves.easeOut,
            child: AnimatedSlide(
              offset: MediaQuery.disableAnimationsOf(context)
                  ? Offset.zero
                  : Offset(0.04 * offset.sign, 0),
              duration: GlassMotion.of(context, 420),
              curve: GlassMotion.curve,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
