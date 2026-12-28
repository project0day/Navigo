/// Turn-by-turn session: matching to the route, progress, prompts,
/// off-route detection and arrival.
library;

import 'dart:math' as math;

import '../core/app_state.dart' show TravelMode;
import '../core/geo_math.dart';
import 'route_service.dart';
import 'route_track.dart';

/// One GPS position.
class NavFix {
  const NavFix({
    required this.lat,
    required this.lon,
    required this.time,
    this.heading,
    this.speed = 0,
    this.accuracy = 5,
  });
  final double lat, lon;
  final DateTime time;

  /// Course over ground; null when standing.
  final double? heading;
  final double speed;
  final double accuracy;
}

/// A step the driver has to act on.
class Maneuver {
  const Maneuver(this.s, this.step, {this.via = -1});

  /// Metres from the start of the route.
  final double s;
  final RouteStep step;

  /// Index of the stop reached here, or -1.
  final int via;

  bool get arrive => step.maneuver.startsWith('arrive');
}

enum PromptKind { keepOn, ahead, now }

class NavPrompt {
  const NavPrompt(this.kind, this.next, this.distance, {this.then});
  final PromptKind kind;
  final Maneuver next;
  final double distance;

  /// A second maneuver that follows at once.
  final Maneuver? then;
}

class NavCallbacks {
  NavCallbacks({
    required this.onProgress,
    required this.onPrompt,
    required this.onReroute,
    required this.onArrive,
    this.onStop,
  });
  final void Function() onProgress;
  final void Function(NavPrompt p) onPrompt;
  final void Function() onReroute;
  final void Function() onArrive;

  /// An intermediate stop was reached.
  final void Function(int index)? onStop;
}

class NavSession {
  /// [after] is the session this one replaces: its reroute pauses go on, so
  /// a bad position cannot ask for a new route again and again.
  NavSession(this.route, this.mode, this._cb, {NavSession? after})
      : track = RouteTrack(route.line) {
    if (after != null) {
      _asks = after._asks;
      _askAfter = after._askAfter;
    }
    _build();
  }

  final LuxRoute route;
  final TravelMode mode;
  final NavCallbacks _cb;
  final RouteTrack track;

  final List<Maneuver> maneuvers = [];

  /// Step boundaries: metres and seconds from the start.
  final List<(double, double)> _clock = [];

  double _s = 0;
  double _speed = 0;
  bool _placed = false;
  DateTime? _last;
  DateTime? _began;

  int _next = 0;
  int _stage = 0;
  int _viasDone = 0;
  bool _arrived = false;

  int _offFixes = 0;
  double? _backFrom;
  DateTime? _calmSince;
  DateTime? _offSince;
  DateTime? _askAfter;
  int _asks = 0;
  int _jumpVotes = 0;
  double _jumpS = 0;

  /// Metres driven along the route.
  double get s => _s;
  double get speed => _speed;
  double get remainM => math.max(0, track.length - _s);
  double get traveledM => _s;

  /// True while the position does not fit the route.
  bool get offRoute => _offSince != null && _offFixes >= 3;

  /// How many intermediate stops are already behind.
  int get viasDone => _viasDone;

  Maneuver? get next => _next < maneuvers.length ? maneuvers[_next] : null;
  Maneuver? get afterNext =>
      _next + 1 < maneuvers.length ? maneuvers[_next + 1] : null;
  double get nextM => next == null ? 0 : math.max(0, next!.s - _s);

  List<List<double>> get traveled => track.traveled(_s);
  List<double> get position => track.pointAt(_s);

  bool get _car => mode == TravelMode.car;

  void _build() {
    var total = 0.0;
    for (final st in route.steps) {
      total += st.meters;
    }
    final k = total > 0 ? track.length / total : 1.0;
    var m = 0.0, t = 0.0;
    var via = 0;
    final steps = route.steps;
    for (var i = 0; i < steps.length; i++) {
      final st = steps[i];
      _clock.add((m, t));
      final last = i == steps.length - 1;
      if (last || !_silent(st)) {
        // Rounding in the step lengths adds up, so look around the spot.
        final near = track.match(st.lat, st.lon,
            from: math.max(0, m - 120), to: m + 120, maxOffset: 60);
        var at = last ? track.length : (near?.s ?? m);
        if (maneuvers.isNotEmpty) at = math.max(at, maneuvers.last.s);
        final stop = !last && st.maneuver.startsWith('arrive');
        maneuvers.add(Maneuver(at, st, via: stop ? via++ : -1));
      }
      m += st.meters * k;
      t += st.seconds;
    }
    _clock.add((track.length, math.max(t, 1)));
  }

  static bool _silent(RouteStep st) {
    final p = st.maneuver.split('|');
    final mod = p.length > 1 ? p[1] : '';
    return switch (p[0]) {
      'depart' ||
      'new name' ||
      'notification' ||
      'merge' ||
      'exit roundabout' ||
      'exit rotary' =>
        true,
      'continue' || 'turn' => mod == 'straight' || mod.isEmpty,
      _ => false,
    };
  }

