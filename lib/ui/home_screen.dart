/// The main screen: one clean map-first surface.
///
/// Overlay budget (learned from v1/v2 feedback): a single search pill row,
/// one control capsule on the right, one travel-mode capsule bottom-left and
/// ONE bottom panel that swaps content. Nothing else.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/scheduler.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter/services.dart';
import 'package:flutter_compass/flutter_compass.dart';
import '../map/gl/gl.dart' as ml;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../core/app_links.dart';
import '../core/app_state.dart';
import '../core/journal.dart';
import '../core/journal_stats.dart';
import '../core/dlog.dart';
import '../core/geo_math.dart';
import '../core/lux_theme.dart';
import '../core/strings.dart';
import '../core/suncalc.dart';
import '../map/carto/carto_palette.dart';
import '../map/carto/carto_style.dart' show kClosest, chipNear, chipOnMap;
import '../core/car_link.dart';
import 'car_sheet.dart';
import 'found_sheet.dart';
import '../map/location_stream.dart';
import '../map/map_catalog.dart';
import '../map/map_engine.dart';
import '../map/sprites.dart' show stopPin;
import '../map/nav_cam.dart';
import '../map/over_map.dart';
import '../route/maneuver_text.dart';
import '../route/nav_phrases.dart';
import '../route/route_track.dart';
import '../route/turn_photos.dart';
import 'about_page.dart';
import 'map_mark.dart';
import 'nav_hud.dart';
import '../places/doors.dart';
import '../places/flyby_alarm.dart';
import '../places/geocoding.dart';
import '../places/live_traffic.dart';
import '../places/traffic.dart';
import '../places/photo_cache.dart';
import '../places/place_store.dart';
import '../places/pin_names.dart';
import '../places/place_hours.dart';
import '../places/place_text.dart';
import '../places/street_cover.dart';
import '../places/street_photos.dart';
import '../route/detour.dart';
import '../route/incidents.dart';
import '../route/nav_notifications.dart';
import '../route/nav_session.dart';
import '../route/overpass.dart';
import '../route/road_signs.dart';
import '../route/route_service.dart';
import '../route/official_radars.dart';
import '../route/speed_cameras.dart';
import '../route/speed_limits.dart';
import '../route/sun_glare.dart';
import '../route/transit_model.dart';
import '../route/transit_service.dart';
import '../route/transit_session.dart';
import '../route/voice.dart';
import '../places/along.dart';
import '../core/desk.dart';
import '../offline/place_index.dart';
import 'along_sheet.dart';
import 'trips_page.dart';
import 'earth_page.dart';
import 'go_buttons.dart';
import 'layers_sheet.dart';
import 'page_parts.dart';
import 'pegman.dart';
import 'place_editor.dart';
import 'place_parts.dart';
import 'place_sheet.dart';
import 'ride_hud.dart';
import 'ruler_card.dart';
import 'route_panel.dart';
import 'route_planner_sheet.dart';
import 'route_steps_page.dart';
import 'saved_sheet.dart';
import 'search_page.dart';
import 'settings_sheet.dart';
import 'overhead_page.dart' show OverheadPage, SkySpot, SkySpots, SpotKind;
import 'sky_page.dart';
import 'street_view.dart';
import 'when_sheet.dart';
import 'transit_page.dart';
import 'weather_chip.dart';
import 'widgets.dart';

