/// GPS stream with permission handling.
library;

import 'dart:async';

import 'package:geolocator/geolocator.dart';

import '../core/geo_math.dart';
import '../route/nav_session.dart' show NavFix;
import 'still_filter.dart';

class LocationStream {
  StreamSubscription<Position>? _sub;

  Future<bool> ensurePermission() async {
    var ok = await Geolocator.isLocationServiceEnabled();
    if (!ok) return false;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    return perm == LocationPermission.whileInUse ||
        perm == LocationPermission.always;
  }

  Future<Position?> lastKnown() async {
    try {
      final p = await Geolocator.getLastKnownPosition();
      if (p == null) return null;
      final fresh = DateTime.now().toUtc()
              .difference(p.timestamp.toUtc())
              .abs() <=
          const Duration(minutes: 3);
      return fresh ? p : null;
    } catch (_) {
      return null;
    }
  }

  Future<Position?> current() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  void Function(NavFix f)? _onFix;
  bool _guiding = false;

  void listen(void Function(NavFix f) onFix) {
    _onFix = onFix;
    _open();
  }

  /// Guidance needs a fix every second, also at a red light.
  void guide(bool on) {
    if (_guiding == on) return;
    _guiding = on;
    if (_sub != null) _open();
  }

  final StillFilter _still = StillFilter();

  Position? _from;
  double? _moved;

  /// The course of the fix, or one worked out from the movement when the
  /// device leaves it at zero.
  double? _course(Position p) {
    final a = _from;
    if (a == null) {
      _from = p;
    } else if (distanceM(a.latitude, a.longitude, p.latitude, p.longitude) >
        8) {
      _moved = bearingDeg(a.latitude, a.longitude, p.latitude, p.longitude);
      _from = p;
    }
    return p.heading.isFinite && p.heading != 0 ? p.heading : _moved;
  }

  void _open() {
    _sub?.cancel();
    _sub = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: _guiding
            ? LocationAccuracy.bestForNavigation
            : LocationAccuracy.high,
        distanceFilter: _guiding ? 0 : 5,
        intervalDuration: Duration(seconds: _guiding ? 1 : 2),
      ),
    ).listen(
      (p) {
        final v = p.speed.isFinite && p.speed > 0 ? p.speed : 0.0;
        final moved = _still.accept(p.latitude, p.longitude,
            accuracy: p.accuracy, speed: v, speedAccuracy: p.speedAccuracy);
        _onFix?.call(NavFix(
          lat: _still.lat,
          lon: _still.lon,
          time: DateTime.now(),
          heading: moved && v > 0.8 ? _course(p) : null,
          speed: moved ? v : 0,
          accuracy: p.accuracy,
        ));
      },
      onError: (_) {},
    );
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
  }
}
