import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:latlong2/latlong.dart';
import 'package:web/web.dart' as web;

import 'geo_location_types.dart';

const _timeout = Duration(seconds: 15);

Future<GeoFix> locateOnce() {
  final result = Completer<GeoFix>();

  void fail(GeoFailure failure) {
    if (!result.isCompleted) result.completeError(failure);
  }

  void success(web.GeolocationPosition? position) {
    if (result.isCompleted) return;
    try {
      final coords = position?.coords;
      if (coords == null) return fail(GeoFailure.unavailable);
      final fix = GeoFix(
        LatLng(coords.latitude, coords.longitude),
        coords.accuracy,
      );
      if (fix.isValid) {
        result.complete(fix);
      } else {
        fail(GeoFailure.unavailable);
      }
    } catch (_) {
      fail(GeoFailure.unavailable);
    }
  }

  void error(web.GeolocationPositionError? error) {
    if (result.isCompleted) return;
    try {
      fail(switch (error?.code) {
        web.GeolocationPositionError.PERMISSION_DENIED => GeoFailure.denied,
        web.GeolocationPositionError.TIMEOUT => GeoFailure.timeout,
        _ => GeoFailure.unavailable,
      });
    } catch (_) {
      fail(GeoFailure.unavailable);
    }
  }

  final timer = Timer(_timeout, () => fail(GeoFailure.timeout));
  try {
    final geo = web.window.navigator.getProperty<web.Geolocation?>(
      'geolocation'.toJS,
    );
    if (!web.window.isSecureContext ||
        geo == null ||
        !geo['getCurrentPosition'].isA<JSFunction>()) {
      fail(GeoFailure.unsupported);
    } else {
      geo.getCurrentPosition(
        success.toJS,
        error.toJS,
        web.PositionOptions(
          enableHighAccuracy: true,
          maximumAge: 0,
          timeout: _timeout.inMilliseconds,
        ),
      );
    }
  } catch (e) {
    final name = e.isA<web.DOMException>()
        ? (e as web.DOMException).name
        : null;
    fail(switch (name) {
      'NotAllowedError' || 'SecurityError' => GeoFailure.denied,
      'TimeoutError' => GeoFailure.timeout,
      'NotSupportedError' => GeoFailure.unsupported,
      _ => GeoFailure.unavailable,
    });
  }
  return result.future.whenComplete(timer.cancel);
}
