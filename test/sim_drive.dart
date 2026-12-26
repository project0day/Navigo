/// Drives along a route without moving: a source of made-up GPS fixes.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:navigo/route/nav_session.dart';
import 'package:navigo/route/route_service.dart';
import 'package:navigo/route/route_track.dart';

class SimDrive {
  SimDrive(this.route, this.onFix) : track = RouteTrack(route.line);

  final LuxRoute route;
  final RouteTrack track;
  final void Function(NavFix f) onFix;

  Timer? _timer;
  double _s = 0;
  double _v = 0;
  final _rnd = math.Random(7);

  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      onFix(step(1, DateTime.now()));
      if (_s >= track.length) stop();
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  double _planned(double s) {
    var m = 0.0;
    for (final st in route.steps) {
      m += st.meters;
      if (m >= s && st.seconds > 0) {
        return (st.meters / st.seconds).clamp(1.2, 38.0);
      }
    }
    return route.seconds > 0 ? route.meters / route.seconds : 10;
  }

  /// Slows down for bends and for the end of the route.
  double _target() {
    var v = _planned(_s);
    final here = track.bearingAt(_s);
    for (final ahead in const [15.0, 30.0, 50.0]) {
      final gap = bearingGap(here, track.bearingAt(_s + ahead));
      if (gap > 35) v = math.min(v, 5 + ahead * 0.12);
    }
    return math.min(v, 1.5 + (track.length - _s) * 0.25);
  }

  NavFix step(double dt, DateTime now) {
    final want = _target();
    _v += (want - _v).clamp(-3.5 * dt, 2.2 * dt);
    _v = math.max(0.8, _v);
    _s = math.min(track.length, _s + _v * dt);
    final p = track.pointAt(_s);
    double noise() => (_rnd.nextDouble() - 0.5) * 5;
    return NavFix(
      lat: p[0] + noise() / 110574,
      lon: p[1] + noise() / (111320 * math.cos(p[0] * math.pi / 180)),
      time: now,
      heading: track.bearingAt(_s),
      speed: _v,
    );
  }
}
