/// The way into a building, from OpenStreetMap.
library;

import 'dart:math' as math;

import '../core/dlog.dart';
import '../core/geo_math.dart';
import '../route/overpass.dart';
import 'pack_places.dart';

typedef Door = (double lat, double lon);

class Doors {
  Doors._();
  static final Doors I = Doors._();

  final Map<String, Door?> _have = {};

  static String _key(double lat, double lon) =>
      '${lat.toStringAsFixed(5)},${lon.toStringAsFixed(5)}';

  /// Known by now, without asking.
  Door? peek(double lat, double lon) => _have[_key(lat, lon)];

  Future<Door?> of(Overpass api, double lat, double lon) async {
    final key = _key(lat, lon);
    if (_have.containsKey(key)) return _have[key];
    final at = '${lat.toStringAsFixed(6)},${lon.toStringAsFixed(6)}';
    final own = await PackPlaces.doors(lat, lon);
    final body = own != null
        ? {'elements': own}
        : await api.query(
      '[out:json][timeout:10];way["building"](around:90,$at);out body geom;'
      'node(w)["entrance"];out body;',
      minGap: const Duration(milliseconds: 500),
    );
    if (body is! Map || body['elements'] is! List) return null;
    final d = pick(body['elements'] as List, lat, lon);
    if (_have.length > 200) _have.clear();
    DLog.w('place', 'door ${d == null ? 'none' : '${distanceM(lat, lon, d.$1, d.$2).round()}m'}');
    return _have[key] = d;
  }

  static const _shut = {'service', 'emergency', 'exit', 'garage', 'no'};

  /// The entrance of the building the point stands in; the main one, or else
  /// the nearest.
  static Door? pick(List<dynamic> elements, double lat, double lon) {
    final own = <int>{};
    for (final w in elements) {
      if (w is! Map || w['type'] != 'way') continue;
      final g = w['geometry'], ids = w['nodes'];
      if (g is! List || ids is! List || !_inside(g, lat, lon)) continue;
      own.addAll([for (final i in ids) (i as num).toInt()]);
    }
    Door? best;
    var least = double.infinity;
    for (final n in elements) {
      if (n is! Map || n['type'] != 'node') continue;
      if (!own.contains((n['id'] as num).toInt())) continue;
      final t = n['tags'] as Map? ?? const {};
      final kind = '${t['entrance']}';
      if (_shut.contains(kind) || t['access'] == 'no') continue;
      final la = (n['lat'] as num).toDouble(), lo = (n['lon'] as num).toDouble();
      final d = distanceM(lat, lon, la, lo) - (kind == 'main' ? 60 : 0);
      if (d < math.min(least, 150)) {
        least = d;
        best = (la, lo);
      }
    }
    return best;
  }

  static bool _inside(List<dynamic> ring, double lat, double lon) {
    var hit = false;
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final a = ring[i], b = ring[j];
      if (a is! Map || b is! Map) return false;
      final ay = a['lat'] as num, ax = a['lon'] as num;
      final by = b['lat'] as num, bx = b['lon'] as num;
      if ((ay > lat) != (by > lat) &&
          lon < (bx - ax) * (lat - ay) / (by - ay) + ax) {
        hit = !hit;
      }
    }
    return hit;
  }
}
