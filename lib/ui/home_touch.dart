part of 'home_screen.dart';

/// Taps on the map, place cards and the street view figure.
extension _HomeTouch on _HomeScreenState {
  double _metresFor(double lat, double dp) =>
      dp *
      78271.517 *
      math.cos(lat * math.pi / 180) /
      math.pow(2, engine.cameraPosition?.zoom ?? 15);

  Future<StreetItem?> _streetNear(ml.LatLng at, double radius) async {
    final sw = Stopwatch()..start();
    final tile = await StreetCover.I.at(at.latitude, at.longitude);
    final tTile = sw.elapsedMilliseconds;
    final it = await StreetPhotos.I
        .findAt(tile, at.latitude, at.longitude, radius);
    DLog.w('pick', '${at.latitude.toStringAsFixed(5)},'
        '${at.longitude.toStringAsFixed(5)} r=${radius.round()}m '
        'tile=${tTile}ms find=${sw.elapsedMilliseconds - tTile}ms '
        '-> ${it?.id ?? 'none'}');
    return it;
  }

  /// A tap on a covered street, while the layer is on.
  Future<bool> _openStreetAt(ml.LatLng at) async {
    final tile = StreetCover.I.peekAt(at.latitude, at.longitude);
    if (tile == null) return false;
    final r = _metresFor(at.latitude, 14).clamp(8.0, 60.0);
    if (tile.near(at.latitude, at.longitude, r, max: 1).isEmpty &&
        !tile.pmxNear(at.latitude, at.longitude, r)) {
      return false;
    }
    final it = await _streetNear(at, r);
    if (it == null || !mounted) return false;
    await openStreetView(
      context,
      collection: it.collection,
      id: it.id,
      host: it.host,
      heading: it.azimuth,
      targetLat: at.latitude,
      targetLon: at.longitude,
    );
    return true;
  }

  void _pickPegman() {
    final st = context.read<AppState>();
    _layerWas = st.streetLayer;
    if (!st.streetLayer) st.toggleStreetLayer();
  }

  void _restoreLayer() {
    if (!mounted) return;
    final st = context.read<AppState>();
    if (_layerWas == false && st.streetLayer) st.toggleStreetLayer();
    _layerWas = null;
  }

  Future<StreetItem?> _pegmanFind(ml.LatLng ll) async {
    final it = await _streetNear(
        ll, _metresFor(ll.latitude, 26).clamp(25.0, 120.0));
    if (it != null) {
      unawaited(primeStreetView(it.collection, it.id, it.host));
    }
    return it;
  }

  /// Looks the photo up while the figure still hangs over the spot.
  Future<void> _aimPegman(Offset ground) async {
    final ll = await engine
        .toLatLng(ground * MediaQuery.devicePixelRatioOf(context));
    if (ll == null || !mounted) return;
    _aim = (at: ground, ll: ll, found: _pegmanFind(ll));
  }

  /// Once the landing bounce is over, the map itself holds the figure.
  Future<void> _pinPegman(PegmanFlight flight, ml.LatLng ll) async {
    final png = await (_pegPng ??=
        pegmanPng(MediaQuery.devicePixelRatioOf(context)));
    if (flight.follow == null) return;
    if (!await engine.showPegman(ll, png)) return;
    if (flight.follow == null) {
      await engine.hidePegman();
      return;
    }
    final p = await engine.toScreen(ll);
    if (!mounted || p == null) return;
    final at = p / MediaQuery.devicePixelRatioOf(context);
    DLog.w('pegman', 'pinned off=${(at - flight.ground).dx.toStringAsFixed(1)},'
        '${(at - flight.ground).dy.toStringAsFixed(1)}');
    // The symbol needs a moment to be placed before the copy above goes.
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (flight.follow != null) flight.onMap = true;
  }

  Future<void> _unpinPegman(PegmanFlight flight, ml.LatLng? ll) async {
    final p = ll == null ? null : await engine.toScreen(ll);
    if (!mounted) return;
    flight.lift(p == null ? null : p / MediaQuery.devicePixelRatioOf(context));
    unawaited(engine.hidePegman());
  }

