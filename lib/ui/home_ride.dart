part of 'home_screen.dart';

/// Public transport: the plan and the trip.
extension _HomeRide on _HomeScreenState {
  Future<void> _planTransit(LuxPlace? from, LuxPlace to, int token) async {
    final state = context.read<AppState>();
    final fLat = from?.lat ?? lat;
    final fLon = from?.lon ?? lon;
    try {
      Future<List<TransitItinerary>> ask() => transit.plan(
            fromLat: fLat,
            fromLon: fLon,
            toLat: to.lat,
            toLon: to.lon,
            toLabel: to.name,
            when: state.transitWhen,
          );
      final list = await ask().catchError((Object e) async {
        DLog.w('ride', 'plan $e');
        if (e is NoTrips) throw e;
        await Future<void>.delayed(const Duration(milliseconds: 700));
        return ask();
      });
      if (!mounted || token != _routeToken) return;
      state.showTransitOptions(list);
      final plan = state.transitPlan;
      if (plan == null) {
        state.failRouting(S.of('transitFail'));
        return;
      }
      await engine.drawRoute(null); // a transit plan replaces road lines
      await engine.drawTraveled(const []);
      await engine.setIncidents(const []);
      await engine.setCameras(const []);
      _lastIncidentPts = const [];
      await _showTransitPlan(plan);
      await engine.clearSelection();
      unawaited(state.addRecent(to));
      if (from != null) _keepTrip(state);
      unawaited(PinNames.resolve(state, geocoding));
    } catch (e) {
      DLog.w('ride', 'plan failed $e');
      if (!mounted || token != _routeToken) return;
      state.failRouting(e is NoTrips
          ? pt('noTrips')
          : '${S.of('transitFail')} — ${S.of('checkNet')}');
    }
  }

  /// Switch the drawn departure option (chips in the preview card).
  Future<void> _pickTransitPlan(int i) async {
    final state = context.read<AppState>();
    final plan = state.selectTransitPlan(i);
    if (plan != null) await _showTransitPlan(plan);
  }

  Future<void> _showTransitPlan(TransitItinerary plan) async {
    await engine.drawTransit([
      for (final leg in plan.legs)
        TransitLineLeg(leg.points, walk: leg.isWalk, color: leg.color),
    ]);
    if (!mounted) return;
    await _drawEnds(context.read<AppState>());
    if (!mounted) return;
    await engine.fitLine(
      [for (final leg in plan.legs) ...leg.points],
      top: 120,
      bottom: MediaQuery.sizeOf(context).height * 0.6,
    );
  }

  Future<void> _startTransitRide() async {
    final state = context.read<AppState>();
    final plan = state.transitPlan;
    if (plan == null || !_originIsDevice(state)) return;
    NavNotifications.requestPermissions();
    NavNotifications.keepScreenOn(true);
    NavNotifications.allowPip(true);
    location.guide(true);
    _navOverview = false;
    _northUp = false;
    _update(() => followMe = true);
    await navCam.start('nav-puck-person', plan.legs.first.points);
    if (!mounted) return;
    _puckSig = '';
    if (navCam.live) _syncPuck(state);
    _ride(plan);
    _take(NavFix(lat: lat, lon: lon, time: DateTime.now()));
    if (navCam.live) await navCam.follow(true);
  }

  /// Makes [plan] the running trip.
  void _ride(TransitItinerary plan) {
    final state = context.read<AppState>();
    transitRide?.dispose();
    nav = null;
    _notifSig = '';
    late final TransitSession ride;
    ride = transitRide = TransitSession(
      plan,
      TransitCallbacks(
        onLeg: (i) {
          DLog.w('ride', 'leg $i ${plan.legs[i].mode.name}');
          _enterLeg(ride);
        },
        onBoard: () {
          DLog.w('ride', 'on board, stops ${ride.stopsLeft}');
          voice?.speak('${countOf(ride.stopsLeft, 'stopsCount')}. '
              '${S.of('rideExit')}: ${ride.leg.toName}');
          _showRide();
        },
        onExitSoon: () {
          voice?.speak('${S.of('exitAt')}: ${ride.leg.toName}',
              level: VoiceLevel.now);
          if (state.hapticsOn) HapticFeedback.heavyImpact();
          _showRide();
        },
        onMissed: () => _replanRide(ride),
        onArrive: _arrive,
      ),
    );
    state.startTransit(plan);
    unawaited(_drawEnds(state));
    ride.start();
    _rideTick?.cancel();
    _rideTick = Timer.periodic(const Duration(seconds: 3), (_) => _showRide());
    _enterLeg(ride);
  }

