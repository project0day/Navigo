part of 'home_screen.dart';

/// Guidance by car, by bike and on foot.
extension _HomeGuide on _HomeScreenState {
  void _guide(NavFix f, AppState state) {
    final n = nav!;
    final under = limits.tunnelAt(n.s);
    // Under ground the phone guesses by radio masts: worse than no position.
    if (under != null && under.$2 - n.s > 60 && f.accuracy > 35) return;
    _lastFix = f;
    _seenAt = DateTime.now();
    Journal.I.add(f);
    n.onLocation(f);
    if (nav != n) return;
    _showGuide(n, f, state);
  }

  /// Keeps the marker going through a tunnel, where satellites are silent.
  void _blindTick() {
    final n = nav;
    if (!mounted || n == null || n.mode != TravelMode.car) return;
    final state = context.read<AppState>();
    if (transitRide != null || n.offRoute || n.speed < 2) return;
    final under = limits.tunnelAt(n.s) ?? limits.tunnelAt(n.s + 40);
    if (under == null) return;
    final now = DateTime.now();
    if (now.difference(_seenAt).inMilliseconds < 1800) return;
    n.coast(now, under.$2 + 30);
    if (nav != n) return;
    final p = n.position;
    lat = p[0];
    lon = p[1];
    heading = n.track.bearingAt(n.s);
    _showGuide(
      n,
      NavFix(lat: lat, lon: lon, time: now, heading: heading, speed: n.speed),
      state,
    );
  }

  Future<void> _tunnelTheme(NavSession n, AppState state) async {
    // Turns a moment before the portal, so the change is over inside.
    final ahead = n.speed * 1.2;
    final under = !n.offRoute &&
        (limits.tunnelAt(n.s + ahead) != null ||
            (state.inTunnel && limits.tunnelAt(n.s) != null));
    if (under == state.inTunnel || _tunnelBusy) return;
    _tunnelBusy = true;
    DLog.w('nav', 'tunnel=$under at ${n.s.round()}m');
    _tunnelBusy = false;
    state.setTunnel(under);
  }

  void _showGuide(NavSession n, NavFix f, AppState state) {
    final off = n.offRoute;
    unawaited(_tunnelTheme(n, state));
    state.speedKmh = n.speed * 3.6;
    state.speedLimitKmh = off ? null : limits.at(n.s);
    _watchCams(n, state, off);
    if (!off) _foretell(n);
    if (transitRide == null) {
      _watchSun(n, state, off);
      _watchTraffic(n, state, off);
      if (!off) unawaited(_watchSigns(n));
    }
    if (transitRide == null) _watchClosing(state);
    final next = n.next, after = n.afterNext;
    final goal = transitRide?.leg.toName ?? state.destination?.name ?? '';
    state.navView = NavView(
      key: next?.step.key ?? 'continue|straight',
      road: next == null || next.arrive
          ? (next != null && next.via < 0 ? goal : '')
          : next.step.road,
      exit: next?.step.exit ?? '',
      distance: n.nextM,
      lanes: next?.step.lanes ?? const [],
      then: next != null && after != null && after.s - next.s < 220
          ? after.step.key
          : null,
      offRoute: off,
      offline: _offline,
      photo: off || next == null || next.arrive || n.nextM > 600 || !state.onlineInfoOn
          ? null
          : TurnPhotos.I.of(next.step),
    );
    if (next != null && n.nextM < 2500) TurnPhotos.I.warm(next.step);
    if (transitRide == null) {
      final pace = state.traffic.pace;
      state.updateProgress(n.remainM,
          pace == null ? n.remainS : n.plannedS * pace, n.traveled);
      if (!off && (n.s - _trimmedAt).abs() > 3) {
        _trimmedAt = n.s;
        unawaited(engine.trimRoute(n.track.slice(n.s, n.track.length)));
      }
      _updateCarNotification(state);
    }

    final (zoom, tilt) = _navView(n);
    if (navCam.live) {
      unawaited(navCam.fix(
        onRoute: !off && !n.approaching,
        s: n.s,
        lat: f.lat,
        lon: f.lon,
        speed: n.speed,
        bearing: heading,
        zoom: zoom,
        tilt: tilt,
      ));
    } else {
      _syncPuck(state);
      _slowFollow();
    }
  }

