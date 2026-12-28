part of 'home_screen.dart';

/// Choosing a way: routes, their ends, warnings before the start.
extension _HomeRoute on _HomeScreenState {
  /// Pins of the trip: its start before the guidance, stops and the end.
  Future<void> _drawEnds(AppState state) async {
    final to = state.destination;
    if (to == null) return;
    final from = state.routeOrigin;
    final before = state.navPhase == NavPhase.preview;
    final stops = state.isTransit ? const <LuxPlace>[] : state.routeStops;
    await engine.setPins(
      points: [
        if (before) [from?.lat ?? lat, from?.lon ?? lon],
        for (final p in stops) [p.lat, p.lon],
        [to.lat, to.lon],
      ],
      icons: [
        if (before) 'lux-pin-start',
        for (final _ in stops) 'lux-pin-start',
        'lux-pin-finish',
      ],
    );
  }

  /// Hours of the destination, to warn about a closed door in time.
  Future<void> _askHours(AppState st, LuxPlace to) async {
    if (!st.onlineInfoOn) return;
    try {
      final h = await PlaceHours.of(to);
      final d = st.destination;
      if (h != null && d?.lat == to.lat && d?.lon == to.lon) st.setDestHours(h);
    } catch (e) {
      DLog.w('place', 'hours $e');
    }
  }

  Widget _closingNote(AppState st) => ArrivalNote(
        hours: st.destHours,
        arrival:
            DateTime.now().add(Duration(seconds: st.remainingSeconds.round())),
        floating: true,
      );

  /// Says once when a delay makes the arrival later than the closing time.
  void _watchClosing(AppState st) {
    final h = st.destHours;
    final now = DateTime.now();
    if (h == null || now.difference(_closingAt).inSeconds < 20) return;
    _closingAt = now;
    final c = arrivalCheck(
        h, now.add(Duration(seconds: st.remainingSeconds.round())));
    final shut = c?.kind == ArrivalKind.closed;
    if (shut && _shutThen == false && !_shutTold) {
      _shutTold = true;
      DLog.w('nav', 'closed on arrival');
      voice?.speak(c!.text);
      _say(c!.text);
    }
    _shutThen = shut;
  }

