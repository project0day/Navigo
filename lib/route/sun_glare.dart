/// Where on the way ahead a low sun will shine into the driver's eyes.
library;

import 'dart:math' as math;

import '../core/sky.dart';
import 'route_track.dart';

class Glare {
  const Glare(this.from, this.to, this.start, this.end);

  /// Metres of the route.
  final double from, to;
  final DateTime start, end;

  double get length => to - from;
}

/// Looks [reach] metres ahead of [s], assuming an even pace of [seconds] for
/// the [track] that is left.
List<Glare> sunGlare(
  RouteTrack track,
  double s,
  double seconds,
  DateTime now, {
  bool Function(double s)? covered,
  double reach = 60000,
}) {
  final left = track.length - s;
  if (left < 300 || seconds <= 0) return const [];
  final pace = seconds / left;
  const step = 200.0;
  final end = math.min(track.length, s + reach);
  final out = <Glare>[];
  double? from, last;
  DateTime at(double x) =>
      now.add(Duration(milliseconds: ((x - s) * pace * 1000).round()));
  void close() {
    final a = from, b = last;
    from = null;
    if (a == null || b == null) return;
    final prev = out.lastOrNull;
    if (prev != null && a - prev.to < 900) {
      out.last = Glare(prev.from, b, prev.start, at(b));
    } else {
      out.add(Glare(a, b, at(a), at(b)));
    }
  }

  for (var x = s; x <= end; x += step) {
    final p = track.pointAt(x);
    final sun = sunPoint(at(x), p[0], p[1]);
    final hit = sunDazzles(sun, track.bearingAt(x, back: 60, ahead: 140)) &&
        !(covered?.call(x) ?? false);
    if (hit) {
      from ??= x;
      last = math.min(x + step, track.length);
    } else {
      close();
    }
  }
  close();
  return [
    for (final g in out)
      if (g.length >= 600 && g.end.difference(g.start).inSeconds >= 25) g,
  ];
}
