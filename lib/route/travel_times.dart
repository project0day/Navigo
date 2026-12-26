/// How long it takes from here to a saved place, remembered for a while.
library;

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/geo_math.dart';
import 'route_service.dart';
import 'transit_service.dart';

class TravelTimes {
  static final _routes = RouteService();
  static final _transit = TransitService();
  static final Map<String, (DateTime, double)> _known = {};
  static const _fresh = Duration(minutes: 10);

  /// Seconds, or null when there is no answer or nothing worth telling.
  static Future<double?> to(LuxPlace p, LuxCam from, TravelMode mode) async {
    final air = distanceM(from.lat, from.lon, p.lat, p.lon);
    if (air < 150 || air > 800000) return null;
    final key = [
      mode.name,
      for (final v in [from.lat, from.lon]) v.toStringAsFixed(3),
      for (final v in [p.lat, p.lon]) v.toStringAsFixed(4),
    ].join('|');
    final old = _known[key];
    if (old != null && DateTime.now().difference(old.$1) < _fresh) {
      return old.$2;
    }
    try {
      final double s;
      if (mode == TravelMode.transit) {
        final now = DateTime.now();
        final list = await _transit.plan(
          fromLat: from.lat,
          fromLon: from.lon,
          toLat: p.lat,
          toLon: p.lon,
          count: 2,
        );
        s = list.first.arrive.difference(now).inSeconds.toDouble();
      } else {
        final list = await _routes.fetchRoutes(
          mode: mode,
          fromLat: from.lat,
          fromLon: from.lon,
          toLat: p.lat,
          toLon: p.lon,
          alternatives: false,
        );
        s = list.first.seconds;
      }
      _known[key] = (DateTime.now(), s);
      return s;
    } catch (e) {
      DLog.w('route', 'travel time $e');
      return null;
    }
  }
}
