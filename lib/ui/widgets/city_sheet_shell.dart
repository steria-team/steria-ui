import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/navigator/navigator.dart';
import 'city_controls.dart';
import 'steria_sheet.dart';

/// One city sheet shared by map and search. Guard remains active until the
/// actual closing animation finishes, including if selection changes city.
class CitySheetCoordinator extends ChangeNotifier {
  final sheet = SteriaSheetController();
  bool _active = false;
  bool _selecting = false;
  VoidCallback? _closeMapPreview;
  Rect? _openerBounds;

  bool get active => _active;
  void registerMapPreview(VoidCallback close) => _closeMapPreview = close;
  void unregisterMapPreview(VoidCallback close) {
    if (_closeMapPreview == close) _closeMapPreview = null;
  }

  bool open({Rect? openerBounds}) {
    if (_active) return false;
    _openerBounds = openerBounds;
    _closeMapPreview?.call();
    _active = true;
    _selecting = false;
    sheet.showMedium();
    notifyListeners();
    return true;
  }
  bool beginSelection() {
    if (!_active || _selecting || sheet.detent == SteriaSheetDetent.closed) return false;
    _selecting = true;
    return true;
  }
  void dismiss() { if (_active) sheet.dismiss(); }
  // Repeated taps at the initiating control are not interpreted as a new
  // outside-dismiss gesture after the overlay has reached its first frame.
  void outsideTap(Offset position) {
    if (_openerBounds?.contains(position) != true) dismiss();
  }
  void settledClosed() {
    if (!_active || sheet.detent != SteriaSheetDetent.closed) return;
    _active = false;
    _selecting = false;
    _openerBounds = null;
    notifyListeners();
  }
  @override
  void dispose() { sheet.dispose(); super.dispose(); }
}

class CitySheetScope extends InheritedWidget {
  const CitySheetScope({super.key, required this.coordinator, required this.layout,
    required this.active, required super.child});
  final CitySheetCoordinator coordinator;
  final SteriaSheetLayout layout;
  final bool active;
  static CitySheetScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CitySheetScope>();
  @override
  bool updateShouldNotify(CitySheetScope oldWidget) =>
      oldWidget.coordinator != coordinator || oldWidget.active != active ||
      oldWidget.layout.available != layout.available ||
      oldWidget.layout.compactEdge != layout.compactEdge ||
      oldWidget.layout.mediumEdge != layout.mediumEdge;
}

/// Tab pages and their scroll/camera state remain mounted under the shell
/// overlay. Only presentation of the single sheet/tab bar moves per frame.
class CitySheetShell extends StatefulWidget {
  const CitySheetShell({super.key, required this.body, required this.tabBar,
    required this.tabBottom});
  final Widget body, tabBar;
  final double tabBottom;
  @override
  State<CitySheetShell> createState() => _CitySheetShellState();
}

class _CitySheetShellState extends State<CitySheetShell> {
  final _coordinator = CitySheetCoordinator();
  @override
  void initState() {
    super.initState();
    _coordinator.addListener(_changed);
  }
  @override
  void dispose() {
    _coordinator.removeListener(_changed);
    _coordinator.dispose();
    super.dispose();
  }
  void _changed() { if (mounted) setState(() {}); }

