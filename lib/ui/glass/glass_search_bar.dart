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
                        final panelHeight = math.max(
                          0.0,
                          math.min(
                            constraints.maxHeight -
                                fieldHeight -
                                GlassSearchBar.gap,
                            math.min(
                              380.0,
                              MediaQuery.sizeOf(context).height * .56,
                            ),
                          ),
                        );
                        final compactCancel = active && panelHeight < 54;
                        return TextFieldTapRegion(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (active && !compactCancel)
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxHeight: panelHeight + GlassSearchBar.gap,
                                  ),
                                  child: _panel(panel, items, panelHeight),
                                ),
                              _field(fieldHeight, compactCancel: compactCancel),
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
    });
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
    final content = switch (panel) {
      SearchPanel.none => _message(
        Icon(CupertinoIcons.search, color: colors.secondaryLabel),
        'Введите название или адрес.',
      ),
      SearchPanel.loading => const Padding(
        padding: EdgeInsets.all(18),
        child: Center(heightFactor: 1, child: CupertinoActivityIndicator()),
      ),
      SearchPanel.searching => _message(
        CupertinoActivityIndicator(color: colors.label),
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
      SearchPanel.unavailable => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _message(
            Icon(CupertinoIcons.exclamationmark_circle, color: colors.accent),
            'Не удалось получить подсказки.',
          ),
          TextButton(
            onPressed: retrySuggestions,
            child: const Text('Повторить'),
          ),
        ],
      ),
      SearchPanel.suggestions => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            if (suggestionsIncomplete)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
                child: Text(
                  'Не все источники доступны',
                  style: TextStyle(color: colors.secondaryLabel, fontSize: 13),
                ),
              ),
            for (final item in items) _row(item),
          ],
        ),
      ),
    };
    final pane = Padding(
      padding: const EdgeInsets.only(bottom: GlassSearchBar.gap),
      child: GlassSurface(
        radius: 26,
        minTint: .72,
        backdrop: ColoredBox(color: colors.background),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 8, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          panel == SearchPanel.suggestions
                              ? 'Подсказки'
                              : 'Поиск',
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
              if (maxHeight >= 96)
                Flexible(
                  child: panel == SearchPanel.suggestions
                      ? content
                      : SingleChildScrollView(child: content),
                ),
            ],
          ),
        ),
      ),
    );
    return MediaQuery.disableAnimationsOf(context)
        ? pane
        : AnimatedSize(
            duration: GlassMotion.of(context, 260),
            curve: GlassMotion.curve,
            alignment: Alignment.bottomCenter,
            child: pane,
          );
  }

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
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.label, fontSize: 17),
                      ),
                      if (item.subtitle.isNotEmpty)
                        Text(
                          item.subtitle,
                          maxLines: 1,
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
