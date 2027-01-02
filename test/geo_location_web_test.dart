@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:steriaf/bloc/birds/bird_location.dart';
import 'package:steriaf/bloc/map/geo_location.dart';
import 'package:web/web.dart' as web;

@JS('Object.defineProperty')
external void _define(JSObject target, String key, JSObject descriptor);

void _install(JSObject? geo) {
  final navigator = web.window.navigator;
  _define(
    navigator,
    'geolocation',
    JSObject()
      ..['configurable'] = true.toJS
      ..['value'] = geo,
  );
  addTearDown(() => navigator.delete('geolocation'.toJS));
}

class _Request {
  _Request() {
    _install(JSObject()..['getCurrentPosition'] = _start.toJS);
  }

  int calls = 0;
  late JSFunction success;
  late JSFunction error;
  late web.PositionOptions options;

  void _start(JSFunction ok, JSFunction fail, web.PositionOptions config) {
    calls++;
    success = ok;
    error = fail;
    options = config;
  }

  void respond(double lat, double lon, double accuracy) {
    final coords = JSObject()
      ..['latitude'] = lat.toJS
      ..['longitude'] = lon.toJS
      ..['accuracy'] = accuracy.toJS;
    success.callAsFunction(null, JSObject()..['coords'] = coords);
  }

  void reject(int code) =>
      error.callAsFunction(null, JSObject()..['code'] = code.toJS);
}

void main() {
  test('bird location uses one browser request and releases it after denial', () async {
    final request = _Request();
    final first = locateBirdOnce();
    expect(locateBirdOnce(), same(first));
    expect(request.calls, 1);
    request.reject(1);
    await expectLater(first, throwsA(GeoFailure.denied));
    final retry = locateBirdOnce();
    expect(request.calls, 2);
    expect(request.options.maximumAge, 0);
    request.respond(9.51, 100.05, 12.5);
    expect((await retry).point, const LatLng(9.51, 100.05));
  });

  test(
    'each call requests one fresh fix and ignores duplicate callbacks',
    () async {
      final request = _Request();
      final first = locateOnce();
      expect(request.calls, 1);
      expect(request.options.maximumAge, 0);
      expect(request.options.timeout, inInclusiveRange(1, 15000));
      request.respond(59.93, 30.33, 12.5);
      request.reject(1);
      final fix = await first;
      expect(fix.point, const LatLng(59.93, 30.33));
      expect(fix.accuracy, 12.5);

      final second = locateOnce();
      expect(request.calls, 2);
      request.respond(0, -180, 0);
      expect((await second).point, const LatLng(0, -180));
    },
  );

  for (final (code, failure) in [
    (1, GeoFailure.denied),
    (2, GeoFailure.unavailable),
    (3, GeoFailure.timeout),
    (99, GeoFailure.unavailable),
  ]) {
    test('browser error $code yields $failure', () async {
      final request = _Request();
      final result = locateOnce();
      request.reject(code);
      request.respond(60, 30, 10);
      await expectLater(result, throwsA(failure));
      expect(request.calls, 1);
    });
  }

  test('missing API or method is unsupported', () async {
    _install(null);
    await expectLater(locateOnce(), throwsA(GeoFailure.unsupported));
    _install(JSObject());
    await expectLater(locateOnce(), throwsA(GeoFailure.unsupported));
  });

  test('invalid browser positions are unavailable', () async {
    final request = _Request();
    for (final (lat, lon, accuracy) in [
      (double.nan, 30.0, 5.0),
      (-91.0, 30.0, 5.0),
      (60.0, 181.0, 5.0),
      (60.0, 30.0, -1.0),
      (60.0, 30.0, double.infinity),
    ]) {
      final result = locateOnce();
      request.respond(lat, lon, accuracy);
      await expectLater(result, throwsA(GeoFailure.unavailable));
    }
  });

  test('malformed callbacks fail without waiting for the timeout', () async {
    final request = _Request();
    for (final value in [
      null,
      JSObject(),
      JSObject()..['coords'] = JSObject(),
    ]) {
      final malformed = locateOnce();
      request.success.callAsFunction(null, value);
      await expectLater(malformed, throwsA(GeoFailure.unavailable));
      final missingCode = locateOnce();
      request.error.callAsFunction(null, value);
      await expectLater(missingCode, throwsA(GeoFailure.unavailable));
    }
  });

  test('synchronous exceptions expose only a typed failure', () async {
    for (final (name, failure) in [
      ('SecurityError', GeoFailure.denied),
      ('NotAllowedError', GeoFailure.denied),
      ('TimeoutError', GeoFailure.timeout),
      ('NotSupportedError', GeoFailure.unsupported),
      ('UnknownError', GeoFailure.unavailable),
    ]) {
      void fail() => throw web.DOMException('private details', name);
      _install(JSObject()..['getCurrentPosition'] = fail.toJS);
      await expectLater(locateOnce(), throwsA(failure));
    }
    void unexpected() => throw StateError('private details');
    _install(JSObject()..['getCurrentPosition'] = unexpected.toJS);
    await expectLater(locateOnce(), throwsA(GeoFailure.unavailable));
  });

  testWidgets('unanswered prompt times out and late callbacks are ignored', (
    tester,
  ) async {
    final request = _Request();
    final pending = expectLater(locateOnce(), throwsA(GeoFailure.timeout));
    await tester.pump(const Duration(seconds: 15));
    await pending;
    request.respond(60, 30, 5);
    request.reject(2);
    expect(request.calls, 1);
  });
}
