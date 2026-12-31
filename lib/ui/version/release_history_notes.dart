import 'package:flutter/material.dart';
import 'package:steriaf/data/releases.dart';

/// What a release brought, on the «Что нового» page of both designs: the short
/// text first, the full list behind «Все изменения». A release without a short
/// text shows everything, nothing is cut automatically.
class ReleaseHistoryNotes extends StatefulWidget {
  const ReleaseHistoryNotes({
    super.key,
    required this.release,
    required this.style,
    required this.accent,
  });

  final Release release;
  final TextStyle style;
  final Color accent;

  @override
  State<ReleaseHistoryNotes> createState() => _ReleaseHistoryNotesState();
}

class _ReleaseHistoryNotesState extends State<ReleaseHistoryNotes>
    with AutomaticKeepAliveClientMixin {
  bool _expanded = false;

  /// An opened list stays open when it is scrolled out of sight and back.
  @override
  bool get wantKeepAlive => _expanded;

  void _toggle() {
    // Anchor before changing a lazy sliver's height as well as after it.
    // Otherwise the old card may be recycled before the post-frame callback.
    Scrollable.ensureVisible(context, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    setState(() => _expanded = !_expanded);
    updateKeepAlive();
    // The two text lists can have very different heights. Anchor the same
    // release after either change so a short expanded list cannot strand
    // the reader among older versions and a long list starts at its notes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final release = widget.release;
    final short = release.highlights.isNotEmpty;
    final shown = short && !_expanded ? release.highlights : release.notes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final note in shown)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(note, style: widget.style),
          ),
        if (short)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Semantics(
              expanded: _expanded,
              child: TextButton(
                key: ValueKey('release-history-toggle-${release.title}'),
                style: TextButton.styleFrom(
                  foregroundColor: widget.accent,
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(48, 48),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onPressed: _toggle,
                child: Text(
                  _expanded ? 'Кратко' : 'Все изменения',
                  semanticsLabel:
                      '${_expanded ? 'Кратко' : 'Все изменения'}, ${release.title}',
                ),
              ),
            ),
          ),
      ],
    );
  }
}