  Future<void> _dropPegman(PegmanFlight flight) async {
    final ground = flight.ground;
    final landed = flight.drop();
    final size = MediaQuery.sizeOf(context);
    final t = Stopwatch()..start();
    final aim = _aim;
    _aim = null;
    final ready = aim != null && (aim.at - ground).distance < 10;
    final ll = ready
        ? aim.ll
        : await engine
            .toLatLng(ground * MediaQuery.devicePixelRatioOf(context));
    if (ll != null) {
      final p0 = engine.project(ll.latitude, ll.longitude, size);
      if (p0 != null) {
        final fix = ground - p0;
        flight.follow = () {
          final p = engine.project(ll.latitude, ll.longitude, size);
          return p == null ? null : p + fix;
        };
        DLog.w('pegman', 'at ${ll.latitude.toStringAsFixed(6)},'
            '${ll.longitude.toStringAsFixed(6)} fix=${fix.dx.toStringAsFixed(1)},'
            '${fix.dy.toStringAsFixed(1)} z=${engine.cameraPosition?.zoom.toStringAsFixed(2)}');
        unawaited(landed.then((_) => _pinPegman(flight, ll)));
      }
    }
    final it = ll == null
        ? null
        : await (ready ? aim.found : _pegmanFind(ll))
            .timeout(const Duration(seconds: 15), onTimeout: () => null);
    final tFind = t.elapsedMilliseconds;
    if (!mounted) return;
    if (ll == null || it == null) {
      await landed;
      await _unpinPegman(flight, ll);
      DLog.w('pegman', 'none ahead=$ready find=${tFind}ms');
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of('noStreet'))),
      );
      await flight.fail();
      _restoreLayer();
      return;
    }
    final ok = await primeStreetView(it.collection, it.id, it.host)
        .timeout(const Duration(seconds: 5), onTimeout: () => false);
    await landed;
    DLog.w('pegman', 'drop ${it.id} ahead=$ready find=${tFind}ms '
        'photo=${t.elapsedMilliseconds - tFind}ms primed=$ok '
        'total=${t.elapsedMilliseconds}ms');
    if (!mounted) return;
    await _unpinPegman(flight, ll);
    if (!mounted) return;
    final spot = flight.ground;
    unawaited(flight.vanish());
    await openStreetView(
      context,
      collection: it.collection,
      id: it.id,
      host: it.host,
      heading: it.azimuth,
      targetLat: ll.latitude,
      targetLon: ll.longitude,
      revealFrom: spot,
    );
    _restoreLayer();
  }

  void _setRuler(List<List<double>>? points) {
    _update(() => _ruler = points);
    unawaited(engine.extras.drawRuler(points ?? const []));
  }

  /// Shows the way into the building of [p], once it is known.
  Future<void> _showDoor(LuxPlace p) async {
    const wide = {
      'city', 'town', 'village', 'suburb', 'street', 'state', 'region',
      'country', 'county', 'quarter', 'municipality', 'capital',
    };
    final key = _doorOf = '${p.lat},${p.lon}';
    await engine.extras.showDoor(null);
    if (wide.contains(p.category)) return;
    final d = await Doors.I.of(overpass, p.lat, p.lon);
    if (mounted && _doorOf == key && d != null) await engine.extras.showDoor(d);
  }

  void _hideDoor() {
    _doorOf = '';
    unawaited(engine.extras.showDoor(null));
  }

  /// Where the road to [p] ends.
  Door _endOf(LuxPlace p) => Doors.I.peek(p.lat, p.lon) ?? (p.lat, p.lon);

  Future<void> _onMapTap(math.Point<double> point, ml.LatLng coords) async {
    final state = context.read<AppState>();
    if (_ruler case final r? when state.navPhase == NavPhase.idle) {
      HapticFeedback.selectionClick();
      _setRuler([...r, [coords.latitude, coords.longitude]]);
      return;
    }
    if (state.navPhase == NavPhase.navigating ||
        state.navPhase == NavPhase.rerouting) {
      return;
    }
    // v5.5: a sheet is opening or open — ignore the tap (the user's
    // duplicate-window bug: two fast taps pushed two identical sheets).
    if (_sheetBusy || luxSheetOpen) return;
    _sheetBusy = true;
    try {
      if (state.streetLayer && await _openStreetAt(coords)) {
        return;
      }
      if (engine.extras.wildfireAt(coords.latitude, coords.longitude,
          _metresFor(coords.latitude, 24)) case final wild?) {
        _sheetBusy = false;
        await showWildfire(context, wild);
        return;
      }
      if (engine.extras.fireAt(coords.latitude, coords.longitude,
          _metresFor(coords.latitude, 24)) case final fire?) {
        _sheetBusy = false;
        await showFireSheet(context, fire);
        return;
      }
      if (engine.extras.eventAt(coords.latitude, coords.longitude,
          _metresFor(coords.latitude, 24)) case final event?) {
        _sheetBusy = false;
        await showRoadEvent(context, event, engine.extras);
        return;
      }
      if (state.car case final car?) {
        final r = _metresFor(coords.latitude, 24);
        if (distanceM(coords.latitude, coords.longitude, car.lat, car.lon) < r) {
          _sheetBusy = false;
          await _openCard(car);
          return;
        }
      }
      final picked = await engine.pickPoi(
        Offset(point.x.toDouble(), point.y.toDouble()),
        coords.latitude,
        coords.longitude,
      );
      if (picked != null && picked.name.isNotEmpty) {
        await engine.clearBuildingHighlight();
        if (!mounted) return;
        _sheetBusy = false; // from here the sheet guard is luxSheetOpen
        await _openCard(
          LuxPlace(
            name: picked.name,
            subtitle: picked.category,
            lat: picked.lat,
            lon: picked.lon,
            kind: 'poi',
          ),
          chip: chipOnMap(picked.cls, picked.category),
        );
        return;
      }
      final zoom = engine.cameraPosition?.zoom ?? 0;
      if (zoom >= 15) {
        final b = await engine.pickBuilding(
          Offset(point.x.toDouble(), point.y.toDouble()),
          coords.latitude,
          coords.longitude,
        );
        if (b != null) {
          final cLat = b.lat;
          final cLon = b.lon;
          DLog.w('pick', 'building tap $cLat,$cLon centroid '
              '${b.centroidLat},${b.centroidLon}');
          await engine.showSelection(cLat, cLon);
          await engine.highlightBuilding(b.ring);
          if (!mounted) return;
          _sheetBusy = false;
          await _openCard(
            LuxPlace(
              name: b.name ?? '',
              subtitle: '',
              lat: cLat,
              lon: cLon,
              kind: 'building',
            ),
            building: BuildingInfo(heightM: b.heightM),
          );
          return;
        }
      }
      await engine.clearBuildingHighlight();
      await _dropPin(coords.latitude, coords.longitude);
      if (!mounted) return;
      _sheetBusy = false;
      await _openCard(
        LuxPlace(
          name: S.of('droppedPin'),
          subtitle:
              '${coords.latitude.toStringAsFixed(5)}, ${coords.longitude.toStringAsFixed(5)}',
          lat: coords.latitude,
          lon: coords.longitude,
          kind: 'pin',
        ),
      );
      await _liftPin();
    } finally {
      _sheetBusy = false;
    }
  }

  Future<void> _openCard(LuxPlace place,
      {BuildingInfo? building, String? chip}) async {
    final kind = place.kind == 'poi' ? place.subtitle : place.category;
    chip ??= place.kind == 'poi'
        ? chipNear(kind ?? '') ?? 'a-poi'
        : kind == null ? null : chipNear(kind);
    if (chip != null) {
      final style = context.read<AppState>().renderedStyle;
      unawaited(engine.markPlace(place, chip,
          dark: style.isDark,
          plain: style.plain));
    }
    unawaited(_showDoor(place));
    unawaited(_liftIntoView(place.lat, place.lon));
    await showPlaceSheet(
      context,
      place,
      onRoute: _goTo,
      onFrom: _goFrom,
      from: _from,
      building: building,
    );
    unawaited(engine.unmarkPlace());
    if (!mounted) return;
    final to = context.read<AppState>().destination;
    if (to == null) {
      _hideDoor();
    } else if (to.lat != place.lat || to.lon != place.lon) {
      unawaited(_showDoor(to));
    }
  }

  /// Keeps the chosen point in the part of the map above the card.
  Future<void> _liftIntoView(double la, double lo) async {
    final size = MediaQuery.sizeOf(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final at = await engine.toScreen(ml.LatLng(la, lo));
    if (at == null || !mounted) return;
    final p = at / ratio;
    final free = size.height * (1 - kCardHalf);
    if (p.dy > 210 && p.dy < free - 70 && p.dx > 30 && p.dx < size.width - 30) {
      return;
    }
    // Right of the street window, which sits on the edge of the card.
    final goal = Offset(size.width * 0.5, free * 0.6);
    final c = Offset(size.width / 2, size.height / 2) + p - goal;
    final to = await engine.toLatLng(c * ratio);
    if (to == null || !mounted) return;
    await _moveProgrammatic(() =>
        engine.moveTo(to, duration: const Duration(milliseconds: 380)));
  }

  Future<void> _dropPin(double la, double lo) async {
    if (context.read<AppState>().navPhase != NavPhase.idle) {
      await engine.showSelection(la, lo);
      return;
    }
    await engine.clearSelection();
    await engine.setPins(points: [
      [la, lo],
    ], icons: const ['lux-pin-drop']);
  }

  Future<void> _liftPin() async {
    if (!mounted) return;
    if (context.read<AppState>().navPhase == NavPhase.idle) {
      await engine.setPins(points: []);
    }
  }

  Future<void> _onMapLongPress(
    math.Point<double> point,
    ml.LatLng coords,
  ) async {
    final state = context.read<AppState>();
    if (state.navPhase == NavPhase.navigating ||
        state.navPhase == NavPhase.rerouting) {
      return;
    }
    if (_sheetBusy || luxSheetOpen || _ruler != null) return;
    _sheetBusy = true;
    try {
      await _dropPin(coords.latitude, coords.longitude);
      LuxPlace place;
      try {
        place = await geocoding
            .reverse(coords.latitude, coords.longitude)
            .timeout(const Duration(seconds: 4));
      } catch (_) {
        place = LuxPlace(
          name: S.of('droppedPin'),
          subtitle:
              '${coords.latitude.toStringAsFixed(5)}, ${coords.longitude.toStringAsFixed(5)}',
          lat: coords.latitude,
          lon: coords.longitude,
        );
      }
      if (!mounted) return;
      await showLuxSheet(
        context: context,
        tag: 'mapmenu',
        scrollable: false,
        builder: (_) => _MapLongPressMenu(
          place: place,
          from: _from,
          onRouteHere: () {
            Navigator.of(context).pop();
            _goTo(place);
          },
          onRouteFrom: () {
            Navigator.of(context).pop();
            _goFrom(place);
          },
          onFavorite: () async {
            Navigator.of(context).pop();
            await editPlace(context, place.copyWith(kind: 'pin'));
          },
          onMeasure: () {
            Navigator.of(context).pop();
            if (state.navPhase != NavPhase.idle) _closeRoute();
            _setRuler([[place.lat, place.lon]]);
          },
          onShare: () {
            Navigator.of(context).pop();
            NavNotifications.shareText(
              place.name,
              '${place.name}\n'
              'https://www.openstreetmap.org/?mlat=${place.lat}&mlon=${place.lon}#map=17/${place.lat}/${place.lon}',
            );
          },
        ),
      );
      await _liftPin();
    } finally {
      _sheetBusy = false;
    }
  }

  Future<void> _showPicked(LuxPlace picked) async {
    // A late first GPS fix must not pull the map back from the chosen place.
    _didInitialCenter = true;
    DLog.w('search', 'pick "${picked.name}" kind=${picked.kind} '
        '${picked.lat.toStringAsFixed(5)},${picked.lon.toStringAsFixed(5)}');
    if (picked.kind != 'home' && picked.kind != 'work') {
      final state = context.read<AppState>();
      unawaited(state
          .addRecent(picked)
          .then((_) => PinNames.resolve(state, geocoding)));
    }
    await _moveProgrammatic(
      () => engine.moveTo(
        ml.LatLng(picked.lat, picked.lon),
        zoom: switch (picked.category) {
          'state' || 'region' || 'county' => 9,
          'city' || 'capital' => 11.5,
          'town' || 'municipality' => 13,
          'village' || 'suburb' || 'borough' => 14,
          _ => 15.8,
        },
      ),
    );
    if (!mounted) return;
    await _openCard(
      picked,
    );
  }
}
