/// Follows a public transport trip: walk to the stop, wait, ride, get off.
/// The position decides; the timetable only fills in underground.
library;

import 'dart:async';
import 'dart:math' as math;

import '../core/geo_math.dart';
import 'route_track.dart';
import 'transit_model.dart';

enum RidePhase { walk, wait, ride }

class TransitCallbacks {
  const TransitCallbacks({
    required this.onLeg,
    required this.onBoard,
    required this.onExitSoon,
    required this.onMissed,
    required this.onArrive,
  });

  /// Another leg has begun.
  final void Function(int index) onLeg;
  final void Function() onBoard;

  /// The next stop is the one to get off at.
  final void Function() onExitSoon;

  /// The vehicle left without the rider.
  final void Function() onMissed;
  final void Function() onArrive;
}

class TransitSession {
  TransitSession(this.plan, this._cb, {DateTime Function()? clock})
      : _now = clock ?? DateTime.now {
    _enter(0);
  }

  final TransitItinerary plan;
  final TransitCallbacks _cb;
  final DateTime Function() _now;

  int _leg = 0;
  RidePhase _phase = RidePhase.walk;
  bool _arrived = false;
  Timer? _tick;

  late RouteTrack _track;

  /// Metres along the line of every stop still to come, the exit last.
  List<double> _stops = const [];
  double _s = 0;
  bool _soon = false;
  DateTime? _boarded;
  DateTime? _missedAt;
  Duration _delay = Duration.zero;

  double? _lat, _lon;
  DateTime? _seen;

  int get index => _leg;
  TransitLeg get leg => plan.legs[_leg];
  RidePhase get phase => _phase;
  RouteTrack get track => _track;
  double get s => _s;
  bool get arrived => _arrived;

  /// Stops to go, the exit included.
  int get stopsLeft => _stops.where((x) => x > _s + 30).length;
  double get remainM => math.max(0, _track.length - _s);

  /// Fresh delays of the rides, against the times of the plan.
  final Map<int, (Duration, Duration)> _live = {};

  void live(int i, DateTime depart, DateTime arrive) {
    final l = plan.legs[i];
    _live[i] = (depart.difference(l.depart), arrive.difference(l.arrive));
  }

  Duration _lateAt(int i) => _live[i]?.$1 ?? _delay;

  /// Minutes behind the timetable at the next boarding.
  int lateMin(int i) {
    final l = plan.legs[i], at = l.planned;
    if (at == null || (!l.realTime && _live[i] == null)) return 0;
    return (l.depart.add(_live[i]?.$1 ?? Duration.zero).difference(at).inSeconds /
            60)
        .round();
  }

  /// The ride going on or the next one, -1 when only walking is left.
  int get nextRide {
    for (var i = _leg; i < plan.legs.length; i++) {
      if (!plan.legs[i].isWalk) return i;
    }
    return -1;
  }

  DateTime get departs => leg.depart.add(_lateAt(_leg));

  /// Expected arrival, never earlier than the legs ahead allow.
  DateTime get eta {
    final i = nextRide;
    final planned = plan.arrive.add(i < 0 ? _delay : _live[i]?.$2 ?? _delay);
    final least = _now().add(Duration(seconds: _leastLeft()));
    return planned.isAfter(least) ? planned : least;
  }

  int _leastLeft() {
    var sum = 0.0;
    for (var i = _leg + 1; i < plan.legs.length; i++) {
      sum += plan.legs[i].durationSec;
    }
    final f = _track.length <= 0 ? 1.0 : remainM / _track.length;
    return (sum + leg.durationSec * f).round();
  }

  bool get _underground =>
      leg.mode == TransitMode.subway || leg.mode == TransitMode.rail;

