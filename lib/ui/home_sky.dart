part of 'home_screen.dart';

/// Sky pages, the low sun and traffic on the way.
extension _HomeSky on _HomeScreenState {
  /// Where the sky can be looked at from, the likeliest first.
  SkySpots get _skySpots {
    final st = context.read<AppState>();
    final c = engine.cameraPosition?.target;
    final last = st.lastGps, home = st.home;
    final all = [
      if (_hasRealFix)
        SkySpot(SpotKind.gps, lat, lon)
      else if (last != null)
        SkySpot(SpotKind.last, last.lat, last.lon),
      if (home != null) SkySpot(SpotKind.home, home.lat, home.lon),
    ];
    if (c != null &&
        !all.any((s) =>
            distanceM(s.lat, s.lon, c.latitude, c.longitude) < 8000)) {
      all.add(SkySpot(SpotKind.map, c.latitude, c.longitude));
    }
    if (all.isEmpty) all.add(SkySpot(SpotKind.map, lat, lon));
    return SkySpots(all, _skyTown);
  }

  Future<String?> _skyTown(double a, double o) async {
    try {
      final p = await geocoding.reverse(a, o);
      return p.subtitle
          .split(RegExp('[,·]'))
          .first
          .replaceFirst(RegExp(r'^\s*\d{4,6}\s+'), '')
          .trim();
    } catch (_) {
      return null;
    }
  }

  Future<void> _openSky() async {
    final spots = _skySpots;
    final SkySpot(lat: a, lon: o) = spots.all.first;
    await openLuxPage<void>(context,
        SkyPage(lat: a, lon: o, spots: spots, where: _skyTown(a, o)));
  }

  Future<void> _openEarth() async {
    final c = engine.cameraPosition;
    await openLuxPage<void>(
      context,
      EarthPage(
        lat: c?.target.latitude ?? lat,
        lon: c?.target.longitude ?? lon,
        me: _hasRealFix ? (lat, lon) : null,
      ),
    );
  }

  // ── Low sun ──────────────────────────────────────────────────────────
  void _watchSun(NavSession n, AppState st, bool off) {
    if (!st.sunWarnOn || n.mode != TravelMode.car || off) {
      st.sunAlert = null;
      return;
    }
    final now = DateTime.now();
    if (now.difference(_sunAt).inSeconds >= 40) {
      _sunAt = now;
      st.glares = sunGlare(n.track, n.s, n.remainS, now,
          covered: (s) => limits.tunnelAt(s) != null);
      if (st.glares.isNotEmpty) unawaited(_askClouds());
    }
    final next = _overcast
        ? null
        : st.glares.where((g) => g.to > n.s + 100).firstOrNull;
    final wait = next?.start.difference(now).inSeconds ?? 9999;
    // Shown shortly before and for a moment inside, not for the whole stretch.
    final show = next != null && wait < 120 && n.s < next.from + 400;
    st.sunAlert = show && next.to != _sunHushed ? next : null;
    if (st.sunAlert != null && (next!.to - _sunSaid).abs() > 2500) {
      _sunSaid = next.to;
      DLog.w('nav', 'sun ahead ${next.length.round()}m');
      if (n.nextM > 250) voice?.speak(pt('sunSay'));
    }
  }

  Future<void> _askClouds() async {
    final w = await WeatherService.I.at(lat, lon);
    _overcast = w != null && (w.code >= 3 || !w.day && w.code > 0);
  }

  void _resetWatch(AppState st) {
    _sunAt = _flowAt = DateTime(2000);
    _sunSaid = -1e9;
    _sunHushed = -1;
    _roadSaid.clear();
    _seekAfter = DateTime(2000);
    st.sunAlert = null;
    st.roadAhead = null;
    st.glares = const [];
  }

  // ── Traffic on the route ─────────────────────────────────────────────
  Iterable<String> _refsOf(LuxRoute r) =>
      {for (final s in r.steps) ...s.ref.split(RegExp('[;,/]'))}
          .map((s) => s.trim());