  void _choose(City city) {
    final cubit = context.read<CityCubit>();
    if (!_coordinator.beginSelection()) return;
    _coordinator.dismiss();
    if (cubit.isClosed || !cubit.enabled || city.id == cubit.state.id ||
        !cubit.cities.any((item) => item.id == city.id)) return;
    context.read<HouseBloc>().add(const ResetHouseSearch());
    unawaited(cubit.choose(city));
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<CityCubit>();
    final destination = context.watch<NavigatorBloc>().state;
    final safe = MediaQuery.paddingOf(context);
    final font = MediaQuery.textScalerOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      // A browser tab has no status bar: keep a strip of the page visible
      // above the full sheet, it shows the sheet's edge and closes it.
      final available = math.max(0.0, constraints.maxHeight - math.max(safe.top, 16.0));
      // The handle and every city chip retain their actual 44pt hit target.
      final compact = 44.0 + math.max(44.0, font.scale(15) * 1.4 + 20) + 10;
      final rowHeight = math.max(48.0, font.scale(16) * 1.4 + 20);
      final hasAccuracy = cubit.cities.any((city) => city.buildingResearchEnabled == true);
      final narrow = cityAccuracyNeedsRows(context, math.min(640.0, constraints.maxWidth) - 48);
      // Header's real hit area is 44pt, not its visual grabber height.
      // Budget all list padding and title gaps as well as measured row size.
      // The layout still caps this at 56%; a longer catalogue scrolls/expands.
      final medium = 120 + (rowHeight + 1) * cubit.cities.length +
          (hasAccuracy ? (narrow ? 3 * rowHeight + 84 : 96) : 0);
      final layout = SteriaSheetLayout(available: available,
        compactHeight: compact, mediumHeight: medium,
        compactBottom: widget.tabBottom + 8, partialBottom: safe.bottom + 8);
      return CitySheetScope(coordinator: _coordinator, layout: layout,
        active: _coordinator.active,
        child: BlocListener<NavigatorBloc, int>(listener: (_, _) => _coordinator.dismiss(),
          child: BlocListener<CityCubit, City>(listener: (_, _) {
            if (!cubit.showControls) _coordinator.dismiss();
          }, child: PopScope(
            canPop: !_coordinator.active,
            onPopInvokedWithResult: (didPop, _) { if (!didPop) _coordinator.dismiss(); },
            child: Focus(canRequestFocus: false, skipTraversal: true,
              onKeyEvent: (_, event) {
                if (_coordinator.active && event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.escape) {
                  _coordinator.dismiss();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Stack(children: [
              Positioned.fill(child: ValueListenableBuilder<double>(
                valueListenable: _coordinator.sheet.height,
                child: widget.body,
                builder: (context, extent, body) {
                  final inactive = _coordinator.active &&
                    (destination != SteriaDestination.map || layout.fullProgress(extent) >= .99);
                  return ExcludeSemantics(excluding: inactive,
                    child: ExcludeFocus(excluding: inactive,
                      child: IgnorePointer(ignoring: inactive, child: body)));
                },
              )),
              ValueListenableBuilder<double>(valueListenable: _coordinator.sheet.height,
                child: widget.tabBar,
                builder: (context, extent, tabBar) {
                  final visibility = _coordinator.active ? layout.tabVisibility(extent) : 1.0;
                  return Align(alignment: Alignment.bottomCenter,
                    child: ExcludeSemantics(excluding: visibility < .999,
                      child: ExcludeFocus(excluding: visibility < .999,
                        child: IgnorePointer(ignoring: visibility < .999,
                          child: Opacity(opacity: visibility,
                            child: Transform.translate(
                              offset: Offset(0, (1-visibility)*widget.tabBottom), child: tabBar,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              if (_coordinator.active) ...[
                if (destination != SteriaDestination.map)
                  Positioned.fill(child: GestureDetector(
                    behavior: HitTestBehavior.opaque, excludeFromSemantics: true,
                    onTapUp: (details) => _coordinator.outsideTap(details.globalPosition), child: const SizedBox.expand())),
                Positioned.fill(child: ValueListenableBuilder<double>(
                  valueListenable: _coordinator.sheet.height,
                  builder: (context, extent, _) {
                    final opacity = layout.fullProgress(extent);
                    return IgnorePointer(ignoring: opacity < .99,
                      child: GestureDetector(behavior: HitTestBehavior.opaque,
                        onTapUp: (details) => _coordinator.outsideTap(details.globalPosition), excludeFromSemantics: true,
                        child: ColoredBox(color: Colors.black.withValues(alpha: opacity*.30))));
                  })),
                Positioned.fill(child: SteriaSheetHost(
                  key: const ValueKey('city-sheet-host'), controller: _coordinator.sheet,
                  layout: layout, maxHeight: available, cityMockup: true,
                  onDismissed: _coordinator.settledClosed,
                  onSettled: (detent) {
                    if (detent == SteriaSheetDetent.closed) _coordinator.settledClosed();
                  },
                  builder: (context, scroll) => CitySheetContent(
                    controller: _coordinator.sheet, layout: layout,
                    cities: cubit.cities, cubit: cubit, scroll: scroll, onChoose: _choose,
                  ),
                )),
              ],
            ]),
            ),
          )),
        ),
      );
    });
  }
}