  /// Closer in town and at a turn, further out at speed.
  (double, double) _navView(NavSession n) {
    final (z, tilt) = _wideView(n);
    return (_pip ? z - 1.1 : z, tilt);
  }

  (double, double) _wideView(NavSession n) {
    final city = context.read<AppState>().city3d;
    final mode = n.mode;
    if (mode != TravelMode.car) {
      return (mode == TravelMode.bike ? 17.3 : 17.8, city ? 56 : 45);
    }
    final v = n.speed * 3.6;
    const table = [(0.0, 17.3), (40.0, 17.0), (60.0, 16.5), (90.0, 15.8), (130.0, 15.0)];
    var z = table.last.$2;
    for (var i = 0; i + 1 < table.length; i++) {
      final a = table[i], b = table[i + 1];
      if (v <= b.$1) {
        z = a.$2 + (b.$2 - a.$2) * ((v - a.$1) / (b.$1 - a.$1)).clamp(0.0, 1.0);
        break;
      }
    }
    final near = n.nextM < math.max(120, n.speed * 11);
    if (near && !n.offRoute) return (math.max(z, 17.2), city ? 54 : 42);
    // Low over the town the horizon shows; a little closer keeps the street large.
    return city ? (z + 0.35, 60) : (z, 52);
  }

  void _watchCams(NavSession n, AppState state, bool off) {
    if (!state.camWarnOn || n.mode != TravelMode.car) {
      state.camAlert = null;
      _showCams(const []);
      return;
    }
    final w = _camWatch;
    if (w == null) {
      unawaited(_loadCams(n));
      return;
    }
    if (off) {
      state.camAlert = null;
      return;
    }
    final (alert, event) =
        w.feed(n.s, n.speed, roadLimit: state.speedLimitKmh);
    state.camAlert = alert;
    _showCams(w.near(n.s));
    if (alert == null || event == CamEvent.none) return;
    DLog.w('cams', '${event.name} ${alert.distanceM.round()}m '
        'limit=${alert.limit} v=${(n.speed * 3.6).round()}');
    voice?.speak(
      event == CamEvent.slowDown
          ? S.of('slowDown')
          : camText(alert, metric: state.metric),
      level: VoiceLevel.camera,
    );
    if (state.hapticsOn) {
      event == CamEvent.slowDown
          ? HapticFeedback.heavyImpact()
          : HapticFeedback.mediumImpact();
    }
  }

  void _showCams(List<RouteCam> cams) {
    final sig = cams.map((c) => c.s.round()).join(',');
    if (sig == _camsShown) return;
    _camsShown = sig;
    unawaited(engine.setCameras([
      for (final c in cams) [c.cam.lat, c.cam.lon],
    ]));
  }

  Future<void> _loadCams(NavSession n) async {
    if (_camsLoading) return;
    _camsLoading = true;
    try {
      // What the device already knows works at once, also without a network.
      final known = camsOnRoute(n.track, cameras.around(n.track));
      if (nav == n && known.isNotEmpty) _camWatch = CamWatch(known);
      final ok = await cameras.ensure(n.track);
      if (nav != n) return;
      final cams = camsOnRoute(n.track, cameras.around(n.track));
      if (_camWatch == null || cams.length != _camWatch!.cams.length) {
        _camWatch = CamWatch(cams);
      }
      DLog.w('cams', 'on route ${cams.length} complete=$ok');
      if (!ok) {
        Timer(const Duration(seconds: 90), () {
          if (nav == n) unawaited(_loadCams(n));
        });
      }
    } finally {
      _camsLoading = false;
    }
  }

  /// Guidance goes by the position of the device only.
  bool _canGuide(AppState st) =>
      _originIsDevice(st) && (!st.isTransit || isSoon(st.transitPlan));

