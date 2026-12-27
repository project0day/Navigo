/// A faster way around the traffic, offered during a trip.
library;

import 'dart:math' as math;

import 'route_service.dart';
import 'route_track.dart';

class Detour {
  const Detour(this.route, this.saved, this.fork, this.extra, this.closed);
  final LuxRoute route;

  /// Minutes won.
  final int saved;

  /// Metre of the present route where the ways part.
  final double fork;

  /// Metres longer than the present way, less than zero when shorter.
  final double extra;

  /// Leads around a closed road, not a jam.
  final bool closed;

  /// Seconds that are worth another road when [left] seconds remain.
  static double worth(double left) => math.max(180, left * 0.07);

  /// Metre of [now] where [other] leaves it, null when it never does.
  static double? forkOf(RouteTrack now, double from, RouteTrack other) {
    var at = from;
    for (var s = 0.0; s < other.length; s += 25) {
      final p = other.pointAt(s);
      final m = now.match(p[0], p[1],
          from: at - 60, to: at + 200, maxOffset: 30);
      if (m == null) return at;
      at = math.max(at, m.s);
    }
    return null;
  }

  /// How many of sixty points of [a] lie away from [b].
  static int strays(RouteTrack a, RouteTrack b) {
    const n = 60;
    var off = 0;
    for (var i = 0; i <= n; i++) {
      final p = a.pointAt(a.length * i / n);
      final at = b.length * i / n, room = 600 + b.length * 0.05;
      if (b.match(p[0], p[1], from: at - room, to: at + room, maxOffset: 40) ==
          null) {
        off++;
      }
    }
    return off;
  }

  /// The request that makes a router repeat [way]: points along it with their
  /// bearing, of which only the [stops] count as stops. Null when a stop is
  /// not on the way.
  static String? retrace(RouteTrack way, List<(double, double)> stops,
      {double gap = 1500}) {
    final len = way.length;
    final marks = <double, (double, double)>{};
    var last = 0.0;
    for (final (lat, lon) in stops) {
      final m = way.match(lat, lon, from: last, maxOffset: 400);
      if (m == null) return null;
      last = m.s + 1;
      marks[m.s] = (lat, lon);
    }
    final n = (len / gap).floor().clamp(4, 45);
    final all = [
      for (var i = 0; i <= n; i++)
        if (i == 0 ||
            i == n ||
            marks.keys.every((s) => (s - len * i / n).abs() > 80))
          (len * i / n, false),
      for (final s in marks.keys) (s, true),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final pts = <String>[], turns = <String>[], real = <int>[];
    for (final (i, (s, stop)) in all.indexed) {
      final p = way.pointAt(s), v = marks[s];
      final (lat, lon) = stop && v != null ? v : (p[0], p[1]);
      pts.add('${lon.toStringAsFixed(6)},${lat.toStringAsFixed(6)}');
      turns.add(stop ? '' : '${way.bearingAt(s, back: 15, ahead: 15).round() % 360},45');
      if (stop || i == 0 || i == all.length - 1) real.add(i);
    }
    return '${pts.join(';')}?overview=full&geometries=geojson&steps=true'
        '&waypoints=${real.join(';')}&bearings=${turns.join(';')}';
  }
}
