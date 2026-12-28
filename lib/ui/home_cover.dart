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

  /// The style is built in the app and needs no network, so one that does not
  /// come is worth a line in the log.
  void _onStyleTimeout(String sig) {
    if (!mounted || _loadedSig == sig || _pendingSig != sig) return;
    final visible = WidgetsBinding.instance.lifecycleState ==
            AppLifecycleState.resumed &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    DLog.w('style', 'timeout visible=$visible');
    _pendingSig = '';
    _ensureWatchdog(sig);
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
    // Called from the build itself: the layer still holds the old look.
    _dropShot();
    try {
      final b = _mapKey.currentContext?.findRenderObject();
      if (b is RenderRepaintBoundary) {
        _shot = b.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context));
      }
    } catch (e) {
      DLog.w('cover', 'no picture $e');
    }
    _scrimUp = true;
    _scrimSolid = true;
  }

  void _dropShot() {
    final s = _shot;
    _shot = null;
    // The frame on the screen may still show it.
    if (s != null) Timer(const Duration(seconds: 1), s.dispose);
  }

  /// v6.5: the reveal — a short hold (first tiles land), then a 340 ms
  /// fade to transparent, then the scrim unmounts completely.
  void _revealMap() {
    if (!mounted || !_scrimUp) return;
    _scrimTimer?.cancel();
    _scrimTimer = Timer(Duration(milliseconds: _shot == null ? 160 : 320), () {
      if (!mounted) return;
      _update(() => _scrimSolid = false);
      _scrimTimer = Timer(const Duration(milliseconds: 380), () {
        if (!mounted) return;
        _update(() {
          _scrimUp = false;
          _dropShot();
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
