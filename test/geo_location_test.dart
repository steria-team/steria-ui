import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/map/geo_location.dart';

City _city(List<double> bounds) => City(
  id: 'other',
  name: 'Other',
  lat: 60,
  lon: 31,
  zoom: 13,
  bounds: bounds,
);

void main() {
  const fix = GeoFix(LatLng(59.93, 30.33), 12.5);
  const catalogue = [City.spb];

  if (!kIsWeb) {
    test('non-web platforms report unsupported asynchronously', () async {
      await expectLater(locateOnce(), throwsA(GeoFailure.unsupported));
    });
  }

  test('uses only the supplied cities and longitude-first bounds', () {
    final other = _city([-74.1, 40.6, -73.8, 40.9]);
    final cities = [City.spb, other].reversed;
    expect(cityForFix(fix, cities), same(City.spb));
    expect(
      cityForFix(const GeoFix(LatLng(40.7, -74), 10), cities),
      same(other),
    );
    expect(cityForFix(fix, []), isNull);
    expect(cityForFix(fix, [other]), isNull);
    expect(cityForFix(const GeoFix(LatLng(30.33, 59.93), 5), cities), isNull);
  });

  test('includes edges without expanding bounds by accuracy', () {
    for (final lat in [59.55, 60.25]) {
      for (final lon in [29.4, 31.0]) {
        expect(cityForFix(GeoFix(LatLng(lat, lon), 0), catalogue), City.spb);
      }
    }
    for (final point in const [
      LatLng(59.5499, 30),
      LatLng(60.2501, 30),
      LatLng(60, 29.3999),
      LatLng(60, 31.0001),
    ]) {
      expect(cityForFix(GeoFix(point, 1000), catalogue), isNull);
    }
  });

  test('neither order nor size resolves overlap or a shared edge', () {
    final overlap = _city([30, 59.9, 31.5, 60.1]);
    expect(cityForFix(fix, [City.spb, overlap]), isNull);
    expect(cityForFix(fix, [overlap, City.spb]), isNull);
    final adjacent = _city([31, 59, 32, 61]);
    expect(
      cityForFix(const GeoFix(LatLng(60, 31), 5), [City.spb, adjacent]),
      isNull,
    );
  });

  test('skips malformed, non-finite, reversed and degenerate bounds', () {
    for (final bounds in <List<double>>[
      [],
      [30, 59, 31, 60, 61],
      [double.nan, 59, 31, 60],
      [30, 59, double.infinity, 60],
      [30, -86, 31, 60],
      [30, 59, 31, 86],
      [-181, 59, 31, 60],
      [31, 59, 30, 60],
      [30, 60, 31, 59],
      [30.33, 59, 30.33, 60],
      [30, 59.93, 31, 59.93],
    ]) {
      expect(cityForFix(fix, [_city(bounds), City.spb]), same(City.spb));
    }
  });

  test(
    'rejects invalid positions and accuracy before checking the catalogue',
    () {
      for (final bad in const [
        GeoFix(LatLng(double.nan, 30), 5),
        GeoFix(LatLng(60, double.infinity), 5),
        GeoFix(LatLng(-90.01, 30), 5),
        GeoFix(LatLng(90.01, 30), 5),
        GeoFix(LatLng(60, -180.01), 5),
        GeoFix(LatLng(60, 180.01), 5),
        GeoFix(LatLng(60, 30), -1),
        GeoFix(LatLng(60, 30), double.nan),
        GeoFix(LatLng(60, 30), double.infinity),
      ]) {
        expect(bad.isValid, isFalse);
        expect(cityForFix(bad, catalogue), isNull);
      }
    },
  );
}
