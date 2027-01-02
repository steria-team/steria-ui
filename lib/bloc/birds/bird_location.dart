import '../map/geo_location_stub.dart'
    if (dart.library.io) 'bird_location_native.dart'
    if (dart.library.js_interop) '../map/geo_location_web.dart'
    as platform;
import '../map/geo_location_types.dart';

/// A separate entry point keeps the existing building map provider intact.
/// Share a pending permission prompt, never a cached device position.
Future<GeoFix>? _pending;

Future<GeoFix> locateBirdOnce() =>
    _pending ??= platform.locateOnce().whenComplete(() => _pending = null);