  void _enterLeg(TransitSession ride) {
    if (!mounted || transitRide != ride) return;
    final leg = ride.leg;
    nav = null;
    unawaited(engine.drawTraveled(const []));
    unawaited(navCam.route(leg.points));
    if (leg.isWalk) {
      if (leg.toName.isNotEmpty) {
        voice?.speak('${S.of('walkTo')} ${leg.toName}');
      }
      // Inside a station the way is on the signs.
      final outside = ride.index == 0 || ride.index == ride.plan.legs.length - 1;
      if (outside || leg.distanceM > 150) unawaited(_walkLeg(ride));
    } else {
      final to = leg.headsign.isNotEmpty ? leg.headsign : leg.toName;
      voice?.speak('${S.of('boardAt')}: ${leg.line}, $to. '
          '${S.of('rideDeparts')} ${rideClock(ride.departs)}');
    }
    _showRide();
  }

  /// Turn-by-turn directions for the walking leg.
  Future<void> _walkLeg(TransitSession ride) async {
    if (_walkBusy) return;
    _walkBusy = true;
    final i = ride.index, leg = ride.leg;
    LuxRoute r;
    try {
      r = await routes.fetchRoute(
        mode: TravelMode.foot,
        fromLat: lat,
        fromLon: lon,
        toLat: leg.toLat,
        toLon: leg.toLon,
      );
    } catch (e) {
      DLog.w('ride', 'walk route $e');
      r = LuxRoute(
        line: leg.points,
        meters: leg.distanceM,
        seconds: leg.durationSec.toDouble(),
        steps: [
          RouteStep(
            name: '',
            maneuver: 'arrive|',
            meters: leg.distanceM,
            seconds: leg.durationSec.toDouble(),
            lat: leg.toLat,
            lon: leg.toLon,
          ),
        ],
      );
    } finally {
      _walkBusy = false;
    }
    if (!mounted || transitRide != ride) return;
    if (ride.index != i || r.line.length < 2) {
      if (ride.phase == RidePhase.walk && nav == null) return _walkLeg(ride);
      return;
    }
    final last = i == ride.plan.legs.length - 1;
    nav = NavSession(
      r,
      TravelMode.foot,
      NavCallbacks(
        onProgress: () {},
        onPrompt: (p) {
          if (last || !p.next.arrive) _prompt(p);
        },
        onReroute: () => _walkLeg(ride),
        onArrive: ride.walked,
      ),
      after: nav,
    );
    DLog.w('ride', 'walk ${r.meters.round()}m, ${r.steps.length} steps');
    unawaited(navCam.route(r.line));
    _take(NavFix(lat: lat, lon: lon, time: DateTime.now()));
  }

  void _rideFix(NavFix f, AppState state) {
    final ride = transitRide!;
    _lastFix = f;
    ride.onLocation(f.lat, f.lon, accuracy: f.accuracy, speed: f.speed);
    if (transitRide != ride || ride.arrived) return;
    if (nav != null) {
      _guide(f, state);
      if (transitRide != ride) return;
    } else {
      _rideCam(ride, f);
    }
    _showRide();
  }

  void _rideCam(TransitSession ride, NavFix f, {double? speed}) {
    final riding = ride.phase == RidePhase.ride;
    final zoom = riding ? 15.3 : 16.8;
    if (navCam.live) {
      unawaited(navCam.fix(
        onRoute: riding,
        s: ride.s,
        lat: f.lat,
        lon: f.lon,
        speed: speed ?? f.speed,
        bearing: heading,
        zoom: _pip ? zoom - 1.1 : zoom,
        tilt: riding ? 40 : 25,
      ));
    } else {
      _syncPuck(context.read<AppState>());
      _slowFollow();
    }
  }

  void _slowFollow() {
    if (!followMe) return;
    _followDebounce ??= Timer(const Duration(milliseconds: 900), () {
      _followDebounce = null;
      if (!mounted || !followMe || (nav == null && transitRide == null)) return;
      _moveProgrammatic(() => engine.navFollow(lat, lon, heading));
    });
  }

  /// Screen, line and notification for the current moment of the ride.
  void _showRide() {
    final ride = transitRide;
    if (!mounted || ride == null || ride.arrived) return;
    final state = context.read<AppState>();
    final n = nav;
    final f = _lastFix;
    if (ride.phase == RidePhase.ride &&
        f != null &&
        DateTime.now().difference(f.time).inSeconds > 25) {
      // Underground the marker goes by the timetable.
      _rideCam(ride, f,
          speed: ride.track.length / math.max(30, ride.leg.durationSec));
    }
    final len = n?.track.length ?? ride.track.length;
    final done = n?.s ?? ride.s;
    state.updateRide(RideView(
      index: ride.index,
      phase: ride.phase,
      departs: ride.departs,
      eta: ride.eta,
      stopsLeft: ride.stopsLeft,
      legProgress: len <= 0 ? 0 : (done / len).clamp(0.0, 1.0),
      guided: n != null,
      lateMin: ride.leg.isWalk ? 0 : ride.lateMin(ride.index),
    ));
    _watchClosing(state);
    unawaited(_askLive(ride));
    unawaited(_drawRide());
    _noteRide(state, ride);
  }

