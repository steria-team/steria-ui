import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../map/geo_location_types.dart';

Future<GeoFix> locateOnce() async {
  if (!Platform.isAndroid && !Platform.isIOS) throw GeoFailure.unsupported;
  return mobileBirdFix(GeolocatorPlatform.instance);
}

/// Only the explicit location and nearby actions reach this function.
/// No stream, last-known position, settings redirect or background service.
@visibleForTesting
Future<GeoFix> mobileBirdFix(GeolocatorPlatform provider) async {
  try {
    if (!await provider.isLocationServiceEnabled())
      throw GeoFailure.unavailable;
    var permission = await provider.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await provider.requestPermission();
    }
    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      throw GeoFailure.denied;
    }
    final pos = await provider.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      ),
    );
    final fix = GeoFix(LatLng(pos.latitude, pos.longitude), pos.accuracy);
    if (!fix.isValid) throw GeoFailure.unavailable;
    return fix;
  } on GeoFailure {
    rethrow;
  } on PermissionDeniedException {
    throw GeoFailure.denied;
  } on TimeoutException {
    throw GeoFailure.timeout;
  } on MissingPluginException {
    throw GeoFailure.unsupported;
  } catch (_) {
    throw GeoFailure.unavailable;
  }
}
