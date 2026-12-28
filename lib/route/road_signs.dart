/// Traffic lights and stop signs on the road ahead, from OpenStreetMap.
library;

import 'dart:math' as math;

import '../core/geo_math.dart';
import 'overpass.dart';
import 'pack_roads.dart';
import 'route_track.dart';

class RoadSign {
  const RoadSign(this.s, this.lat, this.lon, {this.stop = false});

  /// Metres from the start of the route.
  final double s;
  final double lat, lon;
  final bool stop;
}

class RoadSigns {
  /// One request covers this many metres.
  static const reach = 12000.0;

  static Future<List<RoadSign>?> load(
      Overpass api, RouteTrack track, double from) async {
    final to = math.min(track.length, from + reach);
    if (await PackRoads.signs(track, from, to) case final own?) {
      _remember(own);
      return read(own, track, from, to);
    }
    final line = [
      for (var s = from; s < to; s += 35) track.pointAt(s),
      track.pointAt(to),
    ].map((p) => '${p[0].toStringAsFixed(5)},${p[1].toStringAsFixed(5)}');
    final body = await api.query(
      '[out:json][timeout:20];'
      '(node(around:14,${line.join(',')})["highway"~"^(traffic_signals|stop)\$"];'
      // Many lights are only written on the crossing in front of them.
      'node(around:14,${line.join(',')})["highway"="crossing"]["crossing"="traffic_signals"];'
      'node(around:14,${line.join(',')})["highway"="crossing"]["crossing:signals"="yes"];)->.n;'
      '.n out body;'
      '(node.n["highway"="stop"];node.n["traffic_signals:direction"];)->.s;'
      'way(bn.s)["highway"];out body geom;',
      minGap: const Duration(seconds: 1),
    );
    if (body is! Map || body['elements'] is! List || body['remark'] != null) {
      return null;
    }
    final got = body['elements'] as List;
    _remember(got);
    return read(got, track, from, to);
  }

  static void _remember(List<dynamic> got) {
    if (_seen.length > 6000) _seen.clear();
    for (final e in got) {
      if (e is Map) _seen['${e['type']}${e['id']}'] = e;
    }
  }

  /// Everything loaded so far, for a new route over the same streets.
  static final Map<String, Map> _seen = {};

  static List<RoadSign> known(RouteTrack track, double from) =>
      read(_seen.values.toList(), track, from,
          math.min(track.length, from + reach));

  static List<RoadSign> read(
      List<dynamic> elements, RouteTrack track, double from, double to) {
    final ways = [
      for (final w in elements)
        if (w is Map && w['type'] == 'way') w,
    ];
    final out = <RoadSign>[];
    for (final n in elements) {
      if (n is! Map || n['type'] != 'node') continue;
      final lat = (n['lat'] as num).toDouble(), lon = (n['lon'] as num).toDouble();
      final m = track.match(lat, lon,
          from: math.max(0, from - 20), to: to + 20, maxOffset: 9);
      if (m == null) continue;
      final t = n['tags'] as Map? ?? const {};
      final stop = t['highway'] == 'stop';
      final way = t[stop ? 'direction' : 'traffic_signals:direction'];
      if ((stop || way == 'forward' || way == 'backward') &&
          !_faces(n, way, ways, m.bearing)) {
        continue;
      }
      out.add(RoadSign(m.s, lat, lon, stop: stop));
    }
    out.sort((a, b) => a.s.compareTo(b.s));
    // The lights of one junction are shown once.
    final kept = <RoadSign>[];
    for (final r in out) {
      final last = kept.where((k) => k.stop == r.stop).lastOrNull;
      if (last == null || r.s - last.s > 45) kept.add(r);
    }
    return kept;
  }

  /// A sign is meant for those who drive up to the junction it stands at.
  static bool _faces(Map n, Object? way, List<Map> ways, double course) {
    final id = (n['id'] as num).toInt();
    for (final w in ways) {
      final ids = w['nodes'], g = w['geometry'];
      if (ids is! List || g is! List || ids.length != g.length) continue;
      final i = ids.indexWhere((v) => (v as num).toInt() == id);
      if (i < 0 || g.length < 2) continue;
      double lat(int k) => ((g[k] as Map)['lat'] as num).toDouble();
      double lon(int k) => ((g[k] as Map)['lon'] as num).toDouble();
      double run(int a, int b) {
        var d = 0.0;
        for (var k = a; k < b; k++) {
          d += distanceM(lat(k), lon(k), lat(k + 1), lon(k + 1));
        }
        return d;
      }

      final forward = switch (way) {
        'forward' => true,
        'backward' => false,
        _ => run(i, g.length - 1) <= run(0, i),
      };
      final a = i == g.length - 1 ? i - 1 : i;
      final b = bearingDeg(lat(a), lon(a), lat(a + 1), lon(a + 1));
      if (bearingGap(forward ? b : b + 180, course) < 60) return true;
    }
    return false;
  }
}
