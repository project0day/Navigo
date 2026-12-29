/// A route line measured in metres from its start.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../core/geo_math.dart';

class TrackMatch {
  const TrackMatch(this.s, this.offset, this.bearing);

  /// Metres from the start of the line.
  final double s;

  /// Metres between the point and the line.
  final double offset;
  final double bearing;
}

/// Smallest angle between two bearings, 0..180.
double bearingGap(double a, double b) {
  final d = (a - b).abs() % 360;
  return d > 180 ? 360 - d : d;
}

class RouteTrack {
  RouteTrack(this.line) : _cum = Float64List(line.length) {
    for (var i = 1; i < line.length; i++) {
      _cum[i] = _cum[i - 1] +
          distanceM(line[i - 1][0], line[i - 1][1], line[i][0], line[i][1]);
    }
  }

  /// [lat, lon] pairs.
  final List<List<double>> line;
  final Float64List _cum;

  double get length => _cum.isEmpty ? 0 : _cum.last;

  double cumAt(int vertex) => _cum[vertex.clamp(0, _cum.length - 1)];

  /// The segment that contains [s].
  int segmentAt(double s) {
    var lo = 0, hi = line.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (_cum[mid] <= s) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  List<double> pointAt(double s) {
    if (line.length < 2) return line.first;
    final x = s.clamp(0.0, length);
    final i = segmentAt(x);
    final len = _cum[i + 1] - _cum[i];
    final t = len <= 0 ? 0.0 : (x - _cum[i]) / len;
    final a = line[i], b = line[i + 1];
    return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];
  }

  double bearingAt(double s, {double back = 4, double ahead = 12}) {
    final a = pointAt(math.max(0, s - back));
    final b = pointAt(math.min(length, s + ahead));
    return bearingDeg(a[0], a[1], b[0], b[1]);
  }

  /// The best place on the line between [from] and [to]. A [heading] makes
  /// segments that run another way less attractive.
  TrackMatch? match(
    double lat,
    double lon, {
    double from = 0,
    double to = double.infinity,
    double? heading,
    double maxOffset = 400,
  }) {
    if (line.length < 2) return null;
    final kx = 111320 * math.cos(deg2rad(lat));
    const ky = 110574.0;
    final first = segmentAt(math.max(0, from));
    final last = to >= length ? line.length - 2 : segmentAt(math.max(0, to));
    TrackMatch? best;
    var bestCost = double.infinity;
    for (var i = first; i <= last; i++) {
      final ax = (line[i][1] - lon) * kx, ay = (line[i][0] - lat) * ky;
      final bx = (line[i + 1][1] - lon) * kx, by = (line[i + 1][0] - lat) * ky;
      if ((ax > maxOffset && bx > maxOffset) ||
          (ax < -maxOffset && bx < -maxOffset) ||
          (ay > maxOffset && by > maxOffset) ||
          (ay < -maxOffset && by < -maxOffset)) {
        continue;
      }
      final dx = bx - ax, dy = by - ay;
      final len2 = dx * dx + dy * dy;
      final t =
          len2 == 0 ? 0.0 : (-(ax * dx + ay * dy) / len2).clamp(0.0, 1.0);
      final cx = ax + dx * t, cy = ay + dy * t;
      final off = math.sqrt(cx * cx + cy * cy);
      if (off > maxOffset || off >= bestCost) continue;
      final brg = (rad2deg(math.atan2(dx, dy)) + 360) % 360;
      final cost =
          heading == null ? off : off + bearingGap(brg, heading) / 180 * 60;
      if (cost < bestCost) {
        bestCost = cost;
        best = TrackMatch(_cum[i] + (_cum[i + 1] - _cum[i]) * t, off, brg);
      }
    }
    return best;
  }

  /// Every separate time the line comes within [radius] of a point.
  List<TrackMatch> passes(double lat, double lon, double radius) {
    final out = <TrackMatch>[];
    if (line.length < 2) return out;
    final dLat = radius / 110574;
    final dLon = radius / (111320 * math.max(0.05, math.cos(deg2rad(lat))));
    var lastHit = -1e9;
    for (var i = 0; i + 1 < line.length; i++) {
      final a = line[i], b = line[i + 1];
      if ((a[0] < lat - dLat && b[0] < lat - dLat) ||
          (a[0] > lat + dLat && b[0] > lat + dLat) ||
          (a[1] < lon - dLon && b[1] < lon - dLon) ||
          (a[1] > lon + dLon && b[1] > lon + dLon)) {
        continue;
      }
      final m = match(lat, lon,
          from: _cum[i], to: (_cum[i] + _cum[i + 1]) / 2, maxOffset: radius);
      if (m == null) continue;
      if (out.isNotEmpty && _cum[i] - lastHit < 2 * radius) {
        if (m.offset < out.last.offset) out.last = m;
      } else {
        out.add(m);
      }
      lastHit = _cum[i + 1];
    }
    return out;
  }

  /// Vertices that keep the drawn shape within a few metres.
  late final List<int> _shape = _simplify(length > 100000 ? 3 : 1);

  /// The line from its start to [s], light enough to redraw every second.
  /// The line from [a] to [b] along the track.
  List<List<double>> slice(double a, double b) {
    if (line.length < 2 || b <= a) return const [];
    final from = a.clamp(0.0, length), to = b.clamp(0.0, length);
    final i = segmentAt(from), j = segmentAt(to);
    return [
      pointAt(from),
      for (var k = i + 1; k <= j; k++) line[k],
      pointAt(to),
    ];
  }

  List<List<double>> traveled(double s) {
    if (s <= 0 || line.length < 2) return const [];
    final seg = segmentAt(s.clamp(0.0, length));
    return [
      for (final i in _shape)
        if (i <= seg) line[i],
      if (!_shape.contains(seg)) line[seg],
      pointAt(s),
    ];
  }

  List<int> _simplify(double tolerance) {
    final keep = <int>{0, line.length - 1};
    final stack = <(int, int)>[(0, line.length - 1)];
    while (stack.isNotEmpty) {
      final (a, b) = stack.removeLast();
      if (b - a < 2) continue;
      final pa = line[a], pb = line[b];
      final kx = 111320 * math.cos(deg2rad(pa[0]));
      const ky = 110574.0;
      final dx = (pb[1] - pa[1]) * kx, dy = (pb[0] - pa[0]) * ky;
      final len2 = dx * dx + dy * dy;
      var worst = 0.0, at = -1;
      for (var i = a + 1; i < b; i++) {
        final px = (line[i][1] - pa[1]) * kx, py = (line[i][0] - pa[0]) * ky;
        final t =
            len2 == 0 ? 0.0 : ((px * dx + py * dy) / len2).clamp(0.0, 1.0);
        final ex = px - dx * t, ey = py - dy * t;
        final d = ex * ex + ey * ey;
        if (d > worst) {
          worst = d;
          at = i;
        }
      }
      if (worst > tolerance * tolerance) {
        keep.add(at);
        stack
          ..add((a, at))
          ..add((at, b));
      }
    }
    return keep.toList()..sort();
  }
}