part 'home_cover.dart';
part 'home_route.dart';
part 'home_guide.dart';
part 'home_ride.dart';
part 'home_sky.dart';
part 'home_touch.dart';
part 'home_widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final MapEngine engine = MapEngine();
  final LocationStream location = LocationStream();
  final RouteService routes = RouteService();
  final Geocoding geocoding = Geocoding();
  // v5.5: roadworks / closures along the active route (best effort).
  final IncidentService incidents = IncidentService();

  /// v6.1: incident points of the CURRENT route preview — the wake rebuild
  /// re-creates the map view, and this is what goes back onto it.
  List<List<double>> _lastIncidentPts = const [];
  // v5.7: public transport (Transitous — keyless GTFS routing).
  final TransitService transit = TransitService();
  // v5.8: SPEED LIMITS + SPEED CAMERAS (OpenStreetMap via Overpass,
  // keyless — the same data OsmAnd rides on).
  final Overpass overpass = Overpass();
  late final SpeedLimits limits = SpeedLimits(overpass);
  late final CameraStore cameras = CameraStore(overpass);
  bool _overcast = false;
  DateTime _sunAt = DateTime(2000), _flowAt = DateTime(2000);
  double _sunSaid = -1e9, _sunHushed = -1;
  final Set<String> _roadSaid = {};
  bool _seeking = false;

  /// Points of the ruler, null while nothing is measured.
  List<List<double>>? _ruler;
  String _doorOf = '';
  List<RoadSign> _signs = const [];
  double _signsTo = 0;
  DateTime _signsAt = DateTime(2000), _foretold = DateTime(2000);
  DateTime _seekAfter = DateTime(2000), _offeredAt = DateTime(2000);
  CamWatch? _camWatch;
  bool _camsLoading = false;
  String _camsShown = '';

  late final NavCam navCam = NavCam(
    over: engine.over,
    view: () => engine.view,
    onReleased: () {
      if (mounted && followMe) setState(() => followMe = false);
    },
  );

  /// Full routes behind the variant chips, so guidance starts on the one
  /// that was picked.
  List<LuxRoute> _variants = const [];

  /// Traffic asked for while the variants were compared, by their lines.
  Map<List<List<double>>, RouteTraffic> _live = Map.identity();
  DateTime _askedAt = DateTime(0);
  DateTime _variantsAt = DateTime(0);

  NavFix? _lastFix;
  DateTime _seenAt = DateTime(2000);
  Timer? _blind;
  bool _tunnelBusy = false;
  late final AlongRoute _along = AlongRoute(routes);
  bool _rerouting = false;
  DateTime _lostSaid = DateTime(2000);
  bool _offline = false;
  NavVoice? voice;
  NavSession? nav;
  TransitSession? transitRide;

  Timer? _autoNightTimer;

  bool _navOverview = false;

  // v5.7: notification throttle — the FGS notification is re-posted at
  // most once per 2.5 s unless the MANEUVER changed.
  String _notifSig = '';
  Timer? _notifThrottle;

  bool _sheetBusy = false;
  int _incidentToken = 0;

  /// v5.5: the buildings MODE is applied to the LIVE map on every state
  /// change (v5.4 only applied it on the next style reload).
  BuildingsMode? _appliedBld;
  bool? _appliedSmall;
  bool? _appliedSun;
  DateTime _lightAt = DateTime(2000);
  double _turnAt = -1;
  double _trimmedAt = -1;
  String _appliedStreet = '';
  String _appliedExtras = '';

  StreamSubscription<CompassEvent>? _compassSub;
  double? _lastAppliedHeading;

  bool gpsReady = false;
  // The whole world until a saved camera or the first fix says where.
  static const _noLat = 20.0, _noLon = 0.0;
  double lat = _noLat, lon = _noLon;
  double zoom0 = 1.6;
  double heading = 0;

  /// The way last driven or walked; a parked marker keeps it.
  double _course = 0;

  // v5.1 CAMERA CONTRACT: the map NEVER drags itself back to the user while
  // the user is browsing. The camera follows the finger — period. One-time
  // centering happens on the very first GPS fix; afterwards only the
  // recenter button (or an active navigation session) may move the camera.
  bool followMe = false; // true → recenter button shows the "pinned" state
  bool _didInitialCenter = false;
  bool _cameraProgrammatic = false; // our own animations ≠ user gestures
  Timer? _followDebounce;
  bool _northUp = false;

  final ValueNotifier<double> _bearing = ValueNotifier(0);
  final ValueNotifier<double> _pitch = ValueNotifier(0);

  double? _camT0, _camZ0, _camZ1, _camLast, _camGap;
  ml.CameraPosition? _camP0, _camP1;
  int _camMoves = 0;
  final List<FrameTiming> _camFrames = [];

  void _onTimings(List<FrameTiming> ts) {
    if (_camT0 != null && _camFrames.length < 4000) _camFrames.addAll(ts);
  }

  double get _clockS => DateTime.now().microsecondsSinceEpoch / 1e6;

  void _camTrack(ml.CameraPosition pos) {
    final now = _clockS;
    if (_camT0 == null) {
      _camT0 = now;
      _camZ0 = pos.zoom;
      _camP0 = pos;
      _camGap = 0;
      _camMoves = 0;
      _camFrames.clear();
    } else {
      _camGap = math.max(_camGap!, now - _camLast!);
    }
    _camLast = now;
    _camZ1 = pos.zoom;
    _camP1 = pos;
    _camMoves++;
  }

  void _camReport() {
    final t0 = _camT0;
    if (t0 == null) return;
    _camT0 = null;
    final dur = _camLast! - t0;
    if (_camMoves < 6 || dur < 0.15) return;
    // Timings come in batches, those of the gesture before among them.
    int wall(FrameTiming f) => f.timestampInMicroseconds(ui.FramePhase.rasterFinishWallTime);
    final fs = [
      for (final f in _camFrames)
        if (wall(f) >= t0 * 1e6 && wall(f) <= t0 * 1e6 + dur * 1e6 + 50000) f,
    ];
    int ms(Duration d) => d.inMicroseconds ~/ 1000;
    var bMax = 0, rMax = 0, bSum = 0, rSum = 0, jank = 0, gapMax = 0;
    int? prev;
    for (final f in fs) {
      final b = ms(f.buildDuration), r = ms(f.rasterDuration);
      bSum += b;
      rSum += r;
      bMax = math.max(bMax, b);
      rMax = math.max(rMax, r);
      if (ms(f.totalSpan) > 20) jank++;
      final v = f.timestampInMicroseconds(ui.FramePhase.vsyncStart) ~/ 1000;
      if (prev != null) gapMax = math.max(gapMax, v - prev);
      prev = v;
    }
    final n = math.max(fs.length, 1);
    DLog.w('cam', '${(dur * 1000).round()}ms moves=$_camMoves '
        'evGap=${(_camGap! * 1000).round()}ms '
        'z ${_camZ0!.toStringAsFixed(2)}->${_camZ1!.toStringAsFixed(2)} '
        'frames=${fs.length} build ${bSum ~/ n}/${bMax}ms '
        'raster ${rSum ~/ n}/${rMax}ms jank=$jank frameGap=${gapMax}ms '
        'brg ${_camP0!.bearing.toStringAsFixed(1)}->${_camP1!.bearing.toStringAsFixed(1)} '
        'tilt ${_camP1!.tilt.toStringAsFixed(0)} '
        'shift ${distanceM(_camP0!.target.latitude, _camP0!.target.longitude, _camP1!.target.latitude, _camP1!.target.longitude).round()}m');
  }

  /// AppState bound in _boot — needed to detach the listener in dispose.
  AppState? _boundState;

  bool _everLoaded = false; // first successful style load happened
  String _pendingSig = '';
  String _loadedSig = '';
  Timer? _watchdog;

  final _mapKey = GlobalKey();

  /// The map as it was before a change of its style.
  ui.Image? _shot;
  bool _scrimUp = true; // a cover pass is active (incl. the fade)
  bool _scrimSolid = true; // fully opaque; false → fading out
  String _scrimSig = ''; // style signature the scrim was armed for
  Timer? _scrimTimer;

  /// v5.4: camera-persist timers.
  Timer? _camSaveDebounce;
  Timer? _gpsSaveDebounce;
  bool _restoredCamera = false;
  LuxCam? _initCam;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NavNotifications.listen(
        action: _onNoteButton, pip: _onPip, window: _onNewWindow);
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    Journal.I.news.addListener(_tripNews);
    // v5.4 CRITICAL: the native map consumes initialCameraPosition on the
    // VERY FIRST frame — the restored camera must be read synchronously
    // here, before the first build (AppState.loaded is already true, that
    // is guaranteed by the splash gate in app_shell).
    try {
      final state = context.read<AppState>();
      final cam = state.lastCamera ?? state.lastGps;
      if (cam != null) {
        _initCam = cam;
        final me = state.lastGps ?? cam;
        lat = me.lat;
        lon = me.lon;
        zoom0 = cam.zoom.clamp(2.0, 19.0).toDouble();
        _restoredCamera = true;
      }
    } catch (_) {}
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  bool _hasRealFix = false;

  bool _locating = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    DLog.w('life', state.name);
    if (state != AppLifecycleState.resumed) _persistCameraNow();
    final awake = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    if (awake != _awake && mounted) {
      _awake = awake;
      _compassFor(context.read<AppState>());
    }
    // v5.8: on resume — re-check the auto-night (the sun does not wait).
    if (state == AppLifecycleState.resumed && mounted) {
      _checkAutoNight(context.read<AppState>());
      unawaited(CarLink.collect(context.read<AppState>()));
      Timer(const Duration(seconds: 2), () {
        if (mounted) unawaited(FlybyAlarm.plan(context.read<AppState>()));
      });
    }
  }

  /// Runs a camera animation and hides it from the user-gesture detector.
  Future<void> _moveProgrammatic(Future<void> Function() move) async {
    _cameraProgrammatic = true;
    try {
      await move();
    } finally {
      // Trailing onCameraMove events of the animation must not be mistaken
      // for the user dragging the map.
      await Future<void>.delayed(const Duration(milliseconds: 320));
      _cameraProgrammatic = false;
    }
  }

  Future<void> _locateMe() async {
    _navOverview = false;
    final st = context.read<AppState>();
    if (mounted) setState(() => _locating = true);
    if (!gpsReady) {
      gpsReady = await location.ensurePermission();
      if (!mounted) return;
      if (!gpsReady) {
        setState(() => _locating = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(S.of('enableGps')),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      location.listen(_take); // the stream may not be running pre-permission
    }
    if (!_hasRealFix) {
      // Fresh acquisition only — never the device-wide stale cache.
      final fix = await location.current();
      if (!mounted) return;
      if (fix != null) {
        setState(() {
          _hasRealFix = true;
          lat = fix.latitude;
          lon = fix.longitude;
        });
      }
    }
    if (!_hasRealFix) {
      // Nothing trustworthy — no random jumps, the spinner stops honestly.
      if (mounted) setState(() => _locating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(S.of('enableGps')),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (mounted) setState(() => followMe = true);
    if (navCam.live) {
      await navCam.follow(true);
      if (mounted) setState(() => _locating = false);
      return;
    }
    await _moveProgrammatic(
      () => st.navPhase == NavPhase.navigating
          ? engine.navFollow(lat, lon, heading)
          : engine.moveTo(ml.LatLng(lat, lon), zoom: 15.5),
    );
    if (mounted) setState(() => _locating = false);
  }

  Future<void> _boot() async {
    final state = context.read<AppState>();
    // v6.4: the recenter button SPINS while the GPS story resolves.
    if (mounted) setState(() => _locating = true);
    // v5.4: restore the last session FIRST — the map must open where the
    // user closed it. Preference order: saved camera → last GPS fix →
    // the whole world.
    final cam = state.lastCamera ?? state.lastGps;
    if (cam != null && !_restoredCamera) {
      setState(() {
        _initCam = cam;
        zoom0 = cam.zoom.clamp(2.0, 19.0).toDouble();
        _restoredCamera = true;
      });
    }
    gpsReady = await location.ensurePermission();
    if (mounted) setState(() {}); // native location puck once allowed
    final last = gpsReady ? await location.lastKnown() : null;
    if (last != null) {
      setState(() {
        lat = last.latitude;
        lon = last.longitude;
      });
      _hasRealFix = true;
      if (mounted) setState(() {});
    } else if (state.lastGps case final known?) {
      lat = known.lat;
      lon = known.lon;
    }
    location.listen(_take);
    Timer(const Duration(seconds: 20), () {
      if (mounted) unawaited(FlybyAlarm.plan(state));
      if (mounted && nav == null) unawaited(PlaceIndex.build());
    });
    Timer(const Duration(seconds: 20), () {
      if (mounted && !_hasRealFix && _locating) {
        setState(() => _locating = false);
      }
    });
    // v5.9: the phone compass — while NOT navigating the location arrow
    // follows the device heading so the user always sees which way they
    // face. Silent no-op on devices without a magnetometer.
    _listenCompass();
    voice = NavVoice();
    voice!.mode = state.voiceEngine;
    await voice!.init(state.locale);
    // v6.2: the sound toggle actually rules the speaker now.
    voice!.enabled = state.voiceOn;
    NavVoice.I = voice;
    // Home / work / favorites must appear on the map — and re-appear the
    // moment the user saves or removes one.
    _boundState = state;
    state.addListener(_syncFavorites);
    // v6.8: switching the interface language or the speaker (system ↔
    // downloaded offline voice) must reach the live engine, not wait for a
    // restart — that is how a phone without Google speech services keeps
    // talking after the user picks a voice in settings.
    state.addListener(_syncVoice);
    unawaited(CarLink.collect(state));
    _syncFavorites();
    _voiceSig = '${state.locale.languageCode}|${state.voiceEngine}';
    // v5.8: load the speed-camera cache and keep it fresh — the app gets
    // its documents dir injected first.
    try {
      final dir = await getApplicationDocumentsDirectory();
      CameraStore.documentsDir = dir.path;
    } catch (_) {}
    await cameras.load();
    await OfficialRadars.I.load();
    Timer(const Duration(seconds: 30), () => unawaited(OfficialRadars.I.refresh()));
    // v6.1: bound the photo disk cache (the place-card pipeline) once.
    // ignore: discarded_futures
    PhotoCache.I.prune();
    unawaited(PlaceStore.open());
    // v5.8: auto-night check right at boot + every 5 minutes.
    _checkAutoNight(state);
    _autoNightTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (mounted) _checkAutoNight(context.read<AppState>());
    });
    final link = await _links.start((l) => unawaited(_openLink(l)));
    if (link == null) {
      unawaited(_resumeTrip());
    } else {
      state.pendingTrip = null;
      unawaited(_openLink(link));
    }
    if (!gpsReady && mounted) {
      setState(() => _locating = false); // nothing to search without GPS
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(S.of('enableGps')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  bool _awake = true;

  /// The compass runs only while it is shown: not in the background and
  /// not under guidance, where the course of the GPS turns the arrow.
  void _compassFor(AppState st) {
    final guided = st.navPhase == NavPhase.navigating || st.navPhase == NavPhase.rerouting;
    final want = _awake && !guided;
    if (want == (_compassSub != null)) return;
    DLog.w('compass', want ? 'on' : 'off');
    if (want) {
      _listenCompass();
    } else {
      unawaited(_compassSub?.cancel());
      _compassSub = null;
      _lastAppliedHeading = null;
    }
  }

  // ── v5.9: the compass feed ─────────────────────────────────────────────
  void _listenCompass() {
    final events = FlutterCompass.events;
    if (events == null || _compassSub != null) return;
    _compassSub = events.listen((event) {
      final h = event.heading;
      if (h == null || h.isNaN || !mounted) return;
      final state = context.read<AppState>();
      state.deviceHeading = h;
      // During guidance the GPS course drives the arrow; the compass only
      // rules in the idle mode.
      final navActive =
          state.navPhase == NavPhase.navigating ||
          state.navPhase == NavPhase.rerouting;
      if (navActive) return;
      final prev = _lastAppliedHeading;
      var delta = (h - (prev ?? h + 999)).abs();
      if (delta > 180) delta = 360 - delta;
      if (delta < 1.2) return;
      _lastAppliedHeading = h;
      _syncPuck(state);
    });
  }

  String _puckSig = '-';

  /// Last time the phone moved at a car's pace.
  DateTime? _droveAt;

  bool _driving(AppState st) =>
      (st.mode == TravelMode.car &&
          (st.navPhase == NavPhase.navigating ||
              st.navPhase == NavPhase.rerouting)) ||
      (_droveAt != null &&
          DateTime.now().difference(_droveAt!).inMinutes < 3);

  String _carSig = '-';

  /// The parked car lies on the map until one drives again: then the
  /// marker of oneself is the car.
  void _syncCar(AppState st) {
    final car = st.car;
    final show = car != null && st.carApartOn && !_driving(st);
    final hd = st.spot?.heading ?? 0;
    final sig = show ? '${car.lat},${car.lon},$hd' : '';
    if (sig == _carSig) return;
    _carSig = sig;
    unawaited(engine.showCar(
        show ? (lat: car.lat, lon: car.lon, heading: hd) : null));
  }

  void _syncPuck(AppState state) {
    _syncCar(state);
    var kind = state.puckKind;
    final shown = gpsReady && _hasRealFix;
    final navActive =
        state.navPhase == NavPhase.navigating ||
        state.navPhase == NavPhase.rerouting;
    // The camera of guidance moves the marker itself.
    if (navCam.live) {
      _puckSig = '';
      return;
    }
    // Out of the parked car one is a dot again.
    if (state.car != null &&
        state.carApartOn &&
        !_driving(state) &&
        (kind == PuckKind.car || kind == PuckKind.arrow)) {
      kind = PuckKind.dot;
    }
    final dev = navActive ? null : state.deviceHeading;
    final dot = kind == PuckKind.dot;
    // A car or an arrow turns with the way it moves, not with the phone:
    // standing still it keeps its last course and a beam shows the phone.
    final still = !navActive && !dot && state.speedKmh < 5;
    final bearing = still
        ? _course
        : !navActive && !dot
            ? heading
            : dev ?? (dot && !navActive ? null : heading);
    final facing = still ? dev : null;
    final sig = shown ? '$kind|$lat,$lon,$bearing,$facing,$_accuracy' : '';
    if (sig == _puckSig) return;
    _puckSig = sig;
    engine.over.showMe(
      shown ? ml.LatLng(lat, lon) : null,
      marker: dot ? null : 'lux-puck-${kind.name}',
      bearing: bearing,
      facing: facing,
      accuracy: _accuracy,
    );
  }

  double _accuracy = 0;
  DateTime _gotAt = DateTime(2000);

  /// The last place known to a few metres.
  (double, double, DateTime)? _sharp;

  /// After the car was kept: until when its place follows the car to a stop.
  DateTime? _settleTill;
  bool _rolling = false;

  /// The arrival comes before the car stands; its place moves to the stop.
  void _settleCar(NavFix f) {
    final till = _settleTill;
    if (till == null) return;
    if (DateTime.now().isAfter(till)) {
      _settleTill = null;
      return;
    }
    if (f.accuracy > 25) return;
    // A stop is only a guess until the driver walks away from it: a red
    // light or a queue ends with the car moving on.
    if (f.speed >= 2.2) {
      _rolling = true;
      _stopAt = null;
    } else if (f.speed < 0.8 && _rolling) {
      _rolling = false;
      _stopAt = (f.lat, f.lon, _course);
    } else if (_stopAt case (final a, final o, final hd)?
        when distanceM(a, o, f.lat, f.lon) > 40) {
      _stopAt = null;
      _settleTill = null;
      _droveAt = null;
      final st = context.read<AppState>();
      if (st.car == null) return;
      DLog.w('car', 'walked off, place moved');
      unawaited(parkHere(st, (lat: a, lon: o, rough: false), heading: hd));
    }
  }

  /// Where the car last came to rest since it was kept, and its course.
  (double, double, double)? _stopAt;

  /// Under the ground only guesses come in, so the last good place counts:
  /// that is the way in.
  CarHere? _carHere() {
    final now = DateTime.now();
    if (_accuracy <= 40 && now.difference(_gotAt).inSeconds < 25) {
      return (lat: lat, lon: lon, rough: false);
    }
    if (_sharp case (final a, final o, final at)?
        when now.difference(at).inMinutes < 20) {
      return (lat: a, lon: o, rough: true);
    }
    return _hasRealFix ? (lat: lat, lon: lon, rough: true) : null;
  }

  Future<void> _openCar() => showCarSheet(context, here: _carHere, onRoute: _walkToCar);

  Future<void> _walkToCar(LuxPlace car) async {
    await context.read<AppState>().setMode(TravelMode.foot);
    if (mounted) await routeTo(car);
  }

  /// Keeps the place of the car after a drive, with a way to add the floor.
  void _keepCar({bool tell = false}) {
    final at = _carHere();
    if (at == null) return;
    unawaited(parkHere(context.read<AppState>(), at, heading: _course));
    _droveAt = null;
    _settleTill = DateTime.now().add(const Duration(minutes: 10));
    _stopAt = null;
    _rolling = true;
    if (!tell) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(pt('carKept')),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 7),
        action: SnackBarAction(label: pt('carAdd'), onPressed: _openCar),
      ));
  }

  /// A first visit, told once after the trip is placed.
  void _tripNews() {
    final v = Journal.I.news.value;
    if (v == null || !mounted) return;
    Journal.I.news.value = null;
    final p = v.split('|');
    if (p.length < 2) return;
    final cc = p[1];
    final text = p[0] == 'country'
        ? pt('newCountry', {'f': JournalStats.flag(cc), 'n': Journal.I.names[cc] ?? cc})
        : pt('newTown', {'n': p.last});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(label: pt('myTrips'), onPressed: () => openTrips(context)),
      ));
  }

  bool _farFromCamera(double la, double lo) {
    final c = engine.cameraPosition?.target;
    if (c == null) return false;
    final st = context.read<AppState>();
    if (st.navPhase != NavPhase.idle || st.destination != null) return false;
    return distanceM(la, lo, c.latitude, c.longitude) > 30000;
  }

  void _take(NavFix f) {
    if (!mounted) return;
    final la = f.lat, lo = f.lon;
    final firstFix = !_didInitialCenter;
    _settleCar(f);
    void put() {
      lat = la;
      lon = lo;
      _hasRealFix = true;
      _locating = false;
      _accuracy = f.accuracy;
      _gotAt = DateTime.now();
      if (f.accuracy <= 30) _sharp = (la, lo, _gotAt);
      // Without a usable course the marker keeps its last bearing.
      heading = f.heading ?? heading;
      if (f.speed >= 1.4 && f.heading != null) _course = f.heading!;
      if (f.speed >= 4.2) _droveAt = _gotAt;
    }

    final state = context.read<AppState>();
    _gpsSaveDebounce ??= Timer(const Duration(seconds: 5), () {
      _gpsSaveDebounce = null;
      if (mounted) context.read<AppState>().saveGpsFix(la, lo);
    });
    if (transitRide != null) {
      put();
      _rideFix(f, state);
      return;
    }
    if (nav != null) {
      put();
      _guide(f, state);
      return;
    }
    // A phone that lies still changes nothing on the screen.
    if (!_hasRealFix || _locating || la != lat || lo != lon ||
        (f.speed * 3.6 - state.speedKmh).abs() > 0.5) {
      setState(put);
    } else {
      put();
    }
    state.speedKmh = f.speed * 3.6;
    _syncPuck(state);
    if (firstFix && _restoredCamera && _farFromCamera(la, lo)) {
      DLog.w('gps', 'first fix far from the saved view, centre once');
      _didInitialCenter = true;
      setState(() => followMe = true);
      _moveProgrammatic(() => engine.moveTo(ml.LatLng(la, lo)));
    } else if (firstFix && !_restoredCamera) {
      // v5.1/v5.4: center ONCE on the first fix — and ONLY when there was
      // no restored camera (a restored session NEVER yanks the camera:
      // the app must reopen exactly where the user left it).
      _didInitialCenter = true;
      setState(() => followMe = true);
      _checkAutoNight(state);
      _moveProgrammatic(
          () => engine.moveTo(ml.LatLng(la, lo), zoom: zoom0 < 5 ? 15 : null));
    }
  }

  // ── v5.4: camera persistence ─────────────────────────────────────────
  ml.CameraPosition? _goodCam;
  double? _wxLat, _wxLon;

  bool get _mapOnScreen =>
      !_scrimUp &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  DateTime _labelsAt = DateTime(0);

  void _onCameraIdlePersist() {
    if (navCam.following) {
      // The follow camera settles on every frame; only names need a refresh,
      // and only while the car stands.
      final now = DateTime.now();
      if ((nav?.speed ?? 0) < 1 && now.difference(_labelsAt).inSeconds > 12) {
        _labelsAt = now;
        engine.onCameraIdle();
      }
      return;
    }
    _camReport();
    engine.onCameraIdle();
    if (!_mapOnScreen) return;
    _goodCam = engine.cameraPosition ?? _goodCam;
    final target = _goodCam?.target;
    if (target != null &&
        (_wxLat == null ||
            WeatherService.cell(target.latitude, target.longitude) !=
                WeatherService.cell(_wxLat!, _wxLon!))) {
      setState(() {
        _wxLat = target.latitude;
        _wxLon = target.longitude;
      });
    }
    // Called on every camera idle (pan/zoom/rotate settled). Debounced to
    // one prefs write per 1.5 s of stillness.
    _camSaveDebounce?.cancel();
    _camSaveDebounce = Timer(
      const Duration(milliseconds: 1500),
      _persistCameraNow,
    );
  }

  void _persistCameraNow() {
    _camSaveDebounce?.cancel();
    _camSaveDebounce = null;
    final pos = engine.cameraPosition;
    if (pos == null) return;
    if (!mounted) return;
    context.read<AppState>().saveCamera(
      LuxCam(
        lat: pos.target.latitude,
        lon: pos.target.longitude,
        zoom: pos.zoom,
        bearing: pos.bearing,
        tilt: pos.tilt,
      ),
    );
  }

  // ── Home / work / favorites on the map ────────────────────────────────
  // Cheap enough to run on EVERY AppState notification (navigation fires
  // them every second): a signature check turns it into a no-op unless the
  // saved places actually changed.
  String _favSig = '';

  void _syncFavorites() {
    if (_boundState case final st?) Desk.sync(st);
    final state = _boundState;
    if (state == null) return;
    final h = state.home, w = state.work;
    final places = [
      if (h != null) h.copyWith(kind: 'home'),
      if (w != null) w.copyWith(kind: 'work'),
      ...state.favorites,
      if (!state.carApartOn) ?state.car,
    ];
    final sig = places
        .map((p) => '${p.kind},${p.lat},${p.lon},${p.name},${p.icon},${p.colorIdx}')
        .join('|');
    if (sig == _favSig) return;
    _favSig = sig;
    if (h != null || w != null) {
      DLog.w('fav', 'home=${h == null ? '-' : '${h.lat},${h.lon} "${h.name}"'} '
          'work=${w == null ? '-' : '${w.lat},${w.lon} "${w.name}"'}');
    }
    engine.setFavorites(places);
  }

  /// v6.8: the language / speaker choice must reach the live voice without a
  /// restart — a microG phone has no system engine to fall back on, so the
  /// moment the user downloads a voice it has to start talking.
  String _voiceSig = '';

  void _syncVoice() {
    final state = _boundState;
    final v = voice;
    if (state == null || v == null) return;
    final sig = '${state.locale.languageCode}|${state.voiceEngine}';
    if (sig == _voiceSig) return;
    _voiceSig = sig;
    v
      ..setLocale(state.locale)
      ..mode = state.voiceEngine;
    // ignore: discarded_futures
    v.pickVoice();
  }

  /// Only the last request may show its answer.
  int _routeToken = 0;

  DateTime _closingAt = DateTime(2000);
  bool? _shutThen;
  bool _shutTold = false;

  /// The start picked on the map while the end is still open.
  LuxPlace? _from;

  static bool _isDarkStyle(MapStyle s) => mapStyleInfo(s).dark;

  void _checkAutoNight(AppState state) {
    if (!state.autoNightOn || lat == _noLat && lon == _noLon) {
      // No GPS yet (or a fresh install) — do not fight the
      // user's theme with a made-up position.
      return;
    }
    if (state.mapStyle == MapStyle.satellite) {
      state.setNightShade(false);
      return;
    }
    // v6.7: only LIGHT themes get the shade, and only for the duration of
    // the night — the saved choice stays exactly where the user left it.
    state.setNightShade(
      isNightNow(lat, lon) && !_isDarkStyle(state.mapStyle),
    );
  }

  Timer? _rideTick;

  bool _walkBusy = false;

  bool _replanning = false;

  /// The vehicle is gone: the next connection from here.
  DateTime _liveAt = DateTime(2000);
  String _lateTold = '';

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
      ));
  }

  /// Shown in the small picture-in-picture window.
  bool _pip = false;

  void _onPip(bool on) {
    if (!mounted) return;
    DLog.w('life', 'pip=$on');
    if (on) Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() {
      _pip = on;
      if (on) {
        _navOverview = false;
        followMe = true;
      }
    });
    if (on && navCam.live) unawaited(navCam.follow(true));
  }

  void _onNoteButton(String what) {
    if (!mounted) return;
    if (what == 'sound') {
      _toggleSound();
      _notifThrottle?.cancel();
      transitRide != null
          ? _showRide()
          : _updateCarNotification(context.read<AppState>());
    } else {
      unawaited(_stopNavigation());
    }
  }

  void _onNewWindow() {
    DLog.w('life', 'new window, guidance=${nav != null}');
  }

  /// Back on the map closes what is open and then steps aside.
  void _onBack() {
    final state = context.read<AppState>();
    final guiding = state.navPhase == NavPhase.navigating ||
        state.navPhase == NavPhase.rerouting;
    if (_ruler != null) {
      _setRuler(null);
    } else if (_found != null) {
      _closeFound();
    } else if (!guiding && _from != null) {
      setState(() => _from = null);
    } else if (!guiding &&
        (state.navPhase != NavPhase.idle || state.destination != null)) {
      _closeRoute();
    } else {
      unawaited(NavNotifications.leaveApp());
    }
  }

  bool? _layerWas;

  ({Offset at, ml.LatLng ll, Future<StreetItem?> found})? _aim;

  Future<Uint8List>? _pegPng;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.effectiveTheme;
    final streetSig = '${state.streetLayer}|${state.streetSource}';
    if (_appliedStreet != streetSig) {
      _appliedStreet = streetSig;
      // ignore: unawaited_futures
      engine.setStreetLayer(state.streetLayer);
    }
    final covered = state.navPhase != NavPhase.idle;
    final extras = '${state.linesOn}|${state.airOn}|${state.fireOn}|'
        '${state.trafficOn}|${state.streetOn}|${state.chipsOn}|'
        '${state.sightsOn}|$covered';
    if (_appliedExtras != extras) {
      _appliedExtras = extras;
      unawaited(engine.extras.set(
        chips: state.chipsOn,
        sights: state.sightsOn,
        lines: state.linesOn,
        air: state.airOn,
        fire: state.fireOn,
        traffic: state.trafficOn,
        street: state.streetOn,
        hidden: covered,
      ));
    }
    _compassFor(state);
    final sunOn = state.city3d && state.shownBuildings == BuildingsMode.threeD;
    if (sunOn != _appliedSun ||
        (sunOn && DateTime.now().difference(_lightAt).inMinutes >= 5)) {
      _appliedSun = sunOn;
      _lightAt = DateTime.now();
      engine.applySun(sunOn, lat, lon);
    }
    engine.over.solid = sunOn;
    final turn = nav?.next;
    final turnAt = state.city3d && turn != null && !turn.arrive && turn.s > 25 ? turn.s : -1.0;
    if (turnAt != _turnAt) {
      _turnAt = turnAt;
      unawaited(engine.showTurn(
          turnAt < 0 ? const [] : nav!.track.slice(turnAt - 30, turnAt + 18)));
    }
    if (_appliedSmall != state.smallIcons) {
      _appliedSmall = state.smallIcons;
      unawaited(engine.applySmall(state.smallIcons));
    }
    if (_appliedBld != state.shownBuildings) {
      _appliedBld = state.shownBuildings;
      // ignore: unawaited_futures
      engine.applyBuildingsMode(state.shownBuildings);
    }
    final styleSig = _styleSig(state);
    _ensureWatchdog(styleSig);
    _syncPuck(state);
    final waiting = _loadedSig != styleSig;
    // v6.5: a style change (theme switch) swaps the
    // native document — arm the cover for that swap. The reveal happens
    // in onStyleLoadedCallback. First build: the field defaults already
    // cover the map.
    if (_scrimSig != styleSig) {
      _scrimSig = styleSig;
      if (_everLoaded) {
        _coverMap();
      }
    }
    final bottomInset = MediaQuery.of(context).padding.bottom;
    // v5.9: the guidance surfaces (car + transit) are the new full-width
    // bottom sheets; the top becomes the compact nav strip.
    final navSheet =
        state.navPhase == NavPhase.navigating ||
        state.navPhase == NavPhase.rerouting;
    // v5.4: the right button cluster sits above the panel when one is up.
    final panelUp =
        state.navPhase != NavPhase.idle || state.destination != null;
    final measuring = _ruler != null && !panelUp;
    final clusterBottom =
        (panelUp ? _panelBottom(state) : measuring ? 116.0 : 18.0) + bottomInset;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) _onBack();
      },
      child: Scaffold(
      resizeToAvoidBottomInset: false,
      body: BackdropGroup(
        child: Stack(
        children: [
          Listener(
            onPointerDown: (_) {
              _didInitialCenter = true;
              engine.placeNames.cancel();
              engine.over.skipGrow();
            },
            child: RepaintBoundary(
              key: _mapKey,
              child: ml.MapLibreMap(
            styleString: engine.styleJson(state),
            initialCameraPosition:
                ml.CameraPosition(
                  target: ml.LatLng(_initCam?.lat ?? lat, _initCam?.lon ?? lon),
                  zoom: zoom0,
                ),
            onMapCreated: (c) {
              engine.attach(c);
              setState(() {});
            },
            onStyleLoadedCallback: () async {
              // The document is in; what follows is only decoration.
              _watchdog?.cancel();
              try {
                await engine.onStyleLoaded(state);
                await _restoreOverlays(state);
                _syncFavorites();
                _puckSig = '-';
                _syncPuck(state);
                await navCam.style();
                if (navCam.live && followMe && !navCam.following) {
                  await navCam.follow(true);
                }
              } catch (_) {}
              _markLoaded(styleSig);
            },
            minMaxZoomPreference:
                const ml.MinMaxZoomPreference(null, kClosest),
            onMapClick: _onMapTap,
            onMapLongClick: _onMapLongPress,
            // v5.4: remember the camera the moment the map settles — the
            // next launch opens exactly here.
            onCameraIdle: _onCameraIdlePersist,
            onCameraMove: (pos) {
              if (navCam.following) {
                if ((_bearing.value - pos.bearing).abs() > 1.2) {
                  _bearing.value = pos.bearing;
                }
                return;
              }
              _camTrack(pos);
              engine.onCameraMove();
              // v5.1: ANY camera movement that we did not start ourselves
              // is the user's finger — unpin the "follow me" state so the
              // recenter button honestly reflects reality.
              if (!_cameraProgrammatic &&
                  followMe &&
                  mounted &&
                  !(nav != null && waiting)) {
                setState(() => followMe = false);
              }
              if ((_bearing.value - pos.bearing).abs() > 1.2) {
                _bearing.value = pos.bearing;
              }
              if ((_pitch.value - pos.tilt).abs() > 1) _pitch.value = pos.tilt;
              if (pos.tilt < 5 && state.viewTilted) state.setViewTilted(false);
            },
          ),
          ),
          ),
          if (engine.view case final view?)
            Positioned.fill(child: OverMapLayer(map: view, over: engine.over)),

          if (_scrimUp)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _scrimSolid ? 1 : 0,
                  duration: const Duration(milliseconds: 340),
                  curve: Curves.easeOut,
                  child: _shot == null
                      ? ColoredBox(color: _scrimColor(state))
                      : RawImage(image: _shot, fit: BoxFit.fill),
                ),
              ),
            ),

          // First-launch boot screen while the hosted style loads.
          if (!_everLoaded && waiting)
            Positioned.fill(child: _MapBoot(theme: t)),

          // Subsequent style switches.
          if (waiting && _everLoaded && _shot == null)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Center(
                  child: _StatusChip(
                    icon: const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    label: S.of('mapUpdating'),
                  ),
                ),
              ),
            ),

          if (_pip)
            Positioned.fill(child: MiniNav(state: state))
          else ...[
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: navSheet && !state.isTransit
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ManeuverBanner(state: state),
                        _closingNote(state),
                        const SizedBox(height: 10),
                        CameraCard(state: state),
                        DetourCard(
                          state: state,
                          onTake: () => unawaited(_takeDetour()),
                          onStay: () => _dropDetour(const Duration(minutes: 15)),
                        ),
                        RoadCard(state: state),
                        SunCard(
                          state: state,
                          onHush: () {
                            _sunHushed = state.sunAlert?.to ?? -1;
                            setState(() => state.sunAlert = null);
                          },
                        ),
                      ],
                    )
                  : navSheet
                  ? GestureDetector(
                      onTap: () =>
                          openLuxPage(context, const TransitStepsPage()),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          RideBanner(state: state),
                          _closingNote(state),
                        ],
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(child: _SearchPill(
                              onTap: _openSearch,
                              text: _found?.heading,
                              onClear: _closeFound,
                            )),
                            const SizedBox(width: 8),
                            RoundFab(
                              icon: Symbols.tune_rounded,
                              tooltip: S.of('settings'),
                              onTap: _openSettings,
                            ),
                          ],
                        ),
                        if (_from != null) ...[
                          const SizedBox(height: 10),
                          FromChip(
                            from: _from!,
                            onSearch: () => _goFrom(_from!),
                            onClear: () => setState(() => _from = null),
                          ),
                        ] else if (state.destination == null) ...[
                          const SizedBox(height: 10),
                          WeatherChip(
                            lat: _wxLat ?? _initCam?.lat ?? lat,
                            lon: _wxLon ?? _initCam?.lon ?? lon,
                            onSky: _openSky,
                          ),
                        ],
                      ],
                    ),
            ),
          ),

          // Right control cluster (bottom-right): layers + favorites +
          // planner, then compass + recenter. Hidden while a bottom panel
          // owns the screen (preview / navigation) except the compass and
          // recenter, which stay useful there.
          Positioned(
            right: 12,
            bottom: clusterBottom,
            child: Column(
              children: [
                if (!panelUp && !measuring) ...[
                  PegmanButton(
                    active: state.streetLayer,
                    onTap: state.toggleStreetLayer,
                    onPick: _pickPegman,
                    onDrop: _dropPegman,
                    onRest: _aimPegman,
                  ),
                  const SizedBox(height: 10),
                  RoundFab(
                    icon: Symbols.layers_rounded,
                    tooltip: S.of('layers'),
                    onTap: _openLayers,
                  ),
                  const SizedBox(height: 10),
                  RoundFab(
                    icon: Symbols.star_rounded,
                    tooltip: S.of('favorites'),
                    onTap: _openSaved,
                  ),
                  const SizedBox(height: 10),
                  RoundFab(
                    icon: Symbols.route_rounded,
                    tooltip: S.of('planRoute'),
                    onTap: () => _openPlanner(),
                  ),
                  const SizedBox(height: 10),
                ],
                if (navSheet && !state.isTransit) ...[
                  RoundFab(
                    icon: Symbols.add_location_alt_rounded,
                    tooltip: pt('stopBy'),
                    onTap: _stopBy,
                  ),
                  const SizedBox(height: 10),
                ],
                ListenableBuilder(
                  listenable: Listenable.merge([_bearing, _pitch]),
                  builder: (_, _) {
                    final b = _bearing.value;
                    final level = b.abs() <= 2 && _pitch.value < 5;
                    return RoundFab(
                    icon: Symbols.explore_rounded,
                    tooltip: S.of('compass'),
                    active: b.abs() > 2,
                    onTap: () {
                      DLog.w('navcam', 'compass follow=${navCam.following} '
                          'north=$_northUp brg=${b.round()}');
                      if (!navCam.following) {
                        if (level) {
                          state.setViewTilted(true);
                          unawaited(navCam.tilt(state.city3d ? 60 : 50));
                        } else {
                          state.setViewTilted(false);
                          unawaited(navCam.level());
                        }
                        return;
                      }
                      _northUp = !_northUp;
                      unawaited(navCam.north(_northUp));
                    },
                    child: level && !navCam.following
                        ? Icon(Symbols.view_in_ar_rounded, size: 22, color: t.onBackground)
                        : Transform.rotate(
                            angle: -b * math.pi / 180,
                            child: Icon(
                              Symbols.explore_rounded,
                              size: 22,
                              color: b.abs() > 2 ? t.onPrimary : t.onBackground,
                            ),
                          ),
                  );
                  },
                ),
                const SizedBox(height: 10),
                RoundFab(
                  icon: followMe
                      ? Symbols.gps_fixed_rounded
                      : Symbols.gps_not_fixed_rounded,
                  tooltip: S.of('recenter'),
                  active: followMe && gpsReady,
                  busy: _locating,
                  onTap: _locateMe,
                ),
              ],
            ),
          ),

          if (_everLoaded &&
              state.navPhase == NavPhase.idle &&
              state.destination == null)
            Positioned(
              left: 12,
              bottom: clusterBottom,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CarButton(spot: state.spot, onTap: _openCar),
                  const SizedBox(height: 10),
                  _ScaleBar(engine: engine),
                ],
              ),
            ),

          if (measuring)
            Positioned(
              left: 10,
              right: 10,
              bottom: 10 + bottomInset,
              child: RulerCard(
                points: _ruler!,
                onUndo: () =>
                    _setRuler(_ruler!.sublist(0, _ruler!.length - 1)),
                onClose: () => _setRuler(null),
              ),
            ),

          if (_everLoaded && !panelUp && !measuring)
            Positioned(
              left: 72,
              right: 72,
              bottom: 14 + bottomInset,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (state.airOn || state.fireOn) ...[
                    MapLegend(air: state.airOn, fire: state.fireOn),
                    const SizedBox(height: 6),
                  ],
                  MapMark(
                    light: !state.renderedStyle.isDark,
                    onTap: () => openLuxPage(context, const DataPage()),
                  ),
                ],
              ),
            ),

          // THE bottom panel. Lifted above the system gesture/navigation
          // bar (v5): edge-to-edge means the Scaffold extends under it, so
          // the raw `bottom: 10` put the panels BELOW the nav bar.
          // v5.9: while GUIDANCE runs the panel is a REAL bottom sheet —
          // full width, attached to the very bottom edge, nothing floating.
          Positioned(
            left: navSheet ? 0 : 10,
            right: navSheet ? 0 : 10,
            bottom: navSheet ? 0 : 10 + bottomInset,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0, 0.14),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: _BottomPanel(
                key: ValueKey(
                  'panel-${navSheet ? 'nav' : state.navPhase.name}-${state.routeError ?? ''}-${state.isTransit}',
                ),
                state: state,
                canStart: _originIsDevice(state),
                onStart: _go,
                onToggleSound: _toggleSound,
                onStop: _stopNavigation,
                onRouteTo: routeTo,
                onPickAlt: _pickAlt,
                onTransitStart: _go,
                onTransitPick: _pickTransitPlan,
                onEdit: _editRoute,
                onSteps: _openSteps,
                onParking: _parkingAtEnd,
                onCar: _openCar,
                onWhenGo: !LiveTraffic.on || state.mode != TravelMode.car
                    ? null
                    : () => showWhenSheet(context, state.routeLine),
                onWhen: (w) async {
                  state.setTransitWhen(w);
                  await _rebuildForMode();
                },
                onSort: (by) async {
                  state.sortTransit(by);
                  await _pickTransitPlan(0);
                },
                onRideLeg: (i) => transitRide?.go(i),
                onOverview: _toggleOverview,
                overviewActive: _navOverview,
                onModeChanged: (m) async {
                  state.setMode(m);
                  await _rebuildForMode();
                },
                onClose: _closeRoute,
              ),
            ),
          ),

          if (!gpsReady && !navSheet)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: t.surface.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.outline),
                  ),
                  child: Row(
                    children: [
                      const Icon(Symbols.location_off_rounded, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          S.of('lookingForYou'),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          ],
          if (_found case final f?)
            Positioned.fill(
              child: Offstage(
                offstage: _foundAside,
                child: FoundSheet(
                key: ObjectKey(f),
                list: f,
                color: _foundColor,
                onClose: _closeFound,
                onShown: (l) => unawaited(engine.setFound(l, chip: _foundChip)),
                onOpen: _openFound,
                onRoute: (p) {
                  _closeFound();
                  routeTo(p);
                },
              ),
              ),
            ),
        ],
      ),
      ),
      ),
    );
  }

  /// Places of one kind from the search, on the map and in the sheet.
  FoundList? _found;
  String _foundChip = 'a-poi';
  Color _foundColor = const Color(0xFFFF8C95);

  /// The list steps aside while one of its places has its card open.
  bool _foundAside = false;

  static const _foundClass = {
    'charging': 'charging_station',
  };

  /// Places of a kind by the road: a stop to add while driving, a list before.
  Future<void> _alongOf(String kind) async {
    if (nav != null) return _stopBy(kind: kind);
    final st = context.read<AppState>();
    if (st.routeLine.length < 2) return;
    final got = await _along
        .find(kind, RouteTrack(st.routeLine), 0, st.mode, fuel: st.fuel)
        .catchError((Object _) => null);
    if (!mounted) return;
    if (got == null || got.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(S.of('noResults'))));
      return;
    }
    await _showFound(FoundList(kind, [for (final r in got) r.place],
        title: '${pt(kind)} · ${pt('wantAlong')}'));
  }

  Future<void> _showFound(FoundList f) async {
    final state = context.read<AppState>();
    final style = state.renderedStyle;
    final chip = chipNear(_foundClass[f.kind] ?? f.kind) ?? 'a-poi';
    final pal = CartoPalette.of(dark: style.isDark, plain: style.plain);
    final color = pal.chipText(chip);
    setState(() {
      _found = f;
      _foundAside = false;
      _foundChip = chip;
      _foundColor = Color(int.parse('FF${color.substring(1)}', radix: 16));
    });
    _didInitialCenter = true;
    await engine.setFound(f.places, chip: chip);
    if (!mounted) return;
    final me = state.lastGps;
    final h = MediaQuery.sizeOf(context).height;
    await _moveProgrammatic(() => engine.fitPoints([
          for (final p in f.places.take(f.title == null ? 6 : 4)) [p.lat, p.lon],
          if (me != null) [me.lat, me.lon],
        ], bottom: h * 0.5 + 24));
  }

  void _closeFound() {
    if (_found == null) return;
    setState(() => _found = null);
    unawaited(engine.clearFound());
  }

  Future<void> _openFound(LuxPlace p) async {
    setState(() => _foundAside = true);
    await _moveProgrammatic(
        () => engine.moveTo(ml.LatLng(p.lat, p.lon), zoom: 16.5));
    if (!mounted) return;
    await _openCard(p, chip: _foundChip);
    if (!mounted || _found == null) return;
    // Back to the list.
    if (context.read<AppState>().navPhase == NavPhase.idle &&
        context.read<AppState>().destination == null) {
      setState(() => _foundAside = false);
    } else {
      _closeFound();
    }
  }

  /// The visible camera, as the search anchor when there is no GPS fix.
  LuxCam? _viewCam() {
    final pos = engine.cameraPosition;
    if (pos == null) return null;
    return LuxCam(
      lat: pos.target.latitude,
      lon: pos.target.longitude,
      zoom: pos.zoom,
    );
  }

  double _panelBottom(AppState state) {
    if (state.navPhase == NavPhase.idle && state.destination == null) {
      return 20;
    }
    // v5.9: the nav SHEET is slim (~118 px collapsed) — the cluster sits
    // just above it instead of above the old half-screen card.
    final nav =
        state.navPhase == NavPhase.navigating ||
        state.navPhase == NavPhase.rerouting;
    return nav ? 140 : 210;
  }

  /// v6.7: search is a real full-screen page on the stack (not a sheet over
  /// the map); the picked place flies the camera and opens the place card.
  Future<void> _openSearch([String query = '']) async {
    PastTrip? trip;
    FoundList? found;
    String? along;
    final picked = await openPlaceSearch(context,
        camera: _viewCam(),
        query: query,
        onTrip: (t) => trip = t,
        onList: (l) => found = l,
        onAlong: nav != null
            ? (k) => along = k
            : (context.read<AppState>().routeLine.length > 1 ? (k) => along = k : null));
    if (!mounted) return;
    if (trip case final again?) return _repeatTrip(again);
    if (found case final f?) return _showFound(f);
    if (along case final k?) return _alongOf(k);
    if (picked == null) return;
    await _showPicked(picked);
  }

  final AppLinks _links = AppLinks();

  /// A place from another app: its card, or the route when it asked for one.
  Future<void> _openLink(String raw) async {
    if (raw == FlybyAlarm.link) {
      await openLuxPage<void>(context, OverheadPage(spots: _skySpots));
      return;
    }
    if (raw == CarLink.link) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      await CarLink.collect(context.read<AppState>());
      if (mounted) await _openCar();
      return;
    }
    if (Desk.read(raw) case (final to, final mode)?) {
      final st = context.read<AppState>();
      if (st.navPhase == NavPhase.navigating ||
          st.navPhase == NavPhase.rerouting) {
        return;
      }
      Navigator.of(context).popUntil((r) => r.isFirst);
      await st.setMode(mode);
      for (var i = 0; i < 20 && !_hasRealFix && mounted; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      if (mounted) await routeTo(to);
      return;
    }
    final p = await AppLinks.resolve(raw);
    if (p == null || !mounted) return;
    DLog.w('link', 'point=${p.hasPoint} navigate=${p.navigate}');
    final phase = context.read<AppState>().navPhase;
    if (phase == NavPhase.navigating || phase == NavPhase.rerouting) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    if (!p.hasPoint) return _openSearch(p.text);
    var place = LuxPlace(
      name: p.text.isEmpty ? S.of('droppedPin') : p.text,
      subtitle: '${p.lat!.toStringAsFixed(5)}, ${p.lon!.toStringAsFixed(5)}',
      lat: p.lat!,
      lon: p.lon!,
    );
    if (p.text.isEmpty) {
      try {
        place = await geocoding.reverse(p.lat!, p.lon!);
      } catch (_) {}
      if (!mounted) return;
    }
    return p.navigate ? routeTo(place) : _showPicked(place);
  }

  Future<void> _openSaved() async {
    final pick = await showSavedSheet(context);
    if (pick == null || !mounted) return;
    await _useSaved(pick);
  }

  Future<void> _useSaved(SavedPick pick) async {
    _didInitialCenter = true;
    if (pick.action == SavedAction.route) {
      await routeFromTo(null, pick.place);
      return;
    }
    await _moveProgrammatic(
      () =>
          engine.moveTo(ml.LatLng(pick.place.lat, pick.place.lon), zoom: 15.8),
    );
    if (!mounted) return;
    await _openCard(
      pick.place,
    );
  }

  Future<void> _openLayers() async {
    final c = _viewCam();
    final pick = await showLayersSheet(context,
        lat: c?.lat ?? lat, lon: c?.lon ?? lon);
    if (!mounted) return;
    switch (pick) {
      case LayerPick.sky:
        await _openSky();
      case LayerPick.earth:
        await _openEarth();
      case null:
    }
  }

  Future<void> _openSettings() async {
    await openSettings(
      context,
      SettingsLinks(
        place: (p) => unawaited(_useSaved(p)),
        car: () => unawaited(_openCar()),
        sky: () => unawaited(_openSky()),
        earth: () => unawaited(_openEarth()),
        overhead: () => unawaited(openLuxPage<void>(context, OverheadPage(spots: _skySpots))),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Journal.I.news.removeListener(_tripNews);
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _bearing.dispose();
    _pitch.dispose();
    _compassSub?.cancel();
    _boundState?.removeListener(_syncFavorites);
    _boundState?.removeListener(_syncVoice);
    _followDebounce?.cancel();
    _camSaveDebounce?.cancel();
    _gpsSaveDebounce?.cancel();
    _watchdog?.cancel();
    _scrimTimer?.cancel();
    _shot?.dispose();
    _notifThrottle?.cancel();
    _autoNightTimer?.cancel();
    _blind?.cancel();
    transitRide?.dispose();
    navCam.dispose();
    engine.disposeEngine();
    location.dispose();
    super.dispose();
  }

  /// setState for the parts of this class kept in other files.
  void _update(VoidCallback change) => setState(change);
}
