/// Follow camera for guidance. GPS arrives once a second; between fixes the
/// marker runs along the route at the measured speed, and marker and camera
/// are placed together on every frame.
library;

import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:vmap/vmap.dart';

import '../core/dlog.dart';
import '../core/geo_math.dart' show distanceM;
import 'gl/gl.dart' show MapLibreMapController;
import 'over_map.dart';

const _catchUp = 0.9, _ahead = 2.5, _blendFor = 0.9;

/// Where the marker stands on the screen, from the top.
const _puckY = 0.68;

class NavCam {
  NavCam({required this.over, required this.view, required this.onReleased});

  final OverMap over;
  final MapLibreMapController? Function() view;

  /// A finger took the map over.
  final void Function() onReleased;

  /// The marker is on the map; false means the plain one is used.
  bool live = false;
  bool running = false;
  bool following = false;

  String _image = '';
  bool _northUp = false;
  Ticker? _ticker;
  Duration? _last;
  final Stopwatch _clock = Stopwatch()..start();

  List<List<double>> _line = const [];
  List<double> _cum = const [];

  // Last fix.
  bool _on = false, _seen = false;
  double _fixS = 0, _fixLat = 0, _fixLon = 0, _fixV = 0, _fixBrg = 0;
  int _fixAt = 0;

  // What is on the screen.
  double _s = 0, _lat = 0, _lon = 0, _brg = 0;
  double _carryLat = 0, _carryLon = 0;
  double _zoom = 17, _tilt = 50, _camBrg = 0;
  double _wantZoom = 17, _wantTilt = 50;

  VmapCamera? _from;
  double _blend = 1, _time = _blendFor;
  bool _aimed = false;
  Offset _start = Offset.zero;
  _Flight? _flight;
  int _quiet = 0;

  /// The first way down behind the marker takes its time.
  bool _entering = false;
  double _swing = 0;

  VmapController? _held;
  VmapCamera? _mine;
  bool _setting = false;

  VmapController? get _map {
    final m = view()?.map;
    if (!identical(m, _held)) {
      _held?.removeListener(_moved);
      _held = m?..addListener(_moved);
    }
    return m;
  }

  /// Only a finger moves the map while this camera follows.
  void _moved() {
    if (_setting || !following || _mine == null || _held?.camera == _mine) return;
    following = false;
    _mine = null;
    onReleased();
  }

  Future<void> start(String image, List<List<double>> line) async {
    running = true;
    _image = image;
    _northUp = false;
    _seen = false;
    _entering = true;
    _setLine(line);
    live = over.pictures.containsKey(image);
    DLog.w('navcam', 'start puck=$live points=${line.length}');
    _wake();
  }

  Future<void> route(List<List<double>> line) async => _setLine(line);

  /// After a new style or a new map.
  Future<void> style() async {
    if (!running) return;
    live = over.pictures.containsKey(_image);
    _quiet = 0;
    if (following) await follow(true);
  }

  Future<void> follow(bool on) async {
    if (!on) return _endFollow();
    final m = _map;
    if (m == null) return;
    m.stop();
    _from = m.camera;
    _aimed = false;
    _time = _blendFor;
    _blend = 0;
    following = true;
    _mine = null;
    if (running) _wake();
  }

  void _endFollow() {
    following = false;
    _mine = null;
    final m = _map, size = view()?.size;
    if (m == null || size == null || m.camera.padding == EdgeInsets.zero) return;
    final c = m.toLatLng(size.center(Offset.zero));
    if (c != null) m.camera = m.camera.copyWith(center: c, padding: EdgeInsets.zero);
  }

  /// North up and flat, for a map nobody is steering.
  Future<void> level() async {
    final m = _map;
    if (m == null) return;
    await m.easeTo(m.camera.copyWith(bearing: 0, pitch: 0),
        duration: const Duration(milliseconds: 350));
  }

  /// Tilts a level map into the guidance look: pitched, close and 3D.
  Future<void> tilt(double pitch) async {
    final m = _map;
    if (m == null) return;
    final cam = m.camera;
    await m.easeTo(
        cam.copyWith(pitch: pitch, zoom: math.max(cam.zoom, 16.6)),
        duration: const Duration(milliseconds: 500));
  }