  Future<void> _go() async {
    final st = context.read<AppState>();
    final gps = await location.ensurePermission();
    if (!mounted) return;
    if (!gps) return _say(S.of('enableGps'));
    if (!gpsReady) {
      _update(() => gpsReady = true);
      location.listen(_take);
    }
    if (!_hasRealFix) {
      _say(S.of('lookingForYou'));
      final fix = await location.current();
      if (!mounted || st.navPhase != NavPhase.preview) return;
      if (fix == null) return _say(S.of('enableGps'));
      _update(() {
        _hasRealFix = true;
        lat = fix.latitude;
        lon = fix.longitude;
      });
      // The trip was planned from where the device used to be.
      final first = st.isTransit ? st.transitPlan?.legs.first : null;
      if (first != null &&
          st.routeOrigin == null &&
          distanceM(first.fromLat, first.fromLon, lat, lon) > 400) {
        return _rebuildForMode();
      }
    }
    if (!_canGuide(st)) return;
    DLog.w('nav', 'go ${st.mode.name}');
    _keepTrip(st);
    return st.isTransit ? _startTransitRide() : _startNavigation();
  }

  void _toggleSound() {
    final st = context.read<AppState>();
    final on = !st.voiceOn;
    unawaited(st.setVoice(on));
    voice?.enabled = on;
    if (!on) unawaited(voice?.hush());
  }

  /// Guidance on the variant that is on screen.
  Future<void> _startNavigation() async {
    final state = context.read<AppState>();
    if (state.routeLine.length < 2 || state.destination == null) return;
    if (!_originIsDevice(state)) return;
    // Driving off from where it stood; a drive from elsewhere leaves it.
    if (state.car case final c? when state.mode == TravelMode.car &&
        distanceM(lat, lon, c.lat, c.lon) < (state.spot?.rough ?? false ? 500 : 250)) {
      unawaited(state.setCar(null));
    }
    LuxRoute? r = state.selectedAlt < _variants.length
        ? _variants[state.selectedAlt]
        : null;
    final fresh = r != null &&
        identical(r.line, state.routeLine) &&
        DateTime.now().difference(_variantsAt).inMinutes < 20 &&
        distanceM(lat, lon, r.line.first[0], r.line.first[1]) < 120;
    if (!fresh) {
      try {
        r = await routes.fetchRoute(
          mode: state.mode,
          fromLat: lat,
          fromLon: lon,
          toLat: state.destination!.lat,
          toLon: state.destination!.lon,
          via: state.routeStops,
          options: _options(state),
        );
      } catch (_) {
        state.failRouting('${S.of('routeFailed')} — ${S.of('checkNet')}');
        return;
      }
      if (!mounted) return;
    }
    _navOverview = false;
    _notifSig = '';
    _northUp = false;
    _update(() => followMe = true);
    await engine.setIncidents(const []);
    _lastIncidentPts = const [];
    await engine.setPins(
      points: [
        for (final p in state.routeStops) [p.lat, p.lon],
        [state.destination!.lat, state.destination!.lon],
      ],
      icons: [
        for (final p in state.routeStops) stopPin(p),
        'lux-pin-finish',
      ],
    );
    if (!mounted) return;
    _resetWatch(state);
    state.startNavigating();
    await navCam.start('nav-puck-${_guidePuck(state)}', r.line);
    if (!mounted) return;
    _puckSig = '';
    if (navCam.live) _syncPuck(state);
    _useRoute(r, state.routeStops);
    Journal.I.begin(state.mode, state.destination?.name ?? '');
    DLog.w('nav', 'start ${r.meters.round()}m '
        '${r.steps.length} steps, ${nav!.maneuvers.length} maneuvers');

    _blind?.cancel();
    _blind = Timer.periodic(const Duration(seconds: 1), (_) => _blindTick());
    NavNotifications.keepScreenOn(true);
    NavNotifications.requestPermissions();
    location.guide(true);
    unawaited(PlaceIndex.hold(true));
    voice?.prepare([S.of('arrived'), S.of('slowDown'), if (state.routeStops.isNotEmpty) S.of('stopReached')]);
    _take(NavFix(lat: lat, lon: lon, time: DateTime.now()));
    NavNotifications.allowPip(true);
    if (navCam.live) await navCam.follow(true);
  }