  Future<void> routeFromTo(
    LuxPlace? from,
    LuxPlace to, {
    List<LuxPlace> stops = const [],
  }) async {
    final state = context.read<AppState>();
    if (from == null && !_hasRealFix && state.lastGps == null) {
      // Never been located: there is no "from here" yet.
      _say(S.of('enableGps'));
      return;
    }
    final token = ++_routeToken;
    state.setTraffic(RouteTraffic.none);
    unawaited(engine.drawJams(const []));
    unawaited(engine.drawEvents(const []));
    if (_from != null) _update(() => _from = null);
    state.setDestination(to);
    unawaited(_askHours(state, to));
    if (_doorOf != '${to.lat},${to.lon}') unawaited(_showDoor(to));
    if (_ruler != null) _setRuler(null);
    state.beginRouting(from: from, stops: stops);
    if (state.isTransit) return _planTransit(from, to, token);
    final fLat = from?.lat ?? lat;
    final fLon = from?.lon ?? lon;
    try {
      var list = await routes.fetchRoutes(
        mode: state.mode,
        fromLat: fLat,
        fromLon: fLon,
        toLat: _endOf(to).$1,
        toLon: _endOf(to).$2,
        via: stops,
        options: RouteOptions(
          avoidTolls: state.avoidTolls,
          avoidMotorways: state.avoidMotorways,
          avoidFerries: state.avoidFerries,
        ),
      );
      if (state.mode == TravelMode.bike || state.mode == TravelMode.foot) {
        list = await routes.withFlat(list, state.mode, stops);
      }
      if (state.mode == TravelMode.car) list = await _byTraffic(list);
      if (!mounted || token != _routeToken) return;
      // Label the variants: index 0 is the fastest; the shortest one (when
      // it is a DIFFERENT line) gets its own chip.
      var shortestIdx = 0;
      for (var i = 1; i < list.length; i++) {
        if (list[i].meters < list[shortestIdx].meters - 40) shortestIdx = i;
      }
      final alts = <RouteAlt>[
        for (var i = 0; i < list.length; i++)
          RouteAlt(
            meters: list[i].meters,
            seconds: list[i].seconds,
            line: list[i].line,
            kind: list[i].tollM > 0 || list[i].kind != RouteKind.fast
                ? list[i].kind
                : i == 0
                    ? RouteKind.fast
                    : i == shortestIdx
                        ? RouteKind.short
                        : RouteKind.other,
            tollM: list[i].tollM,
            hasToll: list[i].hasToll,
            hasHighway: list[i].hasHighway,
            hasFerry: list[i].hasFerry,
          ),
      ];
      final preferred = state.routePref == RoutePref.short ? shortestIdx : 0;
      final r = list[preferred];
      _variants = list;
      _variantsAt = DateTime.now();
      state.showPreview(
        meters: r.meters,
        seconds: r.seconds,
        line: r.line,
        origin: from,
        alts: alts,
        preferredAlt: preferred,
      );
      final drawn = engine.growRoute(r.line);
      await engine.drawTransit(null); // a road route replaces transit legs
      await _drawEnds(state);
      await engine.fitLine(r.line);
      await engine.clearSelection();
      await drawn;
      if (!mounted || token != _routeToken) return;
      _probeIncidents(r.line);
      unawaited(_probeTraffic(r));
      // ignore: unawaited_futures
      state.addRecent(to);
      if (from != null) _keepTrip(state);
      unawaited(PinNames.resolve(state, geocoding));
      if (state.camWarnOn && state.mode == TravelMode.car) {
        unawaited(cameras.ensure(RouteTrack(r.line)));
      }
      if (r.offline) {
        _say(r.steps.any((s) => s.road.isNotEmpty)
            ? pt('routeOwn')
            : S.of('routeOffline'));
      } else if (r.missedAvoid) {
        _say(S.of('avoidMissed'));
      }
    } catch (e) {
      if (!mounted || token != _routeToken) return;
      state.failRouting('${S.of('routeFailed')} — ${S.of('checkNet')}');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(S.of('routeFailed')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// v5.5: switch the displayed variant (chips in the preview card).
  Future<void> _pickAlt(int i) async {
    final state = context.read<AppState>();
    final a = state.selectAlt(i);
    if (a == null) return;
    final drawn = engine.growRoute(a.line);
    await _drawEnds(state);
    await engine.fitLine(a.line);
    state.setTraffic(RouteTraffic.none);
    await engine.drawJams(const []);
    await drawn;
    if (!mounted || state.selectedAlt != i) return;
    _probeIncidents(a.line);
    await engine.drawEvents(const []);
    if (i < _variants.length) unawaited(_probeTraffic(_variants[i]));
  }

  /// v5.5: roadworks / closures along the route — asynchronous, never
  /// blocks the route; late answers from a previous route are discarded.
  Future<void> _probeIncidents(List<List<double>> line) async {
    final state = context.read<AppState>();
    if (state.navPhase != NavPhase.preview) return;
    final token = ++_incidentToken;
    state.setIncidentsChecking();
    try {
      final found = await incidents.fetchAlong(line);
      if (!mounted || token != _incidentToken) return;
      final st = context.read<AppState>();
      if (st.navPhase != NavPhase.preview) return;
      st.setIncidentsFound(found.length);
      _lastIncidentPts = [
        for (final i in found) [i.lat, i.lon],
      ];
      await engine.setIncidents(_lastIncidentPts);
    } catch (_) {
      if (!mounted || token != _incidentToken) return;
      final st = context.read<AppState>();
      if (st.navPhase == NavPhase.preview) {
        st.setIncidentsFound(0);
      }
    }
  }

  Future<void> _goTo(LuxPlace to) {
    final from = _from;
    final same = from != null &&
        distanceM(from.lat, from.lon, to.lat, to.lon) < 20;
    return routeFromTo(same ? null : from, to);
  }

  /// Asks for the end at once; closing the search leaves the start waiting
  /// on the map for a tap.
  Future<void> _goFrom(LuxPlace from) async {
    _update(() => _from = from);
    final to = await openPlaceSearch(
      context,
      camera: _viewCam(),
      hint: S.of('chooseDest'),
      withDevice: true,
    );
    if (to == null || !mounted) return;
    await routeFromTo(
      from,
      to.kind == kDevicePlace
          ? LuxPlace(name: S.of('myLocation'), lat: lat, lon: lon)
          : to,
    );
  }

  Future<void> routeTo(LuxPlace dest) => routeFromTo(null, dest);

  Future<void> _resumeTrip() async {
    final state = context.read<AppState>();
    final trip = state.pendingTrip;
    state.pendingTrip = null;
    if (trip == null) return;
    try {
      final dest = LuxPlace.fromJson(trip['dest'] as Map<String, dynamic>);
      final from = trip['from'] == null
          ? null
          : LuxPlace.fromJson(trip['from'] as Map<String, dynamic>);
      final stops = [
        for (final s in (trip['stops'] as List? ?? const []))
          LuxPlace.fromJson(s as Map<String, dynamic>),
      ];
      final m = TravelMode.values
          .where((e) => e.name == trip['mode'])
          .firstOrNull;
      if (m != null) await state.setMode(m);
      for (var i = 0; i < 40 && !_hasRealFix && from == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (!mounted) return;
      }
      if (!mounted || state.navPhase != NavPhase.idle) return;
      await routeFromTo(from, dest, stops: stops);
      if (!mounted) return;
      if (trip['nav'] == true &&
          from == null &&
          !state.isTransit &&
          state.navPhase == NavPhase.preview) {
        final i = state.routeAlts.indexWhere((a) => a.kind.name == trip['kind']);
        if (i > 0) await _pickAlt(i);
        await _startNavigation();
      }
    } catch (_) {}
  }

  Future<void> _rebuildForMode() async {
    final state = context.read<AppState>();
    final dest = state.destination;
    if (dest == null) return;
    if (state.navPhase == NavPhase.navigating ||
        state.navPhase == NavPhase.rerouting) {
      return;
    }
    await routeFromTo(state.routeOrigin, dest, stops: state.routeStops);
  }

  Future<void> _editRoute() {
    final st = context.read<AppState>();
    return _openPlanner(
        from: st.routeOrigin, to: st.destination, stops: st.routeStops);
  }

  void _keepTrip(AppState st) {
    final to = st.destination;
    if (to == null) return;
    st.addTrip(PastTrip(
      from: st.routeOrigin,
      to: to,
      stops: st.routeStops,
      mode: st.mode,
      at: DateTime.now(),
    ));
  }

  Future<void> _parkingAtEnd() async {
    final to = context.read<AppState>().destination;
    if (to == null) return;
    final p = await openPlaceSearch(context,
        camera: _viewCam(), kind: 'parking', around: to);
    if (p != null && mounted) await _goTo(p);
  }

  void _openSteps() {
    final st = context.read<AppState>();
    if (st.selectedAlt >= _variants.length) return;
    openLuxPage(context, RouteStepsPage(
      route: _variants[st.selectedAlt],
    ));
  }

  /// True when the drawn route starts at (or very near) the device — only
  /// then can turn-by-turn guidance drive progress. An explicit planner
  /// start elsewhere gives a preview-only route.
  bool _originIsDevice(AppState state) {
    final o = state.routeOrigin;
    if (o == null) return true;
    if (!_hasRealFix) return false;
    return distanceM(o.lat, o.lon, lat, lon) < (state.isTransit ? 400 : 150);
  }

  /// The settings and what the driver chose for this trip.
  RouteOptions _options(AppState st) => RouteOptions(
        avoidTolls: st.avoidTolls ||
            st.tripKind == RouteKind.free ||
            st.tripKind == RouteKind.freeShort,
        flatter: st.tripKind == RouteKind.flat,
        shorter: st.mode == TravelMode.car &&
            (st.tripKind == RouteKind.short ||
                st.tripKind == RouteKind.freeShort),
        avoidMotorways: st.avoidMotorways,
        avoidFerries: st.avoidFerries,
      );

  void _closeRoute() {
    _hideDoor();
    _routeToken++;
    context.read<AppState>().resetRoute();
    engine.drawRoute(null);
    engine.drawJams(const []);
    engine.drawEvents(const []);
    engine.drawTraveled(const []);
    engine.drawTransit(null);
    engine.setPins(points: []);
    engine.setIncidents(const []);
    engine.setCameras(const []);
    _lastIncidentPts = const [];
    engine.clearSelection();
    _incidentToken++; // a pending lookup must not repaint
  }

  Future<void> _repeatTrip(PastTrip trip) async {
    DLog.w('route', 'repeat a trip, ${trip.mode.name}');
    _didInitialCenter = true;
    final st = context.read<AppState>();
    st.setTransitWhen(const TransitWhen());
    await st.setMode(trip.mode);
    if (!mounted) return;
    await routeFromTo(trip.from, trip.to, stops: trip.stops);
  }

  Future<void> _openPlanner({
    LuxPlace? to,
    LuxPlace? from,
    List<LuxPlace> stops = const [],
  }) async {
    final plan =
        await showRoutePlanner(context, from: from, to: to, stops: stops);
    if (plan == null || !mounted) return;
    await routeFromTo(plan.from, plan.to, stops: plan.stops);
  }
}
