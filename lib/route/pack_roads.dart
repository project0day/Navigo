/// Limits, tunnels, lights and stop signs along a route from the pack.
library;

import 'dart:isolate';
import 'dart:math' as math;

import '../offline/pack.dart';
import 'route_track.dart';

/// A stretch of one road under the route, in metres from its start.
typedef RoadPiece = ({double from, double to, int way, Map? tags, bool tunnel});

class PackRoads {
  static const _names = [
    'motorway', 'trunk', 'primary', 'secondary', 'tertiary', //
    'unclassified', 'residential', 'living_street', 'service',
  ];

  static Future<List<dynamic>?> _rows(RouteTrack track, double from, double to) {
    final pts = [
      for (var s = from; s < to; s += 400) track.pointAt(s),
      track.pointAt(to),
    ];
    return RegionPacks.I.rows('roads',
        RegionPacks.tilesNear([for (final p in pts) (p[0], p[1])], 60));
  }

  /// The roads under the whole route, or null when the pack does not cover
  /// it.
  static Future<List<RoadPiece>?> pieces(RouteTrack track) async {
    final rows = await _rows(track, 0, track.length);
    if (rows == null) return null;
    const step = 12.0;
    final along = [
      for (var s = 0.0; s <= track.length; s += step)
        (s, track.pointAt(s)[0], track.pointAt(s)[1],
            track.bearingAt(s, back: 8, ahead: 8)),
    ];
    return Isolate.run(() => match(rows, along, step));
  }

  static List<RoadPiece> match(List<dynamic> rows,
      List<(double, double, double, double)> along, double step) {
    if (along.isEmpty) return const [];
    final lat0 = along.first.$2;
    const ky = 111320.0;
    final kx = ky * math.cos(lat0 * math.pi / 180);
    const cell = 60.0;
    (int, int) at(double x, double y) => ((x / cell).floor(), (y / cell).floor());
    // Only what lies by the route is looked at.
    final wanted = <(int, int)>{};
    for (final (_, la, lo, _) in along) {
      final (x, y) = at(lo * kx, la * ky);
      for (var i = -1; i <= 1; i++) {
        for (var j = -1; j <= 1; j++) {
          wanted.add((x + i, y + j));
        }
      }
    }
    final grid = <(int, int), List<(double, double, double, double, int, double)>>{};
    final seen = <int>{};
    for (final (n, r) in rows.indexed) {
      final id = ((r as List)[0] as num).toInt();
      if (!seen.add(id)) continue;
      final g = r[4] as List;
      var a = 0, o = 0;
      double? px, py;
      for (var i = 0; i + 1 < g.length; i += 2) {
        a += (g[i] as num).toInt();
        o += (g[i + 1] as num).toInt();
        final x = o / 1e5 * kx, y = a / 1e5 * ky;
        if (px != null && py != null) {
          final dx = x - px, dy = y - py;
          final turn = math.atan2(dx, dy) * 180 / math.pi;
          final parts = math.max(1, (math.max(dx.abs(), dy.abs()) / cell).ceil());
          final cells = {
            for (var k = 0; k <= parts; k++)
              at(px + dx * k / parts, py + dy * k / parts),
          };
          for (final c in cells) {
            if (wanted.contains(c)) (grid[c] ??= []).add((px, py, x, y, n, turn));
          }
        }
        px = x;
        py = y;
      }
    }
    final out = <RoadPiece>[];
    int? last;
    for (final (s, la, lo, course) in along) {
      final x = lo * kx, y = la * ky;
      final (cx, cy) = at(x, y);
      int? best;
      var least = 22.0;
      for (var i = -1; i <= 1; i++) {
        for (var j = -1; j <= 1; j++) {
          final here = grid[(cx + i, cy + j)];
          if (here == null) continue;
          for (final (x0, y0, x1, y1, n, turn) in here) {
            final gap = bearingGap(turn, course), lean = math.min(gap, 180 - gap);
            if (lean > 40) continue;
            final dx = x1 - x0, dy = y1 - y0, l = dx * dx + dy * dy;
            final t = l == 0
                ? 0.0
                : (((x - x0) * dx + (y - y0) * dy) / l).clamp(0.0, 1.0);
            final ex = x - x0 - dx * t, ey = y - y0 - dy * t;
            final cost =
                math.sqrt(ex * ex + ey * ey) + lean * 0.12 + (n == last ? 0 : 2.5);
            if (cost < least) {
              least = cost;
              best = n;
            }
          }
        }
      }
      last = best;
      final from = math.max(0.0, s - step / 2), to = s + step / 2;
      final row = best == null ? null : rows[best] as List;
      final way = row == null ? 0 : (row[0] as num).toInt();
      if (out.isNotEmpty && out.last.way == way) {
        final p = out.last;
        out.last = (from: p.from, to: to, way: way, tags: p.tags, tunnel: p.tunnel);
      } else {
        out.add((
          from: from,
          to: to,
          way: way,
          tags: row?[2] is Map ? row![2] as Map : null,
          tunnel: row?[3] == 1,
        ));
      }
    }
    return out;
  }

  /// Lights and stops as the map data has them, for `RoadSigns.read`.
  static Future<List<dynamic>?> signs(RouteTrack track, double from, double to) async {
    final rows = await _rows(track, from, to);
    if (rows == null) return null;
    return Isolate.run(() => elements(rows));
  }

  static List<Map<String, dynamic>> elements(List<dynamic> rows) {
    final out = <Map<String, dynamic>>[];
    final nodes = <int>{}, ways = <int>{};
    for (final r in rows) {
      final lit = (r as List)[5] as List, id = (r[0] as num).toInt();
      if (lit.isEmpty || !ways.add(id)) continue;
      final g = r[4] as List, line = <Map<String, double>>[];
      var a = 0, o = 0;
      for (var i = 0; i + 1 < g.length; i += 2) {
        a += (g[i] as num).toInt();
        o += (g[i + 1] as num).toInt();
        line.add({'lat': a / 1e5, 'lon': o / 1e5});
      }
      final ids = List.filled(line.length, -1);
      for (final l in lit) {
        final [at as int, stop as int, way as int, node as num] = l as List;
        ids[at] = node.toInt();
        if (!nodes.add(node.toInt())) continue;
        out.add({
          'type': 'node',
          'id': node.toInt(),
          ...line[at],
          'tags': {
            'highway': stop == 1 ? 'stop' : 'traffic_signals',
            if (way > 0)
              stop == 1 ? 'direction' : 'traffic_signals:direction':
                  way == 1 ? 'forward' : 'backward',
          },
        });
      }
      out.add({
        'type': 'way',
        'id': id,
        'tags': {'highway': _names[r[1] as int]},
        'nodes': ids,
        'geometry': line,
      });
    }
    return out;
  }
}