  /// A marker that fits the way of moving; a chosen arrow stays an arrow.
  static String _guidePuck(AppState st) => switch (st.mode) {
        TravelMode.car => st.puckKind == PuckKind.arrow ? 'arrow' : 'car',
        TravelMode.bike => 'bike',
        _ => 'person',
      };

  /// Makes [r] the route under the wheels.
  void _useRoute(LuxRoute r, List<LuxPlace> stops) {
    final state = context.read<AppState>();
    final driven = nav?.traveledM ?? 0;
    final n = nav = NavSession(
      r,
      state.mode,
      NavCallbacks(
        onProgress: () {},
        onPrompt: _prompt,
        onReroute: _reroute,
        onStop: (_) => voice?.speak(S.of('stopReached')),
        onArrive: _arrive,
      ),
      after: nav,
    );
    if (state.onlineInfoOn && state.mode != TravelMode.transit) {
      unawaited(TurnPhotos.I.prepare(r));
    }
    _dropDetour();
    _dropSigns();
    _offline = false;
    _camWatch = null;
    _camsLoading = false;
    state.replaceRoute(
      meters: n.track.length,
      seconds: r.seconds,
      line: r.line,
      stops: stops,
      driven: driven,
    );
    unawaited(engine.drawRoute(r.line));
    // What was found on the old line does not fit the new one.
    state.setTraffic(RouteTraffic(const [], const [], 0, pace: state.traffic.pace));
    unawaited(engine.drawJams(const []));
    unawaited(engine.drawEvents(const []));
    unawaited(_probeTraffic(r));
    unawaited(engine.drawTraveled(const []));
    if (state.mode == TravelMode.car) {
      unawaited(limits.load(n.track));
    } else {
      limits.clear();
    }
  }

  /// The voice needs a while for a line, so it is told in good time.
  void _foretell(NavSession n) {
    final now = DateTime.now();
    if (now.difference(_foretold).inSeconds < 5) return;
    _foretold = now;
    final metric = context.read<AppState>().metric;
    voice?.prepare([for (final p in n.coming()) promptText(p, metric: metric)]);
  }

  void _prompt(NavPrompt p) {
    final state = context.read<AppState>();
    final text = promptText(p, metric: state.metric);
    DLog.w('nav', '${p.kind.name} ${p.distance.round()}m ${p.next.step.key}');
    voice?.speak(
      text,
      level: switch (p.kind) {
        PromptKind.now => VoiceLevel.now,
        PromptKind.ahead => VoiceLevel.ahead,
        PromptKind.keepOn => VoiceLevel.info,
      },
    );
    if (state.hapticsOn && p.kind == PromptKind.now) {
      HapticFeedback.mediumImpact();
    }
  }

  /// Heard once a while, however often the route changes.
  void _sayLost(String text) {
    final now = DateTime.now();
    if (now.difference(_lostSaid).inSeconds < 40) return;
    _lostSaid = now;
    voice?.speak(text, level: VoiceLevel.info);
  }

  Future<void> _reroute() async {
    final n = nav, f = _lastFix;
    final st = context.read<AppState>();
    if (n == null || f == null || _rerouting || st.destination == null) return;
    _rerouting = true;
    st.rerouting();
    final left = st.routeStops.skip(n.viasDone).toList();
    DLog.w('nav', 'reroute at ${n.s.round()}m, stops left ${left.length}');
    try {
      final r = await routes.fetchRoute(
        mode: st.mode,
        fromLat: f.lat,
        fromLon: f.lon,
        toLat: _endOf(st.destination!).$1,
        toLon: _endOf(st.destination!).$2,
        via: left,
        options: _options(st),
        heading: f.speed > 2.5 ? f.heading : null,
      );
      // Back on the old route in the meantime: nothing to change.
      if (!mounted || nav != n || !n.offRoute) return;
      _useRoute(r, left);
      unawaited(navCam.route(r.line));
      final now = _lastFix!;
      _guide(now, st);
      _sayLost(pt('rerouted'));
    } catch (e) {
      DLog.w('nav', 'reroute failed $e');
      if (mounted && nav == n && n.offRoute) _sayLost(S.of('offRouteNow'));
      if ('$e'.contains('Failed host lookup')) n.rerouteUnreachable(f.time);
      _offline = true;
    } finally {
      _rerouting = false;
      if (mounted) st.resumeGuidance();
    }
  }

