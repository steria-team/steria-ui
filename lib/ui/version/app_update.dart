import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:steriaf/app_version.dart';

import 'reload_stub.dart' if (dart.library.js_interop) 'reload_web.dart'
    as platform;

/// A build on the site that is newer than the running one.
class AppUpdate {
  const AppUpdate({required this.version, required this.buildTime});

  final String version;

  /// As in version.json and in the code of that build.
  final String buildTime;
}

/// Finds and loads new builds of the web app. The site publishes the time of
/// its build in version.json, so a build is found even if its version number
/// is the same. Tests replace [instance].
class AppUpdater {
  const AppUpdater();

  static AppUpdater instance = const AppUpdater();

  /// Null in builds that cannot update themselves: native and local ones.
  DateTime? get runningBuild => kIsWeb ? appUpdatedAt : null;

  Future<AppUpdate?> check() async {
    final running = runningBuild;
    if (running == null) return null;
    // The query gets past the caches of the browser and of GitHub Pages.
    final uri = platform.appUri.resolve(
        'version.json?t=${DateTime.now().millisecondsSinceEpoch}');
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('no version.json: ${res.statusCode}');
    }
    final body = json.decode(res.body) as Map<String, dynamic>;
    final buildTime = body['build_time'] as String? ?? '';
    final built = DateTime.tryParse(buildTime);
    if (built == null || !built.isAfter(running)) return null;
    return AppUpdate(version: body['version'] as String, buildTime: buildTime);
  }

  /// Restarts the app with [update]. Throws if it cannot be loaded yet.
  Future<void> install(AppUpdate update) => platform.reload(update.buildTime);
}
