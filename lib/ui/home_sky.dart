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
    final to = await openLuxPage<LuxPlace>(
      context,
      SkyPage(lat: a, lon: o, routes: routes, where: _skyTown(a, o)),
    );
    if (to == null || !mounted) return;
    final st = context.read<AppState>();
    if (st.mode != TravelMode.car) await st.setMode(TravelMode.car);
    await routeTo(to);
  }

  Future<void> _openEarth() async {
    if (_earthUp) return;
    _earthUp = true;
    final c = engine.cameraPosition?.target;
    final at = await openLuxPage<(double, double)>(
      context,
      EarthPage(
        lat: c?.latitude ?? lat,
        lon: c?.longitude ?? lon,
        me: _hasRealFix ? (lat, lon) : null,
      ),
    );
    _earthUp = false;
    if (at == null || !mounted) return;
    await _moveProgrammatic(
        () => engine.moveTo(ml.LatLng(at.$1, at.$2), zoom: 4.4));
  }

  /// Zooming out past the whole world turns the map into a globe.
  void _maybeEarth(double zoom) {
    if (zoom > 2.4) _earthArmed = true;
    if (zoom > 1.05 || !_earthArmed || _cameraProgrammatic) return;
    final st = context.read<AppState>();
    if (st.navPhase != NavPhase.idle || luxSheetOpen) return;
    _earthArmed = false;
    unawaited(_openEarth());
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
    _jamSaid = -1e9;
    st.sunAlert = null;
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
    if (n.mode != TravelMode.car || off) return;
    if (DateTime.now().difference(_flowAt).inMinutes >= 4) {
      unawaited(_probeTraffic(n.route));
    }
    for (final (a, b, level) in st.traffic.jams) {
      if (level < 2 || b - a < 350 || a - n.s < 200 || a - n.s > 2500) continue;
      if ((b - _jamSaid).abs() < 1500 || n.nextM < 250) return;
      _jamSaid = b;
      voice?.speak(pt('jamSay', {'d': st.formatDistance(b - a)}));
      return;
    }
  }
}