  /// A place by the road ahead becomes the next stop.
  Future<void> _stopBy({String? kind}) async {
    final n = nav, st = context.read<AppState>();
    if (n == null || transitRide != null) return;
    final left = st.routeStops.skip(n.viasDone).toList();
    final at = n.s;
    final pick = await showAlongSheet(
      context,
      from: at,
      stops: left,
      kind: kind,
      onDrop: (p) => unawaited(
          _changeStops([for (final s in left) if (s != p) s], null)),
      find: (kind, fuel) =>
          _along.find(kind, n.track, at, st.mode, fuel: fuel),
    );
    final now = nav;
    if (pick == null || now == null || !mounted) return;
    final rest = st.routeStops.skip(now.viasDone).toList();
    final ahead = [
      for (final m in now.maneuvers)
        if (m.via >= now.viasDone) m.s,
    ];
    final i = ahead.where((s) => s < pick.s).length.clamp(0, rest.length);
    await _changeStops([...rest]..insert(i, pick.place), pick.place.name);
  }

  Future<void> _changeStops(List<LuxPlace> stops, String? added) async {
    final n = nav, st = context.read<AppState>();
    if (n == null || _rerouting || st.destination == null) return;
    _rerouting = true;
    try {
      final f = _lastFix;
      final r = await routes.fetchRoute(
        mode: st.mode,
        fromLat: lat,
        fromLon: lon,
        toLat: _endOf(st.destination!).$1,
        toLon: _endOf(st.destination!).$2,
        via: stops,
        options: _options(st),
        heading: f != null && f.speed > 2.5 ? f.heading : null,
      );
      if (!mounted || nav != n) return;
      _useRoute(r, stops);
      unawaited(navCam.route(r.line));
      await _drawEnds(st);
      if (_lastFix case final last? when nav != null) _guide(last, st);
      _say(added == null
          ? pt('stopGone')
          : pt('stopAdded', {'p': added}));
    } catch (e) {
      DLog.w('nav', 'stop failed $e');
      _say('${S.of('routeFailed')}. ${S.of('checkNet')}');
    } finally {
      _rerouting = false;
    }
  }

  void _arrive() {
    final st = context.read<AppState>();
    if (st.navPhase == NavPhase.arrived) return;
    st.remainingMeters = 0;
    st.remainingSeconds = 0;
    st.camAlert = null;
    st.sunAlert = null;
    if (st.mode == TravelMode.car && _hasRealFix) {
      _keepCar();
    }
    st.arrive();
    if (st.destination case final to?) engine.over.pulse(ml.LatLng(to.lat, to.lon));
    voice?.speak(S.of('arrived'), level: VoiceLevel.now);
    if (st.hapticsOn) HapticFeedback.heavyImpact();
    unawaited(_endGuidance().then((_) => engine.zoomTo(16.4)));
  }

  /// Switches off everything that runs only during guidance.
  Future<void> _endGuidance() async {
    nav = null;
    unawaited(Journal.I.finish());
    _dropDetour();
    _dropSigns();
    _blind?.cancel();
    if (mounted) context.read<AppState>().setTunnel(false);
    _shutThen = null;
    _shutTold = false;
    transitRide?.dispose();
    transitRide = null;
    _rideTick?.cancel();
    _camWatch = null;
    _camsShown = '';
    _navOverview = false;
    limits.clear();
    location.guide(false);
    unawaited(PlaceIndex.hold(false));
    NavNotifications.allowPip(false);
    NavNotifications.stop();
    NavNotifications.keepScreenOn(false);
    await navCam.stop();
    _puckSig = '';
    if (!mounted) return;
    _update(() => followMe = false);
    _syncPuck(context.read<AppState>());
    await engine.setCameras(const []);
  }

