import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether the introductory tour is currently open.
class OnboardingCubit extends Cubit<bool> {
  OnboardingCubit(this._prefs, {required bool showOnLaunch})
    : super(showOnLaunch);

  static const seenKey = 'onboarding.seen';
  final SharedPreferences? _prefs;

  static Future<OnboardingCubit> load(Uri address) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Older versions have no first-launch marker. Preserve the experience
      // for visitors whose previous settings or sign-in identify them.
      final returning =
          prefs.getBool(seenKey) == true ||
          prefs.getKeys().any(
            (key) =>
                key.startsWith('appearance.') || key.startsWith('account.'),
          );
      final linked =
          address.queryParameters.isNotEmpty ||
          (address.fragment.isNotEmpty && address.fragment != '/');
      if (returning || linked) {
        await prefs.setBool(seenKey, true);
        return OnboardingCubit(prefs, showOnLaunch: false);
      }
      return OnboardingCubit(prefs, showOnLaunch: true);
    } catch (_) {
      // Unavailable storage should not force an intro on every reload.
      return OnboardingCubit(null, showOnLaunch: false);
    }
  }

  void open() => emit(true);

  Future<void> closeTour() async {
    emit(false);
    try {
      await _prefs?.setBool(seenKey, true);
    } catch (_) {
      // Closing still works for this session.
    }
  }
}
