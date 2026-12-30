import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/app_version.dart';
import 'package:steriaf/data/releases.dart';

/// The release announcement, independently of the selected design.
class ReleaseCubit extends Cubit<Release?> {
  ReleaseCubit(this._prefs, [Release? release]) : super(release);

  static const seenKey = 'release.seenVersion';
  final SharedPreferences? _prefs;

  static Future<ReleaseCubit> load(
    Uri uri, {
    String version = appVersion,
    List<Release> history = releases,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final seen = prefs.getString(seenKey);
      // The onboarding marker and pre-existing user preferences are evidence
      // of an earlier launch. Read this before OnboardingCubit.load writes it.
      final returning =
          seen != null ||
          prefs.getBool('onboarding.seen') == true ||
          prefs.getKeys().any(
            (key) =>
                key.startsWith('appearance.') || key.startsWith('account.'),
          );
      final current = history.where((item) => item.app == version).firstOrNull;
      // First launch does not have two introduction sheets.
      if (!returning) {
        await prefs.setString(seenKey, version);
        return ReleaseCubit(prefs);
      }
      // Let an incoming sign-in or other query-driven flow finish untouched.
      // A Flutter hash route, however, can just be the page where the visitor
      // pressed the global update banner. Keep its route and show the release.
      if (uri.queryParameters.isNotEmpty ||
          seen == version ||
          current == null) {
        return ReleaseCubit(prefs);
      }
      // Do not show old release announcements when a cached/older app loads.
      if (seen != null && !_newer(version, seen)) return ReleaseCubit(prefs);
      return ReleaseCubit(prefs, current);
    } catch (_) {
      // A broken preference store should not trap the user in an overlay.
      return ReleaseCubit(null);
    }
  }

  static bool _newer(String a, String b) {
    final left = a.split('.').map(int.tryParse).toList();
    final right = b.split('.').map(int.tryParse).toList();
    if (left.length != 3 ||
        right.length != 3 ||
        left.any((value) => value == null) ||
        right.any((value) => value == null)) {
      return false;
    }
    for (var i = 0; i < left.length; i++) {
      if (left[i]! != right[i]!) return left[i]! > right[i]!;
    }
    return false;
  }

  Future<void> dismiss() async {
    final version = state?.app;
    if (version == null) return;
    emit(null);
    try {
      await _prefs?.setString(seenKey, version);
    } catch (_) {
      // The sheet still dismisses for the current session.
    }
  }
}