  /// The variants with the time they take now, the fastest one first.
  Future<List<LuxRoute>> _byTraffic(List<LuxRoute> list) async {
    if (!LiveTraffic.I.ready || list.every((r) => r.offline)) return list;
    final got = await Future.wait([
      for (final r in list) LiveTraffic.I.along(RouteTrack(r.line), r.planned),
    ]).timeout(const Duration(seconds: 3), onTimeout: () => const []);
    if (got.isEmpty) return list;
    _live = Map.identity();
    _askedAt = DateTime.now();
    final out = <LuxRoute>[];
    for (final (i, r) in list.indexed) {
      final t = got[i];
      if (t != null) _live[r.line] = t;
      out.add(t == null ? r : r.lasting(r.planned * t.pace!));
    }
    // Only times of one kind can be compared.
    return got.contains(null) ? out : LuxRoute.fastestFirst(out);
  }

  Future<void> _probeTraffic(LuxRoute r) async {
    final st = context.read<AppState>();
    if (st.mode != TravelMode.car) return;
    _flowAt = DateTime.now();
    final line = r.line;
    try {
      final n = nav;
      final going = n != null && identical(n.route.line, line);
      final known = DateTime.now().difference(_askedAt).inSeconds < 150
          ? _live[line]
          : null;
      final got = known ??
          await Traffic.I.along(
            going ? n.track : RouteTrack(line),
            _refsOf(r),
            from: going ? n.s : 0,
            seconds: going ? n.plannedS : r.planned,
          );
      if (!mounted || !identical(st.routeLine, line)) return;
      st.setTraffic(got);
      if (got.pace case final p?) st.setLiveTime(line, r.planned * p);
      if (got.jams.isNotEmpty || got.events.isNotEmpty) {
        DLog.w('traffic', 'route jams=${got.jams.length} '
            'events=${got.events.length} +${got.minutes}min '
            'pace=${got.pace?.toStringAsFixed(2)}');
      }
      await _syncJams(st);
      if (going && nav == n) unawaited(_seekDetour(n, st));
    } catch (e) {
      DLog.w('traffic', 'route $e');
    }
  }

  // ── A way around ─────────────────────────────────────────────────────
  static bool _shut(RouteTraffic t, double from) =>
      t.events.any((e) => e.$1 > from && e.$2.kind == RoadEventKind.closed);

  /// Looks for a faster way. The one found is timed over the roads the
  /// guidance would really take, by the same service as the present one.
  Future<void> _seekDetour(NavSession n, AppState st) async {
    final pace = st.traffic.pace, to = st.destination;
    if (_seeking ||
        st.detour != null ||
        !LiveTraffic.I.ready ||
        pace == null ||
        to == null ||
        n.offRoute ||
        n.remainM < 3000 ||
        DateTime.now().isBefore(_seekAfter)) {
      return;
    }
    final shut = _shut(st.traffic, n.s + 300);
    final chosen = st.tripKind == RouteKind.short ||
        st.tripKind == RouteKind.freeShort;
    if (!shut && (st.traffic.minutes < 3 || chosen)) return;
    _seeking = true;
    _seekAfter = DateTime.now().add(const Duration(minutes: 7));
    try {
      final o = _options(st), at = n.position;
      final left = [
        for (final p in st.routeStops.skip(n.viasDone)) (p.lat, p.lon),
      ];
      final way = await LiveTraffic.I.find(
        [(at[0], at[1]), ...left, _endOf(to)],
        heading: n.track.bearingAt(n.s),
        avoid: [
          // Nobody is led onto a toll road without having asked for one.
          if (o.avoidTolls || !n.route.hasToll) 'tollRoads',
          if (o.avoidMotorways) 'motorways',
          if (o.avoidFerries) 'ferries',
        ],
      );
      if (way == null || !mounted || nav != n) return;
      double now() => n.plannedS * pace;
      if (!shut && now() - way.seconds < Detour.worth(now())) {
        return DLog.w('traffic', 'no better way');
      }
      final r = await routes.retrace(way.line, left);
      if (r == null) return DLog.w('traffic', 'detour not repeated');
      final track = RouteTrack(r.line);
      final live = await LiveTraffic.I.along(track, r.planned);
      if (live == null || !mounted || nav != n || n.offRoute) return;
      if (shut && _shut(live, 0)) return;
      final real = r.planned * live.pace!, won = now() - real;
      if (!shut && won < Detour.worth(now())) {
        return DLog.w('traffic', 'detour wins ${won.round()}s only');
      }
      final fork = Detour.forkOf(n.track, n.s, track);
      if (fork == null || fork - n.s < _forkRoom(n) + 150) return;
      _live[r.line] = live;
      _askedAt = _offeredAt = DateTime.now();
      final d = Detour(r.lasting(real), (won / 60).round(), fork,
          track.length - n.remainM, shut);
      st.detour = d;
      DLog.w('traffic', 'detour -${d.saved}min in ${(fork - n.s).round()}m');
      unawaited(engine.extras.markWay(r.line));
      voice?.speak(detourText(d));
      _update(() {});
    } catch (e) {
      DLog.w('traffic', 'detour $e');
    } finally {
      _seeking = false;
    }
  }

