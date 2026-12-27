part of 'home_screen.dart';

/// Sky pages, the low sun and traffic on the way.
extension _HomeSky on _HomeScreenState {
  /// The sky is that of the device, or of the map without a position.
  (double, double) get _skyPlace {
    final c = engine.cameraPosition?.target;
    return _hasRealFix || c == null ? (lat, lon) : (c.latitude, c.longitude);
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
    final (a, o) = _skyPlace;
    await openLuxPage<void>(
        context, SkyPage(lat: a, lon: o, where: _skyTown(a, o)));
  }

  Future<void> _openEarth() async {
    final c = engine.cameraPosition;
    final at = await openLuxPage<EarthExit>(
      context,
      EarthPage(
        lat: c?.target.latitude ?? lat,
        lon: c?.target.longitude ?? lon,
        me: _hasRealFix ? (lat, lon) : null,
      ),
    );
    if (at == null || !mounted) return;
    // The map takes over at the scale of the globe and goes on closer.
    final to = ml.LatLng(at.lat, at.lon);
    final z = mapZoom(at.radius, at.lat).clamp(1.2, 4.5).toDouble();
    _update(() => followMe = false);
    _showCraft(at.craft);
    await _moveProgrammatic(() async {
      await engine.jumpTo(to, z);
      await engine.moveTo(to,
          zoom: z + 1.3, duration: const Duration(milliseconds: 1100));
    });
  }

  /// Flies the craft over the map until guidance starts or time is up.
  void _showCraft(NamedSat? craft) {
    _craftTick?.cancel();
    _craftTick = null;
    unawaited(engine.drawCraft(const [], const [], ''));
    if (craft == null) return;
    final end = DateTime.now().add(const Duration(minutes: 30));
    Future<void> step() async {
      final now = DateTime.now();
      if (!mounted || now.isAfter(end) ||
          context.read<AppState>().navPhase != NavPhase.idle) {
        return _showCraft(null);
      }
      if (!_mapOnScreen ||
          MapMotion.moving.value ||
          (engine.cameraPosition?.zoom ?? 0) > 9) {
        return;
      }
      final here = craftWay(craft.orbit, now);
      if (here == null) return;
      await engine.drawCraft(here.$1, here.$2, craftName(craft));
    }

    unawaited(step());
    _craftTick =
        Timer.periodic(const Duration(seconds: 1), (_) => unawaited(step()));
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
    st.sunAlert = null;
    st.roadAhead = null;
    st.glares = const [];
  }

  // ── Traffic on the route ─────────────────────────────────────────────
  Iterable<String> _refsOf(LuxRoute r) =>
      {for (final s in r.steps) ...s.ref.split(RegExp('[;,/]'))}
          .map((s) => s.trim());

  Future<void> _probeTraffic(LuxRoute r) async {
    final st = context.read<AppState>();
    if (st.mode != TravelMode.car) return;
    _flowAt = DateTime.now();
    final line = r.line;
    try {
      final got = await Traffic.I.along(RouteTrack(line), _refsOf(r));
      if (!mounted || !identical(st.routeLine, line)) return;
      st.setTraffic(got);
      if (got.jams.isNotEmpty || got.events.isNotEmpty) {
        DLog.w('traffic', 'route jams=${got.jams.length} '
            'events=${got.events.length} +${got.minutes}min');
      }
      await _syncJams(st);
    } catch (e) {
      DLog.w('traffic', 'route $e');
    }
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

  void _watchTraffic(NavSession n, AppState st, bool off) {
    if (n.mode != TravelMode.car) return;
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