  Future<void> north(bool on) async {
    _northUp = on;
    _wake();
  }

  Future<void> stop() async {
    running = false;
    live = false;
    _endFollow();
    _ticker?.stop();
    over.clearTail();
  }

  void dispose() {
    _held?.removeListener(_moved);
    _ticker?.dispose();
  }

  void _wake() {
    _quiet = 0;
    if (!running) return;
    final t = _ticker ??= Ticker(_tick);
    if (t.isActive) return;
    _last = null;
    t.start();
  }

  void _setLine(List<List<double>> line) {
    _line = line;
    var sum = 0.0;
    _cum = [
      for (var i = 0; i < line.length; i++)
        sum += i == 0
            ? 0
            : distanceM(line[i - 1][0], line[i - 1][1], line[i][0], line[i][1]),
    ];
    // The next fix belongs to the new line.
    _on = false;
    _fixLat = _lat - _carryLat;
    _fixLon = _lon - _carryLon;
    _fixV = 0;
    over.clearTail();
  }

  double get _now => _clock.elapsedMicroseconds / 1e6;

  Future<void> fix({
    required bool onRoute,
    required double s,
    required double lat,
    required double lon,
    required double speed,
    required double bearing,
    required double zoom,
    required double tilt,
  }) async {
    final was = _on;
    _on = onRoute && _cum.length > 1;
    _fixS = s;
    _fixLat = lat;
    _fixLon = lon;
    _fixV = speed;
    _fixBrg = bearing;
    _wantZoom = zoom;
    _wantTilt = tilt;
    _fixAt = _clock.elapsedMicroseconds;
    if (!_seen) {
      _seen = true;
      _s = s;
      final (a, o) = _goal();
      _lat = a;
      _lon = o;
      _brg = _camBrg = _on ? _bearingAt(_s) : bearing;
      _zoom = zoom;
      _tilt = tilt;
      _carryLat = _carryLon = 0;
    } else {
      final jump = _on && (s - _s).abs() > 60 + speed * 4;
      if (_on && (!was || jump)) _s = s;
      if (!_on || !was || jump) _carry();
    }
    _wake();
  }

  /// Hides a jump of the goal: the marker glides to it from where it is.
  void _carry() {
    final (a, o) = _goal();
    final near = distanceM(_lat, _lon, a, o) <= 400;
    _carryLat = near ? _lat - a : 0;
    _carryLon = near ? _lon - o : 0;
  }

  double get _age => math.min(_now - _fixAt / 1e6, _ahead);

  (double, double) _goal() {
    if (_on) return _pointAt(_s);
    final d = _fixV * _age, r = _fixBrg * math.pi / 180;
    return (
      _fixLat + d * math.cos(r) / 110574,
      _fixLon + d * math.sin(r) / (111320 * math.cos(_fixLat * math.pi / 180)),
    );
  }

  void _tick(Duration t) {
    final was = _last;
    if (was == null) {
      _last = t;
      return;
    }
    if (!_seen) return;
    final dt = (t - was).inMicroseconds / 1e6;
    // A straight road is drawn at a calmer pace than a turn.
    final lively = following &&
        (_blend < 1 || _swing.abs() > 1 || (_wantZoom - _zoom).abs() > 0.12);
    if (!lively && dt < 0.0155) return;
    _last = t;
    _step(math.min(dt, 0.25));
    // Nothing moves at a red light, so nothing is redrawn.
    if (_quiet > 30) _ticker!.stop();
  }