  /// The trip still ahead.
  Future<void> _drawRide() async {
    final ride = transitRide;
    if (ride == null) return;
    final track = nav?.track ?? ride.track;
    final s = nav?.s ?? ride.s;
    await engine.drawTransit([
      TransitLineLeg(
        [track.pointAt(s), ...track.line.skip(track.segmentAt(s) + 1)],
        walk: ride.leg.isWalk,
        color: ride.leg.color,
      ),
      for (final leg in ride.plan.legs.skip(ride.index + 1))
        TransitLineLeg(leg.points, walk: leg.isWalk, color: leg.color),
    ]);
  }

  void _noteRide(AppState state, TransitSession ride) {
    if (_notifThrottle?.isActive ?? false) return;
    final n = nav, next = n?.next;
    final start = state.navStartedAt ?? DateTime.now();
    final spent = DateTime.now().difference(start).inSeconds.toDouble();
    final left = state.remainingSeconds;
    var (title, text) = rideText(state);
    var icon = transitModeIcon(ride.leg.mode);
    if (n != null && next != null) {
      final (num, unit) = navDistance(state, n.nextM);
      title = n.offRoute
          ? S.of('rerouting')
          : '$num $unit';
      text = '${maneuverTitle(next.step.key)} · '
          '${S.of('trTo')} ${ride.leg.toName}';
      icon = maneuverIcon(next.step.key);
    }
    final note = NavNote(
      title: title,
      text: text,
      progress: spent + left <= 0 ? 0 : spent / (spent + left),
      eta: rideClock(ride.eta),
      etaLabel: S.of('arrivalAt'),
      done: '${S.of('elapsed')} ${state.formatDuration(spent)}',
      left: '${S.of('leftLabel')} ${state.formatDuration(left)}',
      sound: S.of(state.voiceOn ? 'soundOff' : 'soundOnAgain'),
      soundOn: state.voiceOn,
      stop: S.of('stop'),
      icon: icon,
    );
    if (note.sig == _notifSig) return;
    _notifSig = note.sig;
    _notifThrottle = Timer(const Duration(milliseconds: 2500), () {});
    unawaited(NavNotifications.guide(note));
  }

  /// Delays of the ride ahead, once a minute.
  Future<void> _askLive(TransitSession ride) async {
    final now = DateTime.now();
    if (now.difference(_liveAt).inSeconds < 60) return;
    final i = ride.nextRide;
    if (i < 0) return;
    final leg = ride.plan.legs[i];
    if (leg.depart.difference(now).inMinutes > 90) return;
    _liveAt = now;
    try {
      final run = await transit.live(leg);
      if (!mounted || transitRide != ride || ride.arrived || run == null) return;
      final waiting = ride.nextRide == i && ride.phase != RidePhase.ride;
      if (run.cancelled) {
        if (waiting) {
          DLog.w('ride', 'cancelled ${leg.line}');
          await _replanRide(ride, why: pt('runCancelled', {'l': leg.line}));
        }
        return;
      }
      if (run.depart == null || run.arrive == null) return;
      final before = ride.lateMin(i);
      ride.live(i, run.depart!, run.arrive!);
      final late = ride.lateMin(i);
      if (late != before) DLog.w('ride', '${leg.line} late $before -> $late');
      final told = '$i/$late';
      if (waiting && late >= 2 && (late - before).abs() >= 2 && told != _lateTold) {
        _lateTold = told;
        final text = pt('runLate', {'l': leg.line, 'n': '$late'});
        voice?.speak(text);
        _say(text);
      }
    } catch (e) {
      DLog.w('ride', 'live $e');
    }
  }

  Future<void> _replanRide(TransitSession ride, {String? why}) async {
    final to = context.read<AppState>().destination;
    if (_replanning || to == null) return;
    _replanning = true;
    DLog.w('ride', 'missed leg ${ride.index}, replan');
    try {
      final list = await transit.plan(
        fromLat: lat,
        fromLon: lon,
        toLat: to.lat,
        toLon: to.lon,
        toLabel: to.name,
      );
      if (!mounted || transitRide != ride || ride.arrived) return;
      voice?.speak(why ?? S.of('rideMissed'));
      _say(why ?? S.of('rideMissed'));
      _ride(list.first);
    } catch (e) {
      DLog.w('ride', 'replan $e');
    } finally {
      _replanning = false;
    }
  }
}
