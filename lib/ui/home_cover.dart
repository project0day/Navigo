part of 'home_screen.dart';

/// The curtain over a map that is loading or waking up.
extension _HomeCover on _HomeScreenState {
  void _ensureWatchdog(String sig) {
    if (_pendingSig == sig) return;
    _pendingSig = sig;
    _watchdog?.cancel();
    _watchdog =
        Timer(const Duration(seconds: 12), () => _onStyleTimeout(sig));
  }

  /// The style is built in the app and needs no network, so a map that does
  /// not report it is broken: it gets a new view.
  void _onStyleTimeout(String sig) {
    if (!mounted || _loadedSig == sig || _pendingSig != sig) return;
    final visible = WidgetsBinding.instance.lifecycleState ==
            AppLifecycleState.resumed &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    DLog.w('style', 'timeout visible=$visible');
    if (visible) _reviveMapAfterWake();
    _pendingSig = '';
    _ensureWatchdog(sig);
  }

  /// The cover must never outlive a working map: past 5 s on screen it is
  /// dropped if the map underneath draws, else the map is rebuilt once.
  Future<void> _guardTick() async {
    if (!mounted || _guardBusy) return;
    final visible = WidgetsBinding.instance.lifecycleState ==
            AppLifecycleState.resumed &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (!_scrimUp || !_everLoaded || !visible) {
      _scrimSince = null;
      if (!_scrimUp) _guardRevives = 0;
      return;
    }
    _scrimSince ??= DateTime.now();
    final held = DateTime.now().difference(_scrimSince!);
    if (held < const Duration(seconds: 5)) return;
    _guardBusy = true;
    try {
      final sig = await _mapSig();
      final alive = sig != null && _lively(sig);
      DLog.w('guard', 'cover held ${held.inSeconds}s alive=$alive '
          'solid=$_scrimSolid wakeShot=$_wakeShot revives=$_guardRevives');
      if (!mounted) return;
      _scrimSince = null;
      if (alive || _guardRevives >= 1) {
        _dropCover();
      } else {
        _guardRevives++;
        _reviveMapAfterWake();
      }
    } finally {
      _guardBusy = false;
    }
  }

  void _markLoaded(String sig) {
    DLog.w('style', 'loaded $sig');
    _loadedSig = sig;
    _watchdog?.cancel();
    _revealMap();
    if (!mounted) return;
    _update(() => _everLoaded = true);
  }

  /// v6.5: (re)arm the opaque cover — map creation, wake rebuild, theme
  /// switch. Cheap: one DecoratedBox.
  void _coverMap() {
    DLog.w('cover', 'up for style swap');
    _scrimTimer?.cancel();
    _scrimTimer = null;
    if (!mounted) return;
    if (_scrimUp && _scrimSolid) return; // already covering
    _update(() {
      _scrimUp = true;
      _scrimSolid = true;
    });
  }

  /// v6.5: the reveal — a short hold (first tiles land), then a 340 ms
  /// fade to transparent, then the scrim unmounts completely.
  void _revealMap() {
    if (!mounted || !_scrimUp) return;
    _scrimTimer?.cancel();
    final hold = !_wakeShot ? 160 : _everLoaded ? 650 : 1000;
    _scrimTimer = Timer(Duration(milliseconds: hold), () {
      if (!mounted) return;
      _update(() => _scrimSolid = false);
      _scrimTimer = Timer(const Duration(milliseconds: 380), () {
        if (!mounted) return;
        _update(() {
          _scrimUp = false;
          _wakeShot = false;
        });
      });
    });
  }

  /// v6.5: the cover color is the ACTIVE MAP THEME's own land color —
  /// the reveal reads as the map fading in, not as a foreign overlay.
  Color _scrimColor(AppState state) {
    return mapStyleInfo(state.renderedStyle).land;
  }

  String _styleSig(AppState st) =>
      '${st.renderedStyle.name}|${S.current.languageCode}';