  void _step(double dt) {
    final lat0 = _lat, lon0 = _lon;
    if (_on) {
      final err = _fixS + _fixV * _age - _s;
      final v = (_fixV + err / _catchUp).clamp(0.0, _fixV * 2 + 12);
      _s = math.min(_s + v * dt, _cum.last);
    }
    final fade = math.exp(-dt / 0.45);
    _carryLat *= fade;
    _carryLon *= fade;
    final (a, o) = _goal();
    _lat = a + _carryLat;
    _lon = o + _carryLon;
    final turned = _turn(_brg, _on ? _bearingAt(_s) : _fixBrg);
    _brg = _wrap(_brg + turned * (1 - math.exp(-dt / 0.22)));
    over.put(_image, LatLng(_lat, _lon), _brg, _tail());

    final goalBrg = _northUp ? 0.0 : _brg, goalTilt = _northUp ? 0.0 : _wantTilt;
    _swing = _turn(_camBrg, goalBrg);
    _camBrg = _wrap(_camBrg + _swing * (1 - math.exp(-dt / 0.35)));
    _zoom += (_wantZoom - _zoom) * (1 - math.exp(-dt / 1.1));
    _tilt += (goalTilt - _tilt) * (1 - math.exp(-dt / 0.6));
    if (_blend < 1) _blend = math.min(1, _blend + dt / _time);
    if (following) _place();

    final still = distanceM(lat0, lon0, _lat, _lon) < 0.004 &&
        turned.abs() < 0.05 &&
        _swing.abs() < 0.05 &&
        (_wantZoom - _zoom).abs() < 0.002 &&
        (goalTilt - _tilt).abs() < 0.05 &&
        _blend >= 1;
    _quiet = still ? _quiet + 1 : 0;
  }

  /// The road right behind the marker, driven between two fixes.
  List<LatLng> _tail() {
    if (!_on) return const [];
    final a = math.max(0.0, math.min(_fixS, _s) - _fixV * 2 - 10);
    if (_s - a < 1) return const [];
    LatLng at(double x) {
      final (la, lo) = _pointAt(x);
      return LatLng(la, lo);
    }

    return [
      at(a),
      for (var i = _segment(a) + 1; i < _cum.length && _cum[i] < _s; i++)
        LatLng(_line[i][0], _line[i][1]),
      at(_s),
    ];
  }

  /// The marker is pinned to a point of the screen and the map turns and
  /// scales around it. While taking over from a free view that point moves
  /// from where the marker is now to its usual place.
  void _place() {
    final m = _map, size = view()?.size;
    if (m == null || size == null || size.isEmpty) return;
    final f = _from, w = size.width, h = size.height;
    if (_blend >= 1 || f == null) {
      _from = null;
      _show(m, size, _lat, _lon, _zoom, _camBrg, _tilt, w / 2, h * _puckY);
      return;
    }
    if (!_aimed) _aim(m, f, size);
    final k = _blend * _blend * (3 - 2 * _blend);
    final b = _wrap(f.bearing + _turn(f.bearing, _camBrg) * k);
    final t = f.pitch + (_tilt - f.pitch) * k;
    final g = _flight;
    if (g == null) {
      _show(m, size, _lat, _lon, f.zoom + (_zoom - f.zoom) * k, b, t,
          _start.dx + (w / 2 - _start.dx) * k, _start.dy + (h * _puckY - _start.dy) * k);
      return;
    }
    final (done, wide) = g.at(k);
    final y0 = _mercY(f.center.latitude);
    final x = f.center.longitude + _turn(f.center.longitude, _lon) * done;
    final y = y0 + (_mercY(_lat) - y0) * done;
    final z = f.zoom + math.log(g.w0 / wide) / math.ln2 + (_zoom - g.z1) * k;
    _show(m, size, _mercLat(y), x, z, b, t, w / 2, h * (0.5 + (_puckY - 0.5) * k));
  }

  /// Picks the way in: around the marker if it is in sight, else a flight.
  void _aim(VmapController m, VmapCamera f, Size size) {
    _aimed = true;
    _flight = null;
    final p = m.toScreen(LatLng(_lat, _lon));
    final near = p != null && (Offset.zero & size).contains(p);
    if (near) {
      _start = p;
      _time = (0.6 + 0.12 * (_zoom - f.zoom).abs()).clamp(_blendFor, 1.6);
    } else {
      final dx = _turn(f.center.longitude, _lon) / 360;
      final dy = _mercY(_lat) - _mercY(f.center.latitude);
      double wide(double z) => size.width / (512 * math.pow(2, z));
      final g = _flight =
          _Flight(wide(f.zoom), wide(_zoom), math.sqrt(dx * dx + dy * dy), _zoom);
      _time = (0.35 * g.length).clamp(_blendFor, 2.2);
    }
    if (_entering) _time = (_time * 1.3).clamp(1.3, 2.6);
    _entering = false;
    DLog.w('navcam', 'take over ${near ? 'around' : 'flight'} '
        'z ${f.zoom.toStringAsFixed(2)}->${_zoom.toStringAsFixed(2)} '
        '${_time.toStringAsFixed(1)}s');
  }

