/// Places from the pack of the region: no server is asked for them.
library;

import '../core/geo_math.dart';
import '../offline/pack.dart';
import 'nearby.dart' show kNearbyChips;

class PackPlaces {
  static final _closed = RegExp(r'private|no|permit');
  static final _notAll = RegExp(r'private|no|customers');

  /// The same choice as `kNearby` makes on a server.
  static bool fits(String key, Map t) {
    final amenity = t['amenity'], shop = t['shop'], access = '${t['access'] ?? ''}';
    return switch (key) {
      'fuel' || 'cafe' || 'pharmacy' => amenity == key,
      'parking' => amenity == key && !_closed.hasMatch(access),
      'toilets' => amenity == key && !_notAll.hasMatch(access),
      'supermarket' => shop == key,
      'restaurant' => amenity == 'restaurant' || amenity == 'fast_food',
      'charging' => amenity == 'charging_station',
      'bank' => amenity == 'bank' || amenity == 'atm',
      'hotel' => const {'hotel', 'hostel', 'motel', 'guest_house'}
          .contains(t['tourism']),
      'hospital' => amenity == 'hospital' || amenity == 'clinic',
      _ => false,
    };
  }

  /// Places of one kind within [metres] of any of [points], as a server
  /// would answer; null where the pack does not reach.
  static Future<Map<String, dynamic>?> near(
      String key, List<(double, double)> points, double metres) async {
    // The pack was not made for the other kinds.
    if (!kNearbyChips.contains(key)) return null;
    final rows = await RegionPacks.I
        .rows('places', RegionPacks.tilesNear(points, metres));
    if (rows == null) return null;
    return {
      'elements': [
        for (final r in rows)
          if (r case [final int a, final int o, final Map t] when fits(key, t))
            if (points.any((p) => distanceM(p.$1, p.$2, a / 1e6, o / 1e6) <= metres))
              {'lat': a / 1e6, 'lon': o / 1e6, 'tags': t},
      ],
    };
  }

  /// The tags of the place called [name] by this point.
  static Future<(Map<String, String>, double, double)?> named(double lat, double lon,
      String name, bool Function(String a, String b) same) async {
    if (name.trim().isEmpty) return null;
    final rows = await RegionPacks.I
        .rows('places', RegionPacks.tilesNear([(lat, lon)], 1));
    if (rows == null) return null;
    (Map, double, double)? best;
    var least = 140.0;
    for (final r in rows) {
      if (r case [final int a, final int o, final Map t]) {
        final d = distanceM(lat, lon, a / 1e6, o / 1e6);
        if (d >= least) continue;
        final own = '${t['name'] ?? t['brand'] ?? ''}'.trim();
        if (own.isEmpty || !(own == name || same(name, own))) continue;
        least = d;
        best = (t, a / 1e6, o / 1e6);
      }
    }
    if (best == null) return null;
    return ({for (final e in best.$1.entries) '${e.key}': '${e.value}'}, best.$2, best.$3);
  }

  /// Buildings with a known way in, as `Doors.pick` reads them.
  static Future<List<dynamic>?> doors(double lat, double lon) async {
    final rows = await RegionPacks.I
        .rows('doors', RegionPacks.tilesNear([(lat, lon)], 200));
    if (rows == null) return null;
    final out = <Map<String, dynamic>>[];
    var id = 0;
    for (final r in rows) {
      final [g as List, ds as List] = r as List;
      if (g.length < 6 || ds.isEmpty) continue;
      if (distanceM(lat, lon, (g[0] as num) / 1e6, (g[1] as num) / 1e6) > 300) continue;
      final ring = <Map<String, double>>[], ids = <int>[];
      var a = 0, o = 0;
      for (var i = 0; i + 1 < g.length; i += 2) {
        a += (g[i] as num).toInt();
        o += (g[i + 1] as num).toInt();
        ring.add({'lat': a / 1e6, 'lon': o / 1e6});
      }
      for (final d in ds) {
        final [y as num, x as num, kind, shut as int] = d as List;
        ids.add(++id);
        out.add({
          'type': 'node',
          'id': id,
          'lat': y / 1e6,
          'lon': x / 1e6,
          'tags': {'entrance': '$kind', if (shut == 1) 'access': 'no'},
        });
      }
      out.add({'type': 'way', 'nodes': ids, 'geometry': ring});
    }
    return out;
  }
}