  /// Seconds from the start to [s] by the router's own timing.
  double _timeAt(double s) {
    var lo = 0, hi = _clock.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (_clock[mid].$1 <= s) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final a = _clock[lo], b = _clock[hi];
    final len = b.$1 - a.$1;
    final f = len <= 0 ? 1.0 : ((s - a.$1) / len).clamp(0.0, 1.0);
    return a.$2 + (b.$2 - a.$2) * f;
  }

  /// Remaining seconds of the plan.
  double get plannedS => _timeAt(track.length) - _timeAt(_s);

  /// Remaining seconds, corrected by the pace of this trip so far.
  double get remainS {
    final left = _timeAt(track.length) - _timeAt(_s);
    final b = _began, l = _last;
    if (b == null || l == null) return left;
    final spent = l.difference(b).inMilliseconds / 1000;
    final planned = _timeAt(_s) - _timeAt(_startS);
    const prior = 600.0;
    final pace = ((prior + spent) / (prior + planned)).clamp(0.75, 1.6);
    return left * pace;
  }

  double _startS = 0;

  void onLocation(NavFix f) {
    if (_arrived || track.line.length < 2) return;
    final dt = _last == null
        ? 1.0
        : (f.time.difference(_last!).inMilliseconds / 1000).clamp(0.2, 60.0);
    _last = f.time;
    if (_gap == null) _atStart(f);
    _speed = f.speed.isFinite ? math.max(0, f.speed) : 0;
    final heading = _speed > 1.5 ? f.heading : null;

    final limit = switch (mode) {
          TravelMode.car => 35.0,
          TravelMode.bike => 28.0,
          _ => 25.0,
        } +
        math.min(f.accuracy, 50) * 0.5;

    TrackMatch? m;
    final blind = _blindFrom;
    if (!_placed) {
      m = track.match(f.lat, f.lon,
              to: 600, heading: heading, maxOffset: limit * 2) ??
          track.match(f.lat, f.lon, heading: heading, maxOffset: limit * 2);
      if (m != null) {
        _placed = true;
        _s = m.s;
        _startS = m.s;
        _began = f.time;
        _next = _firstAfter(_s);
      }
    } else if (blind != null) {
      // Out of a tunnel: the guess may be ahead of the car or behind it.
      m = track.match(f.lat, f.lon,
          from: blind - 80,
          to: math.max(_s, blind) * 1.0 + (_s - blind) * 0.6 + 400,
          heading: heading,
          maxOffset: limit);
      if (m != null) {
        _blindFrom = null;
        if (m.s < _s) {
          _s = m.s;
          final i = math.max(_firstAfter(_s), 0);
          if (i < _next) {
            _next = i;
            _stage = 2;
          }
        }
      }
    } else {
      final reach = math.max(150.0, _speed * dt * 2.5 + 100);
      m = track.match(f.lat, f.lon,
          from: _s - 80, to: _s + reach, heading: heading, maxOffset: limit);
      m ??= _rejoin(f, heading);
    }

    _approaching = false;
    if (m == null) {
      if (_atStart(f)) {
        _approaching = true;
        _offFixes = 0;
        _offSince = null;
        _cb.onProgress();
        return;
      }
      if (_nearEnd(f)) return _finish();
      _lost(f);
      return;
    }

    final against = heading != null &&
        _speed > 2.5 &&
        bearingGap(heading, m.bearing) > 120;
    if (against) {
      // A wrong course alone proves nothing, the car has to move back too.
      _backFrom ??= m.s;
      if (_backFrom! - m.s > 25) {
        _lost(f);
        return;
      }
    } else {
      _backFrom = null;
      _offFixes = 0;
      _offSince = null;
      _calmSince ??= f.time;
      if (f.time.difference(_calmSince!).inSeconds > 20) {
        _asks = 0;
        _askAfter = null;
      }
    }

    // Noise must not pull the position back.
    if (m.s > _s) _s = m.s;
    _advance();
    _cb.onProgress();
    if (_arrived) return;
    if (remainM < (_car ? 25 : 15) || _nearEnd(f)) return _finish();
    _speak();
  }

  double? _blindFrom;

  /// Goes on without a position, at the last speed, up to [until] metres.
  void coast(DateTime now, double until) {
    final l = _last;
    if (l == null || _arrived || !_placed) return;
    final dt = (now.difference(l).inMilliseconds / 1000).clamp(0.0, 5.0);
    _last = now;
    _blindFrom ??= _s;
    final end = math.min(until, track.length - 60);
    _s = math.max(_s, math.min(end, _s + _speed * dt));
    _offFixes = 0;
    _offSince = null;
    _advance();
    _cb.onProgress();
    _speak();
  }

  /// The driver came back to the route further along it.
  TrackMatch? _rejoin(NavFix f, double? heading) {
    final stop = maneuvers
        .where((m) => m.via >= _viasDone)
        .map((m) => m.s)
        .fold(double.infinity, math.min);
    final m = track.match(f.lat, f.lon,
        from: _s, to: stop, heading: heading, maxOffset: 22);
    if (m == null ||
        (heading != null && bearingGap(heading, m.bearing) > 50)) {
      _jumpVotes = 0;
      return null;
    }
    _jumpVotes = (m.s - _jumpS).abs() < 200 ? _jumpVotes + 1 : 1;
    _jumpS = m.s;
    if (_jumpVotes < 3) return null;
    _jumpVotes = 0;
    return m;
  }