  void _show(VmapController m, Size size, double la, double lo, double z, double b,
      double t, double x, double y) {
    final dx = 2 * x - size.width, dy = 2 * y - size.height;
    _setting = true;
    m.camera = VmapCamera(
      center: LatLng(la, lo),
      zoom: z,
      bearing: b,
      pitch: t,
      padding: EdgeInsets.fromLTRB(
          math.max(dx, 0), math.max(dy, 0), math.max(-dx, 0), math.max(-dy, 0)),
    );
    _mine = m.camera;
    _setting = false;
  }

  static double _mercY(double la) =>
      0.5 - math.log(math.tan(math.pi / 4 + la * math.pi / 360)) / (2 * math.pi);

  static double _mercLat(double y) =>
      360 / math.pi * math.atan(math.exp((0.5 - y) * 2 * math.pi)) - 90;

  int _segment(double x) {
    var lo = 0, hi = _cum.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      _cum[mid] <= x ? lo = mid : hi = mid;
    }
    return lo;
  }

  (double, double) _pointAt(double x) {
    final d = x.clamp(0.0, _cum.last), i = _segment(d);
    final len = _cum[i + 1] - _cum[i];
    final t = len <= 0 ? 0.0 : (d - _cum[i]) / len;
    final a = _line[i], b = _line[i + 1];
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t);
  }

  double _bearingAt(double x) {
    final a = _pointAt(x - 3), b = _pointAt(x + 7);
    final dy = b.$1 - a.$1;
    final dx = (b.$2 - a.$2) * math.cos(a.$1 * math.pi / 180);
    if (dx.abs() + dy.abs() < 1e-9) return _brg;
    return _wrap(math.atan2(dx, dy) * 180 / math.pi);
  }

  static double _wrap(double a) => a % 360;
  static double _turn(double a, double b) => (b - a + 540) % 360 - 180;
}

/// Smooth zoom-out, pan and zoom-in between two views (van Wijk, Nuij).
class _Flight {
  _Flight(this.w0, double w1, this._u1, this.z1) {
    _near = _u1 < w0 * 1e-6;
    if (_near) {
      length = math.log(w1 / w0) / _rho;
      return;
    }
    const r2 = _rho * _rho;
    final b0 = (w1 * w1 - w0 * w0 + r2 * r2 * _u1 * _u1) / (2 * w0 * r2 * _u1);
    final b1 = (w1 * w1 - w0 * w0 - r2 * r2 * _u1 * _u1) / (2 * w1 * r2 * _u1);
    _r0 = _asinh(-b0);
    length = (_asinh(-b1) - _r0) / _rho;
  }

  static const _rho = 1.42;
  final double w0, z1, _u1;
  late final bool _near;
  double _r0 = 0;
  late final double length;

  /// Share of the distance covered and the width in view.
  (double, double) at(double k) {
    final s = length * k;
    if (_near) return (k, w0 * math.exp(_rho * s));
    final r = _rho * s + _r0;
    final done = w0 * (_cosh(_r0) * _sinh(r) / _cosh(r) - _sinh(_r0)) /
        (_rho * _rho * _u1);
    return (done.clamp(0.0, 1.0), w0 * _cosh(_r0) / _cosh(r));
  }

  static double _asinh(double x) =>
      x < 0 ? -_asinh(-x) : math.log(x + math.sqrt(x * x + 1));
  static double _cosh(double x) => (math.exp(x) + math.exp(-x)) / 2;
  static double _sinh(double x) => (math.exp(x) - math.exp(-x)) / 2;
}
