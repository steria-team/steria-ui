import 'package:flutter/widgets.dart';

/// Presentation only: the card loader owns the actual GET and polling;
/// children share one photo-search scene instead of duplicating loaders.
class PhotoLookupScope extends InheritedWidget {
  const PhotoLookupScope({
    super.key,
    required super.child,
    required this.enabled,
    this.pending = false,
    this.running = false,
    this.paused = false,
    this.stage = '',
  });
  final bool enabled, pending, running, paused;
  final String stage;
  bool get showHeader => enabled && (pending || running);
  static PhotoLookupScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PhotoLookupScope>();
  @override
  bool updateShouldNotify(PhotoLookupScope oldWidget) =>
      enabled != oldWidget.enabled ||
      pending != oldWidget.pending ||
      running != oldWidget.running ||
      paused != oldWidget.paused ||
      stage != oldWidget.stage;
}
