/// Keeps the marker in place while the phone lies still: indoors the
/// position wanders by tens of metres.
library;

import 'dart:math' as math;

import '../core/geo_math.dart';

class StillFilter {
  double? _lat, _lon;
  double _accuracy = 0;
  int _away = 0;

  double get lat => _lat ?? 0;
  double get lon => _lon ?? 0;

  /// False when the fix is only noise around the last accepted place.
  bool accept(double lat, double lon,
      {required double accuracy, double speed = 0, double speedAccuracy = 0}) {
    final la = _lat, lo = _lon;
    if (la == null || lo == null) return _take(lat, lon, accuracy);
    final d = distanceM(la, lo, lat, lon);
    final walking = accuracy <= 30 &&
        speed > 0.7 &&
        speed > speedAccuracy * 1.2;
    if (walking) return _take(lat, lon, accuracy);
    if (accuracy < _accuracy * 0.6) return _take(lat, lon, accuracy);
    if (d < math.max(12, math.min(accuracy * 1.2, 90))) {
      _away = 0;
      return false;
    }
    // One stray fix is not a move.
    if (++_away < 3) return false;
    return _take(lat, lon, accuracy);
  }

  bool _take(double lat, double lon, double accuracy) {
    _lat = lat;
    _lon = lon;
    _accuracy = accuracy;
    _away = 0;
    return true;
  }
}