  Future<void> _checkMapAlive() async {
    while (mounted && !(ModalRoute.of(context)?.isCurrent ?? true)) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (_lifeWasPaused) return;
    }
    if (!mounted) return;
    final shot = _shot, ref = _shotSig;
    final covered = shot != null && ref != null;
    if (covered && !_wakeShot) {
      _scrimTimer?.cancel();
      _update(() {
        _scrimUp = true;
        _scrimSolid = true;
        _wakeShot = true;
      });
    }
    final until = DateTime.now().add(const Duration(milliseconds: 2600));
    final began = DateTime.now();
    var alive = false;
    // The system still unfolds the window: no work and no change under it.
    if (covered) await Future<void>.delayed(const Duration(milliseconds: 480));
    if (!mounted || _lifeWasPaused) return;
    while (DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 140));
      if (!mounted || _lifeWasPaused) return;
      final sig = await _mapSig();
      if (sig == null) continue;
      alive = _lively(sig);
      if (!covered && alive) return;
      if (covered && !_scrimUp) return;
      if (covered && _close(sig, ref)) break;
      // The map may have moved on since the picture was taken.
      if (alive && DateTime.now().difference(began).inMilliseconds > 900) break;
    }
    if (!mounted) return;
    if (!alive && !_lively(await _mapSig())) {
      DLog.w('wake', 'map not alive, revive');
      _reviveMapAfterWake();
      return;
    }
    DLog.w('wake', 'check alive=$alive covered=$covered '
        '${DateTime.now().difference(began).inMilliseconds}ms');
    if (!covered) return;
    if (!_lifeWasPaused && _scrimUp) _dropCover();
  }

  /// A touch must act on the live map at once, not on its picture.
  void _touchCover() {
    if (!_scrimUp || !_wakeShot || !_everLoaded) return;
    DLog.w('wake', 'touched, cover off');
    _scrimTimer?.cancel();
    _update(() {
      _scrimUp = false;
      _scrimSolid = false;
      _wakeShot = false;
    });
  }

  void _dropCover() {
    _scrimTimer?.cancel();
    _update(() => _scrimSolid = false);
    _scrimTimer = Timer(const Duration(milliseconds: 380), () {
      if (!mounted) return;
      _update(() {
        _scrimUp = false;
        _wakeShot = false;
      });
    });
  }

  Future<Uint8List?> _mapSig() async {
    try {
      final img = await _mapImage(0.05);
      if (img == null) return null;
      final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  Future<ui.Image?> _mapImage(double ratio, {String? keep}) async {
    if (DirectMap.on) {
      return DirectMap.shot(ratio / MediaQuery.devicePixelRatioOf(context),
          keep: keep);
    }
    final b = _mapKey.currentContext?.findRenderObject();
    return b is RenderRepaintBoundary ? b.toImage(pixelRatio: ratio) : null;
  }

  static bool _lively(Uint8List? px) {
    if (px == null) return true;
    var lo = 255, hi = 0, alpha = 0;
    for (var i = 0; i < px.length; i += 4) {
      final g = (px[i] + px[i + 1] + px[i + 2]) ~/ 3;
      if (g < lo) lo = g;
      if (g > hi) hi = g;
      if (px[i + 3] > alpha) alpha = px[i + 3];
    }
    return alpha > 0 && hi - lo > 6;
  }

  static bool _close(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var sum = 0;
    for (var i = 0; i < a.length; i += 4) {
      sum += (a[i] - b[i]).abs() + (a[i + 1] - b[i + 1]).abs() +
          (a[i + 2] - b[i + 2]).abs();
    }
    return sum / (a.length / 4 * 3) < 5;
  }

  /// The last picture before leaving is [exact]: a softer one melting into the
  /// live map looks like a change of zoom.
  Future<void> _grabShot({bool exact = false}) async {
    _shotTimer?.cancel();
    if (!mounted || _scrimUp) return;
    try {
      final st = context.read<AppState>();
      final plain = st.navPhase == NavPhase.idle && st.destination == null;
      // A map that glides on after its picture comes back in another place.
      final at = exact && DirectMap.on && !navCam.live
          ? await DirectMap.settle()
          : null;
      if (!mounted) return;
      final cam = at == null
          ? null
          : LuxCam(
              lat: at[0], lon: at[1], zoom: at[2], bearing: at[3], tilt: at[4]);
      if (cam != null) st.saveCamera(cam);
      final img = exact && DirectMap.on
          ? await _mapImage(MediaQuery.devicePixelRatioOf(context),
              keep: cam == null || !plain
                  ? null
                  : LastMap.key(_styleSig(st), cam))
          : await _mapImage(1.8);
      if (img == null) return;
      final sig = await _mapSig();
      if (_wakeShot || sig == null || !_lively(sig)) {
        img.dispose();
        return;
      }
      _shot?.dispose();
      _shot = img;
      _shotSig = sig;
    } catch (_) {}
  }

  /// v6.1: rebuild the native map view after a real background round-trip
  /// (lock screen / sleep / biometric). Deterministic by construction:
  /// a NEW MapView is created, so the dead-surface class of bugs is gone —
  /// at the cost of a short re-render from the native tile cache (no
  /// network needed). Cheap, and it only happens after a wake.
  void _reviveMapAfterWake() {
    if (!mounted) return;
    final pos = _goodCam ?? engine.cameraPosition;
    DLog.w('wake', 'revive map rev=${_mapRev + 1} zoom=${pos?.zoom}');
    // v6.5: the fresh native view starts blank — cover it until the
    // style reloads (the reveal happens in onStyleLoadedCallback).
    _scrimUp = true;
    _scrimSolid = true;
    _wakeShot = _shot != null;
    final rev = _mapRev + 1;
    Timer(const Duration(seconds: 6), () {
      if (mounted && _mapRev == rev && _scrimUp) _dropCover();
    });
    _update(() {
      _mapRev++;
      if (pos != null) {
        _wakeCam = ml.CameraPosition(
          target: pos.target,
          zoom: pos.zoom,
          bearing: pos.bearing,
          tilt: pos.tilt,
        );
        zoom0 = pos.zoom;
      }
      // The signatures guard against REDUNDANT platform calls; the new
      // controller has not received any of that state yet — force re-push.
      _puckSig = '';
      _favSig = '';
    });
  }

  // The MaplibreMap widget reacts to a changed `styleString` natively; the
  // engine caches the document per signature and re-installs overlays in
  // onStyleLoaded.

  Future<void> _restoreOverlays(AppState state) async {
    if (state.destination == null) return;
    if (transitRide != null) {
      await _drawEnds(state);
      return _drawRide();
    }
    // v5.7: transit legs survive style reloads too.
    final plan = state.transitPlan;
    if (state.isTransit && plan != null) {
      await engine.drawTransit([
        for (final leg in plan.legs)
          TransitLineLeg(leg.points, walk: leg.isWalk, color: leg.color),
      ]);
      await _drawEnds(state);
      return;
    }
    _camsShown = '';
    if (_lastIncidentPts.isNotEmpty) {
      await engine.setIncidents(_lastIncidentPts);
    }
    if (state.routeLine.length >= 2 &&
        (state.navPhase == NavPhase.preview ||
            state.navPhase == NavPhase.navigating ||
            state.navPhase == NavPhase.rerouting)) {
      await engine.drawRoute(state.routeLine);
      await _syncJams(state);
      if (state.traveledLine.length >= 2) {
        await engine.drawTraveled(state.traveledLine);
      }
      await _drawEnds(state);
    }
  }
}
