import 'package:steriaf/ui/widgets/catalogue_loading.dart';
import 'package:steriaf/ui/widgets/steria_feedback.dart';
import 'package:steriaf/ui/widgets/steria_motion.dart';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:steriaf/bloc/suggest/suggest.dart';
import 'package:steriaf/ui/search/house_search.dart';

import 'glass_surface.dart';
import 'glass_tab_bar.dart';
import 'glass_theme.dart';
import 'glass_widgets.dart';

/// Search field that floats above the tab bar, or above the keyboard, with the
/// suggestions unfolding over it. Both lie on a plain colour: the photos would
/// show through the text, and one more blur would be redone in every frame.
class GlassSearchBar extends StatefulWidget {
  const GlassSearchBar({super.key, required this.background});
  final Widget background;

  static const height = 52.0;
  static const gap = 10.0;
  static double fieldHeight(BuildContext context) =>
      math.max(height, MediaQuery.textScalerOf(context).scale(17) + 24);

  @override
  State<GlassSearchBar> createState() => _GlassSearchBarState();
}

class _GlassSearchBarState extends State<GlassSearchBar>
    with HouseSearch<GlassSearchBar> {
  static const _rowHeight = 56.0;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final aboveTabs =
        math.max(insets.bottom, GlassTabBar.margin.bottom) +
        GlassTabBar.height +
        GlassSearchBar.gap;
    final fieldHeight = GlassSearchBar.fieldHeight(context);
    return buildSearch((context, panel, items) {
      final active = searchActive;
      return withSearchDismissal(
        Stack(
          fit: StackFit.expand,
          children: [
            SearchModeBackdrop(
              active: active,
              onCancel: cancelSearch,
              tint: Colors.black.withValues(alpha: .13),
              child: widget.background,
            ),
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16 + insets.left,
                  insets.top + 8,
                  16 + insets.right,
                  math.max(aboveTabs, keyboard + GlassSearchBar.gap),
                ),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: glassContentWidth,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        // Reserve one stable, scrollable three-row area for the
                        // entire focus session; typing never changes its height.
                        final targetHeight = math.max(
                          _rowHeight,
                          MediaQuery.textScalerOf(context).scale(30) + 12,
                        ) * 3 + 72;
                        final panelHeight = math.max(
                          0.0,
                          math.min(
                            constraints.maxHeight -
                                fieldHeight -
                                GlassSearchBar.gap,
                            math.min(
                              math.min(380.0, targetHeight),
                              MediaQuery.sizeOf(context).height * .56,
                            ),
                          ),
                        );
                        final tooShort = panelHeight < math.max(
                          54.0,
                          MediaQuery.textScalerOf(context).scale(17) + 28,
                        );
                        final compactCancel = active && tooShort;
                        return TextFieldTapRegion(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!tooShort)
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxHeight: panelHeight + GlassSearchBar.gap,
                                  ),
                                  child: searchPanelFocus(_SearchPanelReveal(
                                    // A city/scope change destroys any retained
                                    // outgoing content immediately.
                                    key: ValueKey(searchScope),
                                    open: active,
                                    child: _panel(panel, items, panelHeight),
                                  )),
                                ),
                              searchFieldFocus(_field(fieldHeight, compactCancel: compactCancel)),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }, retainLoadingSuggestions: true);
  }

  Widget _field(double height, {required bool compactCancel}) {
    final colors = GlassColors.of(context);
    return RepaintBoundary(
      child: GlassSurface(
        radius: height / 2,
        minTint: 0.5,
        backdrop: ColoredBox(color: colors.background),
        child: SizedBox(
          height: height,
          child: Row(
            children: [
              Pressable(
                onTap: submit,
                label: 'Найти',
                scale: 0.88,
                child: SizedBox.square(
                  dimension: math.min(GlassSearchBar.height, height),
                  child: Icon(CupertinoIcons.search, color: colors.accent),
                ),
              ),
              Expanded(
                child: CupertinoTextField(
                  controller: text,
                  focusNode: focus,
                  onSubmitted: (_) => submit(),
                  textInputAction: TextInputAction.search,
                  autocorrect: false,
                  placeholder: currentSearchHint,
                  placeholderStyle: TextStyle(
                    color: colors.secondaryLabel,
                    fontSize: 17,
                  ),
                  style: TextStyle(color: colors.label, fontSize: 17),
                  cursorColor: colors.accent,
                  // A fading cursor redraws the whole screen in every frame for
                  // as long as the field is focused; a blinking one, twice a
                  // second.
                  cursorOpacityAnimates: false,
                  keyboardAppearance: Theme.of(context).brightness,
                  decoration: null,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
              ),
              if (text.text.isEmpty)
                const SizedBox(width: 16)
              else
                Pressable(
                  onTap: clear,
                  label: 'Очистить',
                  scale: 0.88,
                  child: SizedBox.square(
                    dimension: math.min(GlassSearchBar.height, height),
                    child: Icon(
                      CupertinoIcons.clear_circled_solid,
                      color: colors.secondaryLabel,
                      size: 20,
                    ),
                  ),
                ),
              if (compactCancel)
                Tooltip(
                  message: 'Отмена',
                  child: Pressable(
                    key: const ValueKey('search-cancel'),
                    onTap: cancelSearch,
                    label: 'Отмена',
                    child: SizedBox.square(
                      dimension: 44,
                      child: Icon(
                        CupertinoIcons.xmark,
                        color: colors.accent,
                        size: 20,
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

  Widget _panel(SearchPanel panel, List<Suggestion> items, double maxHeight) {
    final colors = GlassColors.of(context);
    final stale = panel == SearchPanel.loading && items.isNotEmpty;
    final showingRows = panel == SearchPanel.suggestions || stale;
    final content = showingRows
        ? _inactiveWhen(
            stale,
            SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  if (suggestionsIncomplete)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
                      child: Text(
                        'Не все источники доступны',
                        style: TextStyle(
                          color: colors.secondaryLabel,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  for (final item in items) _row(item),
                ],
              ),
            ),
          )
        : SingleChildScrollView(
            child: switch (panel) {
              SearchPanel.none => _message(
                Icon(CupertinoIcons.search, color: colors.secondaryLabel),
                'Введите название или адрес.',
              ),
              SearchPanel.loading => const DelayedStaticLoading(
                child: StaticLoadingLabel('Загружаю подсказки…'),
              ),
              SearchPanel.searching => _message(
                Icon(CupertinoIcons.search, color: colors.secondaryLabel),
                searchLoadingText,
              ),
              SearchPanel.error => _message(
                Icon(
                  CupertinoIcons.exclamationmark_circle,
                  color: colors.accent,
                  size: 20,
                ),
                currentSearchError,
              ),
              SearchPanel.empty => _message(
                Icon(CupertinoIcons.search, color: colors.secondaryLabel),
                'Подсказок нет. Попробуйте другое название или адрес.',
              ),
              SearchPanel.unavailable => SteriaInlineNotice(
                message: 'Не удалось получить подсказки.',
                retry: retrySuggestions,
              ),
              SearchPanel.suggestions => const SizedBox.shrink(),
            },
          );
    final headerHeight = math.max(
      48.0,
      MediaQuery.textScalerOf(context).scale(16) + 24,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: GlassSearchBar.gap),
      child: GlassSurface(
        radius: 26,
        minTint: .72,
        backdrop: ColoredBox(color: colors.background),
        child: SizedBox(
          key: const ValueKey('search-panel-surface'),
          height: maxHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 8, 0),
                child: SizedBox(
                  height: headerHeight,
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            showingRows ? 'Подсказки' : 'Поиск',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.label,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('search-cancel'),
                        onPressed: cancelSearch,
                        child: const Text('Отмена', maxLines: 1),
                      ),
                    ],
                  ),
                ),
              ),
              if (maxHeight >= headerHeight + 30)
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedSwitcher(
                        duration: SteriaMotion.fade(context),
                        reverseDuration: SteriaMotion.fade(context),
                        layoutBuilder: (current, previous) => Stack(
                          fit: StackFit.expand,
                          children: [
                            if (previous.isNotEmpty) previous.last,
                            if (current != null) current,
                          ],
                        ),
                        transitionBuilder: (child, animation) => AnimatedBuilder(
                          animation: animation,
                          child: child,
                          builder: (context, child) => _inactiveWhen(
                            animation.status == AnimationStatus.reverse,
                            FadeTransition(opacity: animation, child: child),
                            dim: false,
                          ),
                        ),
                        child: KeyedSubtree(
                          // Updating the query while loading keeps the same
                          // disabled content. Only a completed response swaps.
                          key: ValueKey(showingRows
                              ? ('suggestions', suggest.state.text)
                              : ('message', panel.name)),
                          child: content,
                        ),
                      ),
                      if (stale)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: DelayedStaticLoading(
                            child: ColoredBox(
                              color: colors.background,
                              child: const StaticLoadingLabel('Загружаю подсказки…'),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // Retained or outgoing rows are presentation only. They cannot receive a
  // pointer, keyboard focus or a screen-reader activation.
  static Widget _inactiveWhen(bool inactive, Widget child, {bool dim = true}) =>
      ExcludeFocus(
        excluding: inactive,
        child: ExcludeSemantics(
          excluding: inactive,
          child: IgnorePointer(
            ignoring: inactive,
            child: Opacity(opacity: inactive && dim ? .55 : 1, child: child),
          ),
        ),
      );

  Widget _message(Widget icon, String message) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Row(
        children: [
          icon,
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: GlassColors.of(context).label,
                fontSize: 15,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _row(Suggestion item) {
    final colors = GlassColors.of(context);
    final street = item.type == SuggestionType.street;
    final lines = MediaQuery.textScalerOf(context).scale(17) > 24 ? 2 : 1;
    return retainSuggestionDuringPress(
      child: Pressable(
        key: ValueKey('suggestion-${item.featureId ?? item.query}'),
        onTap: () => pick(item),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _rowHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            child: Row(
              children: [
                Icon(
                  street ? CupertinoIcons.map : CupertinoIcons.building_2_fill,
                  color: colors.accent,
                  size: 20,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: lines,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.label, fontSize: 17),
                      ),
                      if (item.subtitle.isNotEmpty)
                        Text(
                          item.subtitle,
                          maxLines: lines,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.secondaryLabel,
                            fontSize: 13,
                          ),
                        ),
                    ],
                  ),
                ),
                if (street)
                  Icon(
                    CupertinoIcons.arrow_up_left,
                    color: colors.secondaryLabel,
                    size: 16,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A single finite, reversible opening animation anchored to the field.
/// The outgoing pane is retained only until the close ends, already inert.
/// Reduced motion changes opacity only and never animates geometry.
class _SearchPanelReveal extends StatefulWidget {
  const _SearchPanelReveal({super.key, required this.open, required this.child});
  final bool open;
  final Widget child;

  @override
  State<_SearchPanelReveal> createState() => _SearchPanelRevealState();
}

class _SearchPanelRevealState extends State<_SearchPanelReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion;
  Widget? _lastPane;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(
      vsync: this,
      // Reduced motion is explicitly opacity-only and 120 ms, not an
      // accelerated geometry transition.
      animationBehavior: AnimationBehavior.preserve,
    );
    if (widget.open) _lastPane = widget.child;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = SteriaMotion.reduced(context);
    _motion.duration = reduced ? SteriaMotion.reducedFade : SteriaMotion.transition;
    if (_reduced != reduced && _motion.isAnimating) {
      // Do not continue a geometry animation after Reduce Motion is enabled.
      _motion.value = widget.open ? 1 : 0;
    }
    _reduced = reduced;
    _settle();
  }

  @override
  void didUpdateWidget(covariant _SearchPanelReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open) _lastPane = widget.child;
    if (widget.open != oldWidget.open) _settle();
  }

  void _settle() {
    if (widget.open) {
      if (!_motion.isCompleted && _motion.status != AnimationStatus.forward) {
        _motion.forward();
      }
    } else if (!_motion.isDismissed && _motion.status != AnimationStatus.reverse) {
      _motion.reverse();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _motion,
    builder: (context, _) {
      if (_motion.isDismissed && !widget.open) {
        _lastPane = null;
        return const SizedBox.shrink();
      }
      final progress = SteriaMotion.curve.transform(_motion.value);
      final pane = ExcludeFocus(
        excluding: !widget.open,
        child: ExcludeSemantics(
          excluding: !widget.open,
          child: IgnorePointer(
            ignoring: !widget.open,
            child: Opacity(
              opacity: _reduced ? _motion.value : progress,
              child: _lastPane ?? const SizedBox.shrink(),
            ),
          ),
        ),
      );
      return KeyedSubtree(
        key: const ValueKey('search-panel-reveal'),
        child: _reduced
            ? pane
            : ClipRect(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  heightFactor: progress,
                  child: pane,
                ),
              ),
      );
    },
  );
}
