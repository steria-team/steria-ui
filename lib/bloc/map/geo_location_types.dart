import 'package:latlong2/latlong.dart';

enum GeoFailure { denied, unavailable, timeout, unsupported }

class GeoFix {
  const GeoFix(this.point, this.accuracy);

  final LatLng point;

  final double accuracy;

  bool get isValid => point.isValid && accuracy.isFinite && accuracy >= 0;
}
