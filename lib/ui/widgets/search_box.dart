import 'package:flutter/material.dart';

import 'package:steriaf/bloc/suggest/suggest.dart';
import 'package:steriaf/ui/search/house_search.dart';
import 'package:steriaf/ui/style.dart' as style;

/// Search field at the bottom of [child], with the suggestions over it.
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
    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: widget.child),
              Positioned.fill(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: TextFieldTapRegion(
                    child: buildSearch(
                      (context, panel, items) => _panel(panel, items),
                    ),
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
            child: TextFieldTapRegion(child: _field()),
          ),
        ),
      ],
    );
  }

  Widget _field() {
    return Container(
      height: 60,
      child: Material(
        borderRadius: BorderRadius.all(Radius.circular(10)),
        color: Colors.white,
        child: Row(
          children: <Widget>[
            IconButton(
              onPressed: submit,
              tooltip: 'Найти',
              icon: Icon(Icons.search, color: style.main_color),
            ),
            Expanded(
              child: TextField(
                controller: text,
                focusNode: focus,
                onSubmitted: (_) => submit(),
                textInputAction: TextInputAction.search,
                autocorrect: false,
                style: TextStyle(fontSize: 20, color: Colors.black),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  hintStyle: TextStyle(
                    fontSize: 14,
                    color: Colors.grey,
                    fontWeight: FontWeight.bold,
                  ),
                  hintText: currentSearchHint,
                  focusColor: Colors.blue,
                ),
              ),
            ),
            ListenableBuilder(
              listenable: text,
              builder: (context, _) => text.text.isEmpty
                  ? SizedBox(width: 10)
                  : IconButton(
                      onPressed: clear,
                      tooltip: 'Очистить',
                      icon: Icon(Icons.clear, color: Colors.grey),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _panel(SearchPanel panel, List<Suggestion> items) {
    final textStyle = style.main_text_style.copyWith(fontSize: 16);
    final content = switch (panel) {
      SearchPanel.none => null,
      SearchPanel.loading => LinearProgressIndicator(),
      SearchPanel.searching => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(searchLoadingText, style: textStyle),
          ),
        ],
      ),
      SearchPanel.error => Padding(
        padding: const EdgeInsets.all(16),
        child: Semantics(
          liveRegion: true,
          child: Text(
            currentSearchError,
            style: textStyle.copyWith(color: Colors.red),
          ),
        ),
      ),
      SearchPanel.suggestions => ListView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        children: [
          for (final item in items)
            retainSuggestionDuringPress(
              child: ListTile(
                key: ValueKey('suggestion-${item.featureId ?? item.query}'),
                onTap: () => pick(item),
                leading: Icon(
                  item.type == SuggestionType.street
                      ? Icons.signpost_outlined
                      : Icons.apartment,
                  color: style.main_color,
                ),
                title: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textStyle,
                ),
                subtitle: item.subtitle.isEmpty
                    ? null
                    : Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textStyle.copyWith(
                          fontSize: 13,
                          color: Colors.grey[700],
                        ),
                      ),
              ),
            ),
        ],
      ),
    };
    if (content == null) return const SizedBox.shrink();
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Material(
          color: Colors.white,
          elevation: 4,
          borderRadius: BorderRadius.all(Radius.circular(10)),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(width: double.infinity, child: content),
        ),
      ),
    );
  }
}