  void start() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 3), (_) => tick());
  }

  void dispose() => _tick?.cancel();

  void _enter(int i) {
    _leg = i;
    _phase = leg.isWalk ? RidePhase.walk : RidePhase.wait;
    _track = RouteTrack(leg.points);
    _s = 0;
    _soon = false;
    _boarded = null;
    _missedAt = null;
    _stops = [
      for (final p in leg.stops)
        if (_track.match(p.lat, p.lon) case final m?) m.s,
      _track.length,
    ];
  }

  /// To another leg, also by the rider's own choice.
  void go(int i) {
    if (_arrived || i < 0) return;
    if (i >= plan.legs.length) return _finish();
    _enter(i);
    _cb.onLeg(i);
  }

  void _finish() {
    if (_arrived) return;
    _arrived = true;
    dispose();
    _cb.onArrive();
  }

  /// The walking guidance has reached the end of this leg.
  void walked() {
    if (_phase == RidePhase.walk) go(_leg + 1);
  }

  bool get _sees =>
      _seen != null && _now().difference(_seen!).inSeconds < 25;

  double _to(double lat, double lon) => distanceM(_lat!, _lon!, lat, lon);

  void onLocation(double lat, double lon,
      {double accuracy = 5, double speed = 0}) {
    if (_arrived) return;
    if (accuracy <= 50) {
      _lat = lat;
      _lon = lon;
      _seen = _now();
      switch (_phase) {
        case RidePhase.walk:
          _onWalk(speed);
        case RidePhase.wait:
          _onWait(speed);
        case RidePhase.ride:
          _onRide(speed);
      }
    }
    tick();
  }

  /// The place on the line of [l], or null when the position is off it.
  TrackMatch? _along(RouteTrack t, {double from = 0}) =>
      t.match(_lat!, _lon!, from: from, maxOffset: 90);

  void _onWalk(double speed) {
    if (_leg + 1 < plan.legs.length && !plan.legs[_leg + 1].isWalk) {
      final next = plan.legs[_leg + 1];
      final m = _along(RouteTrack(next.points));
      if (m != null && m.s > 300 && speed > 5) {
        go(_leg + 1);
        return _board(m.s);
      }
    }
    // The line may end at the entrance while the point is inside a building.
    final last = _leg == plan.legs.length - 1;
    final end = _track.line.last;
    final d = math.min(_to(leg.toLat, leg.toLon), _to(end[0], end[1]));
    if (d < (last ? 20 : 35)) go(_leg + 1);
  }

  void _onWait(double speed) {
    final m = _along(_track);
    if (m == null) return;
    if ((m.s > 120 && speed > 3) || m.s > 350) _board(m.s);
  }

  void _board(double s) {
    _phase = RidePhase.ride;
    _s = s;
    _boarded = _now();
    final late = _boarded!.difference(leg.depart);
    _delay = late > Duration.zero ? late : Duration.zero;
    _cb.onBoard();
  }

  void _onRide(double speed) {
    final m = _along(_track, from: math.max(0, _s - 200));
    if (m != null && m.s > _s) _s = m.s;
    if (_to(leg.toLat, leg.toLon) < 70 && remainM < 250 && speed < 4) {
      go(_leg + 1);
    }
  }

  /// What the clock tells when the position does not.
  void tick() {
    if (_arrived) return;
    final now = _now();
    switch (_phase) {
      case RidePhase.walk:
        final last = _leg == plan.legs.length - 1;
        if (!_sees &&
            !last &&
            _leg > 0 &&
            now.isAfter(leg.arrive.add(_delay + const Duration(seconds: 30)))) {
          return go(_leg + 1);
        }
        _checkMissed(now, _leg + 1, const Duration(seconds: 60));
      case RidePhase.wait:
        final left = now.isAfter(departs.add(const Duration(seconds: 20)));
        final atStop = _sees && _to(leg.fromLat, leg.fromLon) < 200;
        if (left && (!_sees || (_underground && atStop))) return _board(0);
        if (!_underground) {
          _checkMissed(now, _leg, const Duration(minutes: 4));
        }
      case RidePhase.ride:
        final spent = now.difference(_boarded!).inSeconds;
        if (!_sees && leg.durationSec > 0) {
          final byClock =
              _track.length * (spent / leg.durationSec).clamp(0.0, 1.0);
          if (byClock > _s) _s = byClock;
          if (spent > leg.durationSec + 25) return go(_leg + 1);
        }
        if (!_soon && stopsLeft <= 1) {
          _soon = true;
          _cb.onExitSoon();
        }
    }
  }

  void _checkMissed(DateTime now, int ride, Duration grace) {
    if (!_sees || ride >= plan.legs.length || plan.legs[ride].isWalk) return;
    final at = plan.legs[ride].depart.add(_lateAt(ride) + grace);
    if (!now.isAfter(at)) return;
    if (_missedAt != null && now.difference(_missedAt!).inSeconds < 60) return;
    _missedAt = now;
    _cb.onMissed();
  }
}