  void _updateCarNotification(AppState state) {
    if (_notifThrottle?.isActive ?? false) return;
    final n = nav, next = n?.next;
    if (n == null || next == null) return;
    final cam = state.camAlert;
    final (num, unit) = navDistance(state, n.nextM);
    final turn = maneuverTitle(next.step.key);
    final road = next.step.road.isNotEmpty
        ? next.step.road
        : state.destination?.name ?? '';
    final at = DateTime.now().add(Duration(seconds: n.remainS.round()));
    final start = state.navStartedAt;
    final driven = start == null
        ? 0.0
        : DateTime.now().difference(start).inSeconds.toDouble();
    final note = NavNote(
      title: n.offRoute ? S.of('rerouting') : '$num $unit',
      text: cam != null
          ? '${S.of('camChip')} ${state.formatDistance(cam.distanceM)}'
          : [turn, if (road.isNotEmpty) road].join(' · '),
      progress: state.tripProgress,
      eta: '${at.hour.toString().padLeft(2, '0')}:'
          '${at.minute.toString().padLeft(2, '0')}',
      etaLabel: S.of('arrivalAt'),
      done: '${S.of('elapsed')} ${state.formatDuration(driven)} · '
          '${state.formatDistance(state.drivenMeters)}',
      left: '${S.of('leftLabel')} ${state.formatDuration(n.remainS)} · '
          '${state.formatDistance(n.remainM)}',
      sound: S.of(state.voiceOn ? 'soundOff' : 'soundOnAgain'),
      soundOn: state.voiceOn,
      stop: S.of('stop'),
      icon: maneuverIcon(next.step.key),
    );
    if (note.sig == _notifSig) return;
    _notifSig = note.sig;
    _notifThrottle = Timer(const Duration(milliseconds: 2500), () {});
    unawaited(NavNotifications.guide(note));
  }

  void _toggleOverview() {
    final state = context.read<AppState>();
    if (_navOverview) {
      _update(() {
        _navOverview = false;
        followMe = true;
      });
      if (navCam.live) {
        unawaited(navCam.follow(true));
        return;
      }
      _moveProgrammatic(() => engine.navFollow(lat, lon, heading));
    } else {
      _update(() {
        _navOverview = true;
        followMe = false;
      });
      final line = state.routeLine;
      if (line.length >= 2) {
        _moveProgrammatic(() async {
          if (navCam.live) await navCam.follow(false);
          if (!mounted) return;
          final n = nav;
          await engine.overview(
            n == null || transitRide != null
                ? line
                : [n.position, ...line.skip(n.track.segmentAt(n.s) + 1)],
            MediaQuery.sizeOf(context),
          );
        });
      }
    }
  }

  Future<void> _stopNavigation() async {
    final state = context.read<AppState>();
    unawaited(voice?.hush());
    if (nav != null && state.navStartedAt != null) {
      // Parked before the very end: guidance is closed near the goal.
      if (state.mode == TravelMode.car &&
          state.drivenMeters > 300 &&
          state.remainingMeters < 1000) {
        _keepCar();
      }
    }
    await _endGuidance();
    if (!mounted) return;
    state.resetRoute();
    await engine.drawRoute(null);
    _hideDoor();
    await engine.drawJams(const []);
    await engine.drawEvents(const []);
    await engine.drawTraveled(const []);
    await engine.drawTransit(null);
    await engine.setPins(points: []);
    await engine.setCameras(const []);
    await engine.setIncidents(const []);
    _lastIncidentPts = const [];
    _didInitialCenter = true; // do not yank the camera on the next fix
    _moveProgrammatic(() => engine.moveTo(ml.LatLng(lat, lon), zoom: 14.5));
  }
}