  /// Metres before the fork at which it is too late to decide.
  static double _forkRoom(NavSession n) => math.max(100, n.speed * 7);

  void _dropDetour([Duration? pause]) {
    final st = context.read<AppState>();
    if (pause != null) _seekAfter = DateTime.now().add(pause);
    if (st.detour == null) return;
    st.detour = null;
    unawaited(engine.extras.markWay(const []));
    if (mounted) _update(() {});
  }

  Future<void> _takeDetour() async {
    final n = nav, st = context.read<AppState>(), d = st.detour;
    if (n == null || d == null || _rerouting) return;
    DLog.w('traffic', 'detour taken');
    final left = st.routeStops.skip(n.viasDone).toList();
    _useRoute(d.route, left);
    unawaited(navCam.route(d.route.line));
    await _drawEnds(st);
    if (_lastFix case final f? when nav != null) _guide(f, st);
  }

  Future<void> _syncJams(AppState st) async {
    final line = st.routeLine;
    await engine.drawEvents([for (final e in st.traffic.events) e.$2]);
    if (line.length < 2 || st.traffic.jams.isEmpty) {
      return engine.drawJams(const []);
    }
    final t = RouteTrack(line);
    await engine.drawJams([
      for (final (a, b, level) in st.traffic.jams)
        (
          [
            t.pointAt(a),
            for (var i = t.segmentAt(a) + 1; i <= t.segmentAt(b); i++) line[i],
            t.pointAt(b),
          ],
          level
        ),
    ]);
  }

  /// Keeps the lights and stop signs of the next kilometres on the map.
  Future<void> _watchSigns(NavSession n) async {
    if (n.mode != TravelMode.car ||
        _signsTo >= n.track.length ||
        n.s < _signsTo - 3000 ||
        DateTime.now().difference(_signsAt).inSeconds < 20) {
      return;
    }
    _signsAt = DateTime.now();
    if (_signs.isEmpty) {
      _signs = RoadSigns.known(n.track, n.s);
      if (_signs.isNotEmpty) await engine.extras.showSigns(_signs);
      if (!mounted || nav != n) return;
    }
    final from = math.max(n.s, _signsTo);
    final got = await RoadSigns.load(overpass, n.track, from);
    if (got == null) DLog.w('nav', 'signs failed');
    if (got == null || !mounted || nav != n) return;
    _signsAt = DateTime(2000);
    _signsTo = from + RoadSigns.reach;
    _signs = [
      ..._signs.where((r) => r.s > n.s - 500 && r.s < from),
      ...got,
    ];
    DLog.w('nav', 'signs +${got.length}');
    await engine.extras.showSigns(_signs);
  }

  void _dropSigns() {
    _signsTo = 0;
    _signsAt = DateTime(2000);
    if (_signs.isEmpty) return;
    _signs = const [];
    unawaited(engine.extras.showSigns(const []));
  }

  void _watchTraffic(NavSession n, AppState st, bool off) {
    if (n.mode != TravelMode.car) return;
    if (st.detour case final d?
        when off ||
            d.fork - n.s < _forkRoom(n) ||
            DateTime.now().difference(_offeredAt).inSeconds > 40) {
      _dropDetour(const Duration(minutes: 8));
    }
    if (!off && DateTime.now().difference(_flowAt).inMinutes >= 4) {
      unawaited(_probeTraffic(n.route));
    }
    final now = st.roadAhead = off ? null : roadAhead(st.traffic, n.s, n.speed);
    if (now == null || now.kind == RoadEventKind.works) return;
    final d = now.distance;
    if (d < 150 || d > 2500 || n.nextM < 250 || !_roadSaid.add(now.id)) return;
    DLog.w('traffic', 'say ${now.kind.name} ${d.round()}m');
    voice?.speak(roadText(now, metric: st.metric));
  }
}
