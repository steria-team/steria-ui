import 'dart:js_interop';

import 'package:web/web.dart' as web;

Uri get appUri => Uri.parse(web.document.baseURI);

/// Loads the build made at [buildTime] and restarts the app.
///
/// A plain reload could start the old build again: browsers, above all an app
/// on the iPhone home screen, take main.dart.js from their cache for 10
/// minutes. So every file of the app is first brought up to date in the cache.
Future<void> reload(String buildTime) async {
  final base = appUri;
  final code = base.resolve('main.dart.js').toString();
  final source = await _refresh(code);
  if (!source.contains(buildTime)) {
    throw Exception('the new build is not served yet');
  }

  final entries = web.window.performance.getEntriesByType('resource').toDart;
  final files = {
    base.toString(),
    base.resolve('flutter_bootstrap.js').toString(),
    for (final entry in entries)
      if (entry.name.startsWith(base.toString()) &&
          !entry.name.contains('version.json'))
        entry.name,
  }..remove(code);
  await Future.wait([
    for (final file in files)
      // The new build may not have this file any more.
      _refresh(file).then((_) {}, onError: (_) {}),
  ]);
  // The bootstrap can say that this launch follows an explicit update.
  // This is a one-tab, one-load hint, not a completed-install marker.
  try {
    web.window.sessionStorage.setItem('steria.update.pending', '1');
  } catch (_) {
    // Blocked storage must never prevent the actual reload.
  }
  web.window.location.reload();
}

/// Asks the server whether [url] changed and updates the copy in the cache.
Future<String> _refresh(String url) async {
  final response = await web.window
      .fetch(url.toJS, web.RequestInit(cache: 'no-cache'))
      .toDart
      .timeout(const Duration(seconds: 60));
  if (!response.ok) throw Exception('$url: ${response.status}');
  // The copy is complete only after the whole body is read.
  final text = await response.text().toDart.timeout(const Duration(seconds: 60));
  return text.toDart;
}
