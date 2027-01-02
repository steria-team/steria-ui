@TestOn('vm')
library;

import 'dart:async';

import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:steriaf/bloc/birds/bird_location.dart';
import 'package:steriaf/bloc/birds/bird_location_native.dart';
import 'package:steriaf/bloc/map/geo_location_stub.dart' as stub;
import 'package:steriaf/bloc/map/geo_location_types.dart';

class _Location extends GeolocatorPlatform {
  bool enabled = true;
  LocationPermission permission = LocationPermission.whileInUse;
  LocationPermission requested = LocationPermission.whileInUse;
  Object? error;
  double accuracy = 20;
  double latitude = 9.51;
  final calls = <String>[];
  LocationSettings? settings;

  @override
  Future<bool> isLocationServiceEnabled() async {
    calls.add('enabled');
    return enabled;
  }

  @override
  Future<LocationPermission> checkPermission() async {
    calls.add('check');
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    calls.add('request');
    return requested;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    calls.add('fix');
    settings = locationSettings;
    if (error case final cause?) throw cause;
    return Position(
      latitude: latitude,
      longitude: 100.05,
      timestamp: DateTime.utc(2027, 1, 2),
      accuracy: accuracy,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
  }
}

void main() {
  test(
    'single foreground fix after a prompt, with a bounded acquisition time',
    () async {
      final fake = _Location()..permission = LocationPermission.denied;
      expect(fake.calls, isEmpty);
      final fix = await mobileBirdFix(fake);
      expect(fake.calls, ['enabled', 'check', 'request', 'fix']);
      expect(fake.settings?.timeLimit, const Duration(seconds: 15));
      expect(fake.settings?.accuracy, LocationAccuracy.high);
      expect(fix.point.latitude, 9.51);
      expect(fix.point.longitude, 100.05);
      expect(fix.accuracy, 20);
    },
  );

  test('an existing grant never prompts or upgrades permission', () async {
    for (final grant in [
      LocationPermission.whileInUse,
      LocationPermission.always,
    ]) {
      final fake = _Location()..permission = grant;
      await mobileBirdFix(fake);
      expect(fake.calls, ['enabled', 'check', 'fix']);
    }
  });

  test(
    'disabled services never prompt and denial never reads a position',
    () async {
      final off = _Location()..enabled = false;
      await expectLater(mobileBirdFix(off), throwsA(GeoFailure.unavailable));
      expect(off.calls, ['enabled']);
      for (final denied in [
        LocationPermission.denied,
        LocationPermission.deniedForever,
        LocationPermission.unableToDetermine,
      ]) {
        final fake = _Location()
          ..permission = denied
          ..requested = LocationPermission.deniedForever;
        await expectLater(mobileBirdFix(fake), throwsA(GeoFailure.denied));
        expect(fake.calls, [
          'enabled',
          'check',
          if (denied == LocationPermission.denied) 'request',
        ]);
      }
    },
  );

  test(
    'invalid positions, permission changes, missing plugins and timeouts',
    () async {
      for (final fake in [
        _Location()..accuracy = -1,
        _Location()..latitude = double.nan,
        _Location()..accuracy = double.infinity,
      ]) {
        await expectLater(mobileBirdFix(fake), throwsA(GeoFailure.unavailable));
      }
      for (final (failure, expected) in [
        (const PermissionDeniedException(null), GeoFailure.denied),
        (TimeoutException('timeout'), GeoFailure.timeout),
        (MissingPluginException(), GeoFailure.unsupported),
        (StateError('disabled during acquisition'), GeoFailure.unavailable),
      ]) {
        await expectLater(
          mobileBirdFix(_Location()..error = failure),
          throwsA(expected),
        );
      }
    },
  );

  test('desktop host and fallback are unsupported, simultaneous taps share only the pending request', () async {
    await expectLater(stub.locateOnce(), throwsA(GeoFailure.unsupported));
    final first = locateBirdOnce();
    expect(locateBirdOnce(), same(first));
    await expectLater(first, throwsA(GeoFailure.unsupported));
    final next = locateBirdOnce();
    expect(next, isNot(same(first)));
    await expectLater(next, throwsA(GeoFailure.unsupported));
  });
}
