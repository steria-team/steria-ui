import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:steriaf/bloc/suggest/suggest.dart';
import 'package:steriaf/ui/search/house_search.dart';

/// Search field at the bottom of [child], with a focused, read-only suggestion
/// layer in front of the still-mounted catalogue.
class SearchBoxWidget extends StatefulWidget {
  const SearchBoxWidget({Key? key, required this.child}) : super(key: key);

  final Widget child;

  @override
  _SearchBoxWidgetState createState() => _SearchBoxWidgetState();
}

class _SearchBoxWidgetState extends State<SearchBoxWidget>
    with HouseSearch<SearchBoxWidget> {
  @override
  Widget build(BuildContext context) {
    final fieldHeight = math.max(
      60.0,
      MediaQuery.textScalerOf(context).scale(20) + 24,
    );
    return buildSearch((context, panel, items) {
      final active = searchActive;
      return withSearchDismissal(
        LayoutBuilder(
          builder: (context, constraints) {
            final panelHeight = math.max(
              0.0,
              math.min(380.0, (constraints.maxHeight - fieldHeight - 22) * .70),
            );
            final compactCancel = active && panelHeight < 54;
            return Column(
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      SearchModeBackdrop(
                        active: active,
                        onCancel: cancelSearch,
                        tint: Colors.black.withValues(alpha: .16),
                        child: widget.child,
                      ),
                      if (active && !compactCancel)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: TextFieldTapRegion(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: 560,
                                maxHeight: panelHeight + 12,
                              ),
                              child: _panel(panel, items, panelHeight),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: TextFieldTapRegion(
                          child: _field(
                            fieldHeight,
                            compactCancel: compactCancel,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
    });
  }

  Widget _field(double height, {required bool compactCancel}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SizedBox(
      height: height,
      child: Material(
        borderRadius: BorderRadius.circular(10),
        color: colors.surface,
        child: Row(
          children: <Widget>[
            IconButton(
              onPressed: submit,
              tooltip: 'Найти',
              icon: Icon(Icons.search, color: colors.primary),
            ),
            Expanded(
              child: TextField(
                controller: text,
                focusNode: focus,
                onSubmitted: (_) => submit(),
                textInputAction: TextInputAction.search,
                autocorrect: false,
                style: TextStyle(fontSize: 20, color: colors.onSurface),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  hintStyle: TextStyle(
                    fontSize: 14,
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.bold,
                  ),
                  hintText: currentSearchHint,
                  isDense: true,
                ),
              ),
            ),
            if (text.text.isEmpty)
              const SizedBox(width: 10)
            else
              IconButton(
                onPressed: clear,
                tooltip: 'Очистить',
                icon: Icon(Icons.clear, color: colors.onSurfaceVariant),
              ),
            if (compactCancel)
              IconButton(
                key: const ValueKey('search-cancel'),
                tooltip: 'Отмена',
                icon: Icon(Icons.close, color: colors.primary),
                onPressed: cancelSearch,
              ),
          ],
        ),
      ),
    );
  }

  Widget _panel(SearchPanel panel, List<Suggestion> items, double maxHeight) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textStyle = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 16,
      color: colors.onSurface,
    );
    Widget message(String text, {bool live = true}) => Padding(
      padding: const EdgeInsets.all(14),
      child: Semantics(
        liveRegion: live,
        child: Text(text, style: textStyle),
      ),
    );
    final content = switch (panel) {
      SearchPanel.none => message('Введите название или адрес.', live: false),
      SearchPanel.loading => const LinearProgressIndicator(),
      SearchPanel.searching => Column(
        mainAxisSize: MainAxisSize.min,
        children: [const LinearProgressIndicator(), message(searchLoadingText)],
      ),
      SearchPanel.error => message(currentSearchError),
      SearchPanel.empty => message(
        'Подсказок нет. Попробуйте другое название или адрес.',
      ),
      SearchPanel.unavailable => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          message('Не удалось получить подсказки.'),
          TextButton(
            onPressed: retrySuggestions,
            child: const Text('Повторить'),
          ),
        ],
      ),
      SearchPanel.suggestions => ListView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        children: [
          if (suggestionsIncomplete) message('Не все источники доступны'),
          for (final item in items)
            retainSuggestionDuringPress(
              child: ListTile(
                key: ValueKey('suggestion-${item.featureId ?? item.query}'),
                onTap: () => pick(item),
                leading: Icon(
                  item.type == SuggestionType.street
                      ? Icons.signpost_outlined
                      : Icons.apartment,
                  color: colors.primary,
                ),
                title: Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textStyle,
                ),
                subtitle: item.subtitle.isEmpty
                    ? null
                    : Text(
                        item.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
              ),
            ),
        ],
      ),
    };
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Material(
          color: colors.surface,
          elevation: 4,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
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
                            style: textStyle?.copyWith(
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
      ),
    );
  }
}