  bool _approaching = false;
  double? _gap;

  /// Still on the way from the door or the car park to the route.
  bool get approaching => _approaching;

  /// The trip starts beside the road: that is not leaving the route.
  bool _atStart(NavFix f) {
    if (_s > 40) return false;
    final a = track.line.first;
    final d = distanceM(f.lat, f.lon, a[0], a[1]);
    final gap = _gap ??= d;
    if (d < gap) _gap = d;
    return gap < 400 && d < _gap! + 40;
  }

  bool _nearEnd(NavFix f) {
    if (remainM > 120 || !_placed) return false;
    final e = track.line.last;
    return distanceM(f.lat, f.lon, e[0], e[1]) < (_car ? 30 : 18);
  }

  void _finish() {
    if (_arrived) return;
    _arrived = true;
    _s = track.length;
    _cb.onArrive();
  }

  void _lost(NavFix f) {
    if (f.accuracy > 80) return;
    _offFixes++;
    _calmSince = null;
    _offSince ??= f.time;
    if (_offFixes < 3 || f.time.difference(_offSince!).inSeconds < 2) return;
    if (_askAfter != null && f.time.isBefore(_askAfter!)) return;
    const waits = [8, 15, 30, 60];
    _askAfter = f.time
        .add(Duration(seconds: waits[math.min(_asks++, waits.length - 1)]));
    _cb.onReroute();
  }

  /// The request never reached a server: try again soon, without a growing pause.
  void rerouteUnreachable(DateTime now) {
    _asks = math.max(0, _asks - 1);
    _askAfter = now.add(const Duration(seconds: 6));
  }

  int _firstAfter(double s) {
    final i = maneuvers.indexWhere((m) => m.s > s + 1);
    return i < 0 ? maneuvers.length : i;
  }

  void _advance() {
    final pass = _car ? 6.0 : 3.0;
    var moved = false;
    while (_next < maneuvers.length - 1 && _s > maneuvers[_next].s + pass) {
      final m = maneuvers[_next];
      if (m.via >= 0) _reached(m.via);
      _next++;
      moved = true;
    }
    if (!moved) return;
    _stage = _chained ? 2 : 0;
    _chained = false;
    if (nextM > (_car ? 2500 : 700)) {
      _cb.onPrompt(NavPrompt(PromptKind.keepOn, next!, nextM));
    }
  }

  void _reached(int via) {
    if (via < _viasDone) return;
    _viasDone = via + 1;
    _cb.onStop?.call(via);
  }

  bool _greeted = false;
  bool _chained = false;

  /// What will be said next, as far as it can be known.
  List<NavPrompt> coming() {
    final m = next;
    if (m == null || nextM > 3000) return const [];
    final (_, main, near) = _leads();
    final n = afterNext;
    return [
      if (_stage < 3) NavPrompt(PromptKind.now, m, near),
      if (_stage < 3 && n != null && m.via < 0 && n.s - m.s < (_car ? 250 : 30))
        NavPrompt(PromptKind.now, m, near, then: n),
      if (_stage < 2 && nextM > main) NavPrompt(PromptKind.ahead, m, main - _speed * 0.5),
    ];
  }

  /// Prompt distances for the current speed: early, main, at the turn.
  (double, double, double) _leads() => switch (mode) {
        TravelMode.car => (
            _speed > 21 ? 2000 : 0,
            (_speed * 16 + 80).clamp(200, 800).toDouble(),
            (_speed * 5 + 15).clamp(35, 200).toDouble(),
          ),
        TravelMode.bike => (0, 150, 40),
        _ => (0, 70, 18),
      };

  void _speak() {
    final m = next;
    if (m == null) return;
    final d = nextM;
    final (early, main, near) = _leads();
    if (!_greeted) {
      _greeted = true;
      if (d > main) {
        _cb.onPrompt(NavPrompt(PromptKind.keepOn, m, d));
        return;
      }
    }
    if (d <= near) {
      if (_stage >= 3) return;
      _stage = 3;
      final n = afterNext;
      final close = n != null &&
          m.via < 0 &&
          n.s - m.s < (_car ? (_speed * 9).clamp(70, 250) : 30);
      _chained = close;
      _cb.onPrompt(NavPrompt(PromptKind.now, m, d, then: close ? n : null));
    } else if (d <= main) {
      // Too close to the last prompt: one is enough.
      if (_stage >= 2 || d - near < _speed * 4) return;
      _stage = 2;
      _cb.onPrompt(NavPrompt(PromptKind.ahead, m, d));
    } else if (d <= early && d > main * 1.7) {
      if (_stage >= 1) return;
      _stage = 1;
      _cb.onPrompt(NavPrompt(PromptKind.ahead, m, d));
    }
  }
}
