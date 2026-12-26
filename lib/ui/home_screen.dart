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
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter/services.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../core/app_links.dart';
import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/geo_math.dart';
import '../core/lux_theme.dart';
import '../core/strings.dart';
import '../core/suncalc.dart';
import '../map/location_stream.dart';
import '../map/map_catalog.dart';
import '../map/map_engine.dart';
import '../map/nav_cam.dart';
import '../map/zoom_fling.dart';
import '../route/maneuver_text.dart';
import '../route/nav_phrases.dart';
import '../route/route_track.dart';
import 'nav_hud.dart';
import '../places/geocoding.dart';
import '../places/photo_cache.dart';
import '../places/place_store.dart';
import '../places/pin_names.dart';
import '../places/place_hours.dart';
import '../places/place_text.dart';
import '../places/street_cover.dart';
import '../places/street_photos.dart';
import '../route/incidents.dart';
import '../route/nav_notifications.dart';
import '../route/nav_session.dart';
import '../route/overpass.dart';
import '../route/route_service.dart';
import '../route/speed_cameras.dart';
import '../route/speed_limits.dart';
import '../route/transit_model.dart';
import '../route/transit_service.dart';
import '../route/transit_session.dart';
import '../route/voice.dart';
import 'go_buttons.dart';
import 'layers_sheet.dart';
import 'page_parts.dart';
import 'pegman.dart';
import 'place_editor.dart';
import 'place_parts.dart';
import 'place_sheet.dart';
import 'ride_hud.dart';
import 'route_panel.dart';
import 'route_planner_sheet.dart';
import 'route_steps_page.dart';
import 'saved_sheet.dart';
import 'search_page.dart';
import 'settings_sheet.dart';
import 'street_view.dart';
import 'transit_page.dart';
import 'weather_chip.dart';
import 'widgets.dart';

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
  CamWatch? _camWatch;
  bool _camsLoading = false;
  String _camsShown = '';

  late final NavCam navCam = NavCam(onReleased: () {
    if (mounted && followMe) setState(() => followMe = false);
  });

  /// Full routes behind the variant chips, so guidance starts on the one
  /// that was picked.
  List<LuxRoute> _variants = const [];
  DateTime _variantsAt = DateTime(0);

  NavFix? _lastFix;
  bool _rerouting = false;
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
  String _appliedStreet = '';

  StreamSubscription<CompassEvent>? _compassSub;
  double? _lastAppliedHeading;

  bool gpsReady = false;
  // v5.4: the REAL default is set in _boot from the persisted camera/GPS —
  // Paris is only the fresh-install fallback, never the every-start one.
  double lat = 48.8566, lon = 2.3522;
  double zoom0 = 12.5;
  double heading = 0;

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
  late final ZoomFling _fling =
      ZoomFling(onCam: engine.onMomentum, onTouch: engine.placeNames.cancel);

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
    final fs = _camFrames;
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

  // ── Style loading state machine ───────────────────────────────────
  // The style is a hosted document; if it does not finish loading (network
  // outage, provider hiccup) the user must never stare at a dead map.
  // Pre-flight probe → watchdog → simplified raster mode → explicit error
  // card with retry — and AUTO-RECOVERY when the network comes back.
  bool _useFallback = false; // simplified raster basemap after failures
  bool _fatal = false; // primary AND fallback both failed to load
  bool _everLoaded = false; // first successful style load happened
  String _pendingSig = '';
  String _loadedSig = '';
  Timer? _watchdog;
  Timer? _autoRecover;

  bool _scrimUp = true; // a cover pass is active (incl. the fade)
  bool _scrimSolid = true; // fully opaque; false → fading out
  String _scrimSig = ''; // style signature the scrim was armed for
  Timer? _scrimTimer;

  void _ensureWatchdog(String sig, {required bool fallback}) {
    if (_pendingSig == sig) return;
    _pendingSig = sig;
    _watchdog?.cancel();
    // Fallback mode is an inline raster doc — it needs no network to parse,
    // so an 8 s window is generous. Hosted vector styles get 12 s.
    _watchdog = Timer(
      Duration(seconds: fallback ? 8 : 12),
      () => _onStyleTimeout(sig),
    );
  }

  void _onStyleTimeout(String sig) {
    if (!mounted || _loadedSig == sig || _pendingSig != sig) return;
    final hidden = WidgetsBinding.instance.lifecycleState !=
            AppLifecycleState.resumed ||
        !(ModalRoute.of(context)?.isCurrent ?? true);
    if (hidden) {
      DLog.w('style', 'timeout while hidden, re-arm');
      _pendingSig = '';
      _ensureWatchdog(sig, fallback: _useFallback);
      return;
    }
    final state = context.read<AppState>();
    DLog.w('style', 'timeout fallback=$_useFallback fatal=$_fatal');
    if (!_useFallback && !_fatal) {
      _startAutoRecover();
      setState(() {
        _useFallback = true;
        _pendingSig = ''; // re-armed with the fallback signature in build
      });
      engine.prepareLayers(state, fallback: true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(S.of('simpleModeOn')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else if (!_fatal) {
      setState(() => _fatal = true);
      _startAutoRecover();
    }
  }

  void _startAutoRecover() {
    _autoRecover?.cancel();
    _autoRecover = Timer.periodic(const Duration(seconds: 20), (_) async {
      if (!mounted) return;
      if (!_fatal && !_useFallback) {
        _autoRecover?.cancel();
        _autoRecover = null;
        return;
      }
      final state = context.read<AppState>();
      if (await engine.probePrimary(state)) {
        if (!mounted) return;
        DLog.w('style', 'network back, leaving simple mode');
        setState(() {
          _fatal = false;
          _useFallback = false;
          _loadedSig = '';
          _pendingSig = ''; // re-armed in build
        });
        _autoRecover?.cancel();
        _autoRecover = null;
        await engine.prepareLayers(state, fallback: false);
      }
    });
  }

  Timer? _scrimGuard;
  DateTime? _scrimSince;
  int _guardRevives = 0;
  bool _guardBusy = false;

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
    if (!_useFallback) {
      _autoRecover?.cancel();
      _autoRecover = null;
    }
    _revealMap();
    if (!mounted) return;
    setState(() => _everLoaded = true);
  }

  /// v6.5: (re)arm the opaque cover — map creation, wake rebuild, theme
  /// switch, watchdog fallback. Cheap: one DecoratedBox.
  void _coverMap() {
    DLog.w('cover', 'up for style swap');
    _scrimTimer?.cancel();
    _scrimTimer = null;
    if (!mounted) return;
    if (_scrimUp && _scrimSolid) return; // already covering
    setState(() {
      _scrimUp = true;
      _scrimSolid = true;
    });
  }

  /// v6.5: the reveal — a short hold (first tiles land), then a 340 ms
  /// fade to transparent, then the scrim unmounts completely.
  void _revealMap() {
    if (!mounted || !_scrimUp) return;
    _scrimTimer?.cancel();
    _scrimTimer = Timer(Duration(milliseconds: _wakeShot ? 650 : 160), () {
      if (!mounted) return;
      setState(() => _scrimSolid = false);
      _scrimTimer = Timer(const Duration(milliseconds: 380), () {
        if (!mounted) return;
        setState(() {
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

  Future<void> _retryMap() async {
    final state = context.read<AppState>();
    _autoRecover?.cancel();
    _autoRecover = null;
    setState(() {
      _fatal = false;
      _useFallback = false;
      _loadedSig = '';
      _pendingSig = ''; // re-armed in build
    });
    await engine.prepareLayers(state, fallback: false);
  }

  Future<void> _forceSimpleMode() async {
    final state = context.read<AppState>();
    _autoRecover?.cancel();
    _autoRecover = null;
    setState(() {
      _fatal = false;
      _useFallback = true;
      _loadedSig = '';
      _pendingSig = '';
    });
    await engine.prepareLayers(state, fallback: true);
  }

  /// v5.4: camera-persist timers.
  Timer? _camSaveDebounce;
  Timer? _shotTimer;
  final _mapKey = GlobalKey();
  ui.Image? _shot;
  Uint8List? _shotSig;
  bool _wakeShot = false;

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
      setState(() {
        _scrimUp = true;
        _scrimSolid = true;
        _wakeShot = true;
      });
    }
    final until = DateTime.now().add(const Duration(milliseconds: 2600));
    final began = DateTime.now();
    var alive = false;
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
      if (alive && DateTime.now().difference(began).inMilliseconds > 450) break;
    }
    if (!mounted) return;
    if (!alive && !_lively(await _mapSig())) {
      DLog.w('wake', 'map not alive, revive');
      _reviveMapAfterWake();
      return;
    }
    DLog.w('wake', 'check alive=$alive covered=$covered '
        '${DateTime.now().difference(began).inMilliseconds}ms');
    if (covered && _scrimUp) _dropCover();
  }

  /// A touch must act on the live map at once, not on its picture.
  void _touchCover() {
    if (!_scrimUp || !_wakeShot || !_everLoaded) return;
    DLog.w('wake', 'touched, cover off');
    _scrimTimer?.cancel();
    setState(() {
      _scrimUp = false;
      _scrimSolid = false;
      _wakeShot = false;
    });
  }

  void _dropCover() {
    _scrimTimer?.cancel();
    setState(() => _scrimSolid = false);
    _scrimTimer = Timer(const Duration(milliseconds: 380), () {
      if (!mounted) return;
      setState(() {
        _scrimUp = false;
        _wakeShot = false;
      });
    });
  }

  Future<Uint8List?> _mapSig() async {
    final b = _mapKey.currentContext?.findRenderObject();
    if (b is! RenderRepaintBoundary) return null;
    try {
      final img = await b.toImage(pixelRatio: 0.05);
      final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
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

  Future<void> _grabShot() async {
    _shotTimer?.cancel();
    if (!mounted || _scrimUp) return;
    final b = _mapKey.currentContext?.findRenderObject();
    if (b is! RenderRepaintBoundary) return;
    try {
      final img = await b.toImage(pixelRatio: 1.8);
      final sig = await _mapSig();
      if (_wakeShot || !_lively(sig)) {
        img.dispose();
        return;
      }
      _shot?.dispose();
      _shot = img;
      _shotSig = sig;
    } catch (_) {}
  }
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
    _scrimGuard = Timer.periodic(
        const Duration(seconds: 1), (_) => _guardTick());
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

  bool _lifeWasPaused = false;

  /// v6.1: bumped on every wake rebuild — changes the MapLibreMap [key],
  /// which forces Flutter to create a brand-new native platform view.
  int _mapRev = 0;

  /// v6.1: the live camera captured at the moment of the wake rebuild —
  /// used as the initialCameraPosition of the fresh view (with bearing +
  /// tilt, unlike the boot camera which only restores target + zoom).
  ml.CameraPosition? _wakeCam;

  bool _hasRealFix = false;

  bool _locating = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    DLog.w('life', '${state.name} cover=$_scrimUp shot=${_shot != null}');
    if (state == AppLifecycleState.inactive) _grabShot();
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _persistCameraNow();
      if (state == AppLifecycleState.paused) {
        _lifeWasPaused = true;
        if (_shot != null && _shotSig != null && !_scrimUp) {
          _scrimTimer?.cancel();
          setState(() {
            _scrimUp = true;
            _scrimSolid = true;
            _wakeShot = true;
          });
        }
      }
    }
    // v5.8: on resume — re-check the auto-night (the sun does not wait).
    if (state == AppLifecycleState.resumed && mounted) {
      _checkAutoNight(context.read<AppState>());
      if (_lifeWasPaused) {
        _lifeWasPaused = false;
        _checkMapAlive();
      }
    }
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
    setState(() {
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
    // fresh-install default (Paris).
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
    _syncFavorites();
    _voiceSig = '${state.locale.languageCode}|${state.voiceEngine}';
    // v5.8: load the speed-camera cache and keep it fresh — the app gets
    // its documents dir injected first.
    try {
      final dir = await getApplicationDocumentsDirectory();
      CameraStore.documentsDir = dir.path;
    } catch (_) {}
    await cameras.load();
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
    // v5 pre-flight: a dead or very slow network is detected in ≤6 s and the
    // basemap starts directly in simplified raster mode — no 12 s boot stare.
    if (!await engine.probePrimary(state) &&
        !await engine.probePrimary(state) &&
        mounted) {
      DLog.w('style', 'boot probe failed twice, simple mode');
      setState(() => _useFallback = true);
      _startAutoRecover();
      await engine.prepareLayers(state, fallback: true);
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

  // ── v5.9: the compass feed ─────────────────────────────────────────────
  void _listenCompass() {
    final events = FlutterCompass.events;
    if (events == null) return;
    _compassSub = events.listen((event) {
      final h = event.heading;
      if (h == null || h.isNaN || !mounted) return;
      final state = context.read<AppState>();
      state.deviceHeading = h;
      // During guidance the GPS course drives the arrow; the compass only
      // rules in the idle mode. And the classic dot has nothing to rotate.
      final navActive =
          state.navPhase == NavPhase.navigating ||
          state.navPhase == NavPhase.rerouting;
      if (navActive || state.puckKind == PuckKind.dot) return;
      final prev = _lastAppliedHeading;
      var delta = (h - (prev ?? h + 999)).abs();
      if (delta > 180) delta = 360 - delta;
      if (delta < 1.2) return;
      _lastAppliedHeading = h;
      _syncPuck(state);
    });
  }

  String _puckSig = '';

  void _syncPuck(AppState state) {
    final kind = state.puckKind;
    final custom =
        kind != PuckKind.dot && gpsReady && _hasRealFix && !navCam.live;
    final navActive =
        state.navPhase == NavPhase.navigating ||
        state.navPhase == NavPhase.rerouting;
    final dev = state.deviceHeading;
    final bearing = (custom && !navActive && dev != null) ? dev : heading;
    final sig = '$kind|$custom|$lat,$lon,$bearing';
    if (sig == _puckSig) return;
    _puckSig = sig;
    engine.setPuck(
      shown: custom,
      kind: kind,
      lat: lat,
      lon: lon,
      bearing: bearing,
    );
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
    void put() {
      lat = la;
      lon = lo;
      _hasRealFix = true;
      _locating = false;
      // Without a usable course the marker keeps its last bearing.
      heading = f.heading ?? heading;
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
    setState(put);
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
      _moveProgrammatic(() => engine.moveTo(ml.LatLng(la, lo)));
    }
  }

  // ── Guidance ─────────────────────────────────────────────────────────
  void _guide(NavFix f, AppState state) {
    final n = nav!;
    _lastFix = f;
    n.onLocation(f);
    if (nav != n) return;
    final off = n.offRoute;
    state.speedKmh = n.speed * 3.6;
    state.speedLimitKmh = off ? null : limits.at(n.s);
    _watchCams(n, state, off);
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
    );
    if (transitRide == null) {
      state.updateProgress(n.remainM, n.remainS, n.traveled);
      unawaited(engine.drawTraveled(state.traveledLine));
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
    final mode = n.mode;
    if (mode != TravelMode.car) {
      return (mode == TravelMode.bike ? 17.3 : 17.8, 45);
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
    if (near && !n.offRoute) return (math.max(z, 17.2), 42);
    return (z, 52);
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
    _shotTimer?.cancel();
    _shotTimer = Timer(const Duration(milliseconds: 1200), _grabShot);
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
    final state = _boundState;
    if (state == null) return;
    final h = state.home, w = state.work;
    final places = [
      if (h != null) h.copyWith(kind: 'home'),
      if (w != null) w.copyWith(kind: 'work'),
      ...state.favorites,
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

  // ── Routing ─────────────────────────────────────────────────────────────

  /// Only the last request may show its answer.
  int _routeToken = 0;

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

  DateTime _closingAt = DateTime(2000);
  bool? _shutThen;
  bool _shutTold = false;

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
    if (_from != null) setState(() => _from = null);
    state.setDestination(to);
    unawaited(_askHours(state, to));
    state.beginRouting(from: from, stops: stops);
    if (state.isTransit) return _planTransit(from, to, token);
    final fLat = from?.lat ?? lat;
    final fLon = from?.lon ?? lon;
    try {
      final list = await routes.fetchRoutes(
        mode: state.mode,
        fromLat: fLat,
        fromLon: fLon,
        toLat: to.lat,
        toLon: to.lon,
        via: stops,
        options: RouteOptions(
          avoidTolls: state.avoidTolls,
          avoidMotorways: state.avoidMotorways,
          avoidFerries: state.avoidFerries,
        ),
      );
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
            label: i == 0 ? 'fast' : (i == shortestIdx ? 'short' : null),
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
      await engine.drawRoute(r.line);
      await engine.drawTransit(null); // a road route replaces transit legs
      await _drawEnds(state);
      await engine.fitLine(r.line);
      await engine.clearSelection();
      _probeIncidents(r.line);
      // ignore: unawaited_futures
      state.addRecent(to);
      if (from != null) _keepTrip(state);
      unawaited(PinNames.resolve(state, geocoding));
      if (state.camWarnOn && state.mode == TravelMode.car) {
        unawaited(cameras.ensure(RouteTrack(r.line)));
      }
      if (r.offline) {
        _say(S.of('routeOffline'));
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
    await engine.drawRoute(a.line);
    await _drawEnds(state);
    await engine.fitLine(a.line);
    _probeIncidents(a.line);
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

  // ── From here, to there ───────────────────────────────────────────────

  /// The start picked on the map while the end is still open.
  LuxPlace? _from;

  Future<void> _goTo(LuxPlace to) {
    final from = _from;
    final same = from != null &&
        distanceM(from.lat, from.lon, to.lat, to.lon) < 20;
    return routeFromTo(same ? null : from, to);
  }

  /// Asks for the end at once; closing the search leaves the start waiting
  /// on the map for a tap.
  Future<void> _goFrom(LuxPlace from) async {
    setState(() => _from = from);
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
        await _startNavigation();
      }
    } catch (_) {}
  }

  static bool _isDarkStyle(MapStyle s) => mapStyleInfo(s).dark;

  void _checkAutoNight(AppState state) {
    if (!state.autoNightOn || lat == 48.8566 && lon == 2.3522) {
      // No GPS yet (or the fresh-install Paris default) — do not fight the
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

  // ── v5.7: PUBLIC TRANSPORT (Transitous) ──────────────────────────────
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

  // ── Public transport guidance ───────────────────────────────────────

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
    setState(() => followMe = true);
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

  Timer? _rideTick;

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

  bool _walkBusy = false;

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

  bool _replanning = false;

  /// The vehicle is gone: the next connection from here.
  DateTime _liveAt = DateTime(2000);
  String _lateTold = '';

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

  /// Guidance goes by the position of the device only.
  bool _canGuide(AppState st) =>
      _originIsDevice(st) && (!st.isTransit || isSoon(st.transitPlan));

  Future<void> _go() async {
    final st = context.read<AppState>();
    final gps = await location.ensurePermission();
    if (!mounted) return;
    if (!gps) return _say(S.of('enableGps'));
    if (!gpsReady) {
      setState(() => gpsReady = true);
      location.listen(_take);
    }
    if (!_hasRealFix) {
      _say(S.of('lookingForYou'));
      final fix = await location.current();
      if (!mounted || st.navPhase != NavPhase.preview) return;
      if (fix == null) return _say(S.of('enableGps'));
      setState(() {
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

  void _toggleSound() {
    final st = context.read<AppState>();
    final on = !st.voiceOn;
    unawaited(st.setVoice(on));
    voice?.enabled = on;
    if (!on) unawaited(voice?.hush());
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
      ));
  }

  RouteOptions _options(AppState st) => RouteOptions(
        avoidTolls: st.avoidTolls,
        avoidMotorways: st.avoidMotorways,
        avoidFerries: st.avoidFerries,
      );

  /// Guidance on the variant that is on screen.
  Future<void> _startNavigation() async {
    final state = context.read<AppState>();
    if (state.routeLine.length < 2 || state.destination == null) return;
    if (!_originIsDevice(state)) return;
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
    setState(() => followMe = true);
    await engine.setIncidents(const []);
    _lastIncidentPts = const [];
    await engine.setPins(
      points: [
        for (final p in state.routeStops) [p.lat, p.lon],
        [state.destination!.lat, state.destination!.lon],
      ],
      icons: [
        for (final _ in state.routeStops) 'lux-pin-start',
        'lux-pin-finish',
      ],
    );
    if (!mounted) return;
    state.startNavigating();
    await navCam.start('nav-puck-${_guidePuck(state)}', r.line);
    if (!mounted) return;
    _puckSig = '';
    if (navCam.live) _syncPuck(state);
    _useRoute(r, state.routeStops);
    DLog.w('nav', 'start ${r.meters.round()}m '
        '${r.steps.length} steps, ${nav!.maneuvers.length} maneuvers');

    NavNotifications.keepScreenOn(true);
    NavNotifications.requestPermissions();
    location.guide(true);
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
    unawaited(engine.drawTraveled(const []));
    if (state.mode == TravelMode.car) {
      unawaited(limits.load(n.track));
    } else {
      limits.clear();
    }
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
        toLat: st.destination!.lat,
        toLon: st.destination!.lon,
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
    } catch (e) {
      DLog.w('nav', 'reroute failed $e');
      if ('$e'.contains('Failed host lookup')) n.rerouteUnreachable(f.time);
      _offline = true;
    } finally {
      _rerouting = false;
      if (mounted) st.resumeGuidance();
    }
  }

  void _arrive() {
    final st = context.read<AppState>();
    if (st.navPhase == NavPhase.arrived) return;
    st.remainingMeters = 0;
    st.remainingSeconds = 0;
    st.camAlert = null;
    st.arrive();
    voice?.speak(S.of('arrived'), level: VoiceLevel.now);
    if (st.hapticsOn) HapticFeedback.heavyImpact();
    unawaited(_endGuidance().then((_) => engine.zoomTo(16.4)));
  }

  /// Switches off everything that runs only during guidance.
  Future<void> _endGuidance() async {
    nav = null;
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
    NavNotifications.allowPip(false);
    NavNotifications.stop();
    NavNotifications.keepScreenOn(false);
    await navCam.stop();
    _puckSig = '';
    if (!mounted) return;
    setState(() => followMe = false);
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

  // ── The app window ──────────────────────────────────────────────────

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
    _lifeWasPaused = false;
    _reviveMapAfterWake();
  }

  /// Back on the map closes what is open and then steps aside.
  void _onBack() {
    final state = context.read<AppState>();
    final guiding = state.navPhase == NavPhase.navigating ||
        state.navPhase == NavPhase.rerouting;
    if (!guiding && _from != null) {
      setState(() => _from = null);
    } else if (!guiding &&
        (state.navPhase != NavPhase.idle || state.destination != null)) {
      _closeRoute();
    } else {
      unawaited(NavNotifications.leaveApp());
    }
  }

  void _closeRoute() {
    _routeToken++;
    context.read<AppState>().resetRoute();
    engine.drawRoute(null);
    engine.drawTraveled(const []);
    engine.drawTransit(null);
    engine.setPins(points: []);
    engine.setIncidents(const []);
    engine.setCameras(const []);
    _lastIncidentPts = const [];
    engine.clearSelection();
    _incidentToken++; // a pending lookup must not repaint
  }

  void _toggleOverview() {
    final state = context.read<AppState>();
    if (_navOverview) {
      setState(() {
        _navOverview = false;
        followMe = true;
      });
      if (navCam.live) {
        unawaited(navCam.follow(true));
        return;
      }
      _moveProgrammatic(() => engine.navFollow(lat, lon, heading));
    } else {
      setState(() {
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
    await _endGuidance();
    if (!mounted) return;
    state.resetRoute();
    await engine.drawRoute(null);
    await engine.drawTraveled(const []);
    await engine.drawTransit(null);
    await engine.setPins(points: []);
    await engine.setCameras(const []);
    await engine.setIncidents(const []);
    _lastIncidentPts = const [];
    _didInitialCenter = true; // do not yank the camera on the next fix
    _moveProgrammatic(() => engine.moveTo(ml.LatLng(lat, lon), zoom: 14.5));
  }

  // ── Map gestures ────────────────────────────────────────────────────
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

  bool? _layerWas;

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

  ({Offset at, ml.LatLng ll, Future<StreetItem?> found})? _aim;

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

  Future<Uint8List>? _pegPng;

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

  Future<void> _onMapTap(math.Point<double> point, ml.LatLng coords) async {
    final state = context.read<AppState>();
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
      final picked = await engine.pickPoi(
        Offset(point.x.toDouble(), point.y.toDouble()),
        coords.latitude,
        coords.longitude,
      );
      if (picked != null && picked.name.isNotEmpty) {
        await engine.clearBuildingHighlight();
        await engine.showSelection(picked.lat, picked.lon);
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

  Future<void> _openCard(LuxPlace place, {BuildingInfo? building}) {
    unawaited(_liftIntoView(place.lat, place.lon));
    return showPlaceSheet(
      context,
      place,
      onRoute: _goTo,
      onFrom: _goFrom,
      from: _from,
      building: building,
    );
  }

  /// Keeps the chosen point in the part of the map above the card.
  Future<void> _liftIntoView(double la, double lo) async {
    final size = MediaQuery.sizeOf(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final at = await engine.toScreen(ml.LatLng(la, lo));
    if (at == null || !mounted) return;
    final p = at / ratio;
    final free = size.height * (1 - kCardHalf);
    if (p.dy > 130 && p.dy < free - 120 && p.dx > 30 && p.dx < size.width - 30) {
      return;
    }
    // Right of the street window, which sits on the edge of the card.
    final goal = Offset(size.width * 0.5, free * 0.42);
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
    if (_sheetBusy || luxSheetOpen) return;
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

  // ── Style lifecycle ─────────────────────────────────────────────────────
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
      if (state.traveledLine.length >= 2) {
        await engine.drawTraveled(state.traveledLine);
      }
      await _drawEnds(state);
    }
  }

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
    if (_appliedBld != state.buildingsMode) {
      _appliedBld = state.buildingsMode;
      // ignore: unawaited_futures
      engine.applyBuildingsMode(state.buildingsMode);
    }
    final styleSig =
        '${state.renderedStyle.name}|${S.current.languageCode}|$_useFallback';
    _ensureWatchdog(styleSig, fallback: _useFallback);
    _syncPuck(state);
    final waiting = _loadedSig != styleSig;
    // v6.5: a style change (theme switch / watchdog fallback) swaps the
    // native document — arm the cover for that swap. The reveal happens
    // in onStyleLoadedCallback. First build: the field defaults already
    // cover the map.
    if (_scrimSig != styleSig) {
      _scrimSig = styleSig;
      if (_everLoaded) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _coverMap();
        });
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
    final clusterBottom = (panelUp ? _panelBottom(state) : 18.0) + bottomInset;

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
              _touchCover();
              _fling.down();
            },
            onPointerUp: (_) => _fling.up(),
            onPointerCancel: (_) => _fling.up(),
            child: RepaintBoundary(
            key: _mapKey,
            child: ml.MapLibreMap(
            // v6.1 WAKE FIX v2: the key bumps after every lock-screen wake —
            // Flutter then builds a FRESH native map view. The native
            // SurfaceView (the fast, hardware-composited path) is back for
            // good — no more TextureView scroll lag.
            key: ValueKey('lux-map-$_mapRev'),
            styleString: engine.styleJson(state, fallback: _useFallback),
            initialCameraPosition:
                _wakeCam ??
                ml.CameraPosition(
                  target: ml.LatLng(_initCam?.lat ?? lat, _initCam?.lon ?? lon),
                  zoom: zoom0,
                ),
            onMapCreated: (c) {
              DLog.w('map', 'created rev=$_mapRev');
              engine.attach(c);
              engine.prepareLayers(state, fallback: _useFallback);
            },
            onStyleLoadedCallback: () async {
              // The document is in; what follows is only decoration.
              _watchdog?.cancel();
              try {
                await _fling.attach();
                await engine.onStyleLoaded(state);
                await _restoreOverlays(state);
                _syncFavorites();
                await navCam.style();
                if (navCam.live) {
                  _puckSig = '';
                  _syncPuck(state);
                  if (followMe && !navCam.following) await navCam.follow(true);
                }
              } catch (_) {}
              _markLoaded(styleSig);
            },
            myLocationEnabled:
                gpsReady &&
                _hasRealFix &&
                state.puckKind == PuckKind.dot &&
                !navCam.live,
            // v5.1: the native MapLibre location puck (blue dot with halo) —
            // shown when the user keeps the classic dot; v5.6 replaces it
            // with the chosen arrow / car / bike / person marker otherwise.
            myLocationRenderMode: ml.MyLocationRenderMode.normal,
            // v5: the native compass sits at the TOP-RIGHT corner (too high,
            // per user feedback) — replaced by an in-theme button in the
            // bottom-right control cluster.
            compassEnabled: false,
            attributionButtonMargins: const math.Point(-200, -200),
            trackCameraPosition: true,
            rotateGesturesEnabled: true,
            onMapClick: _onMapTap,
            onMapLongClick: _onMapLongPress,
            // v5.4: remember the camera the moment the map settles — the
            // next launch opens exactly here, not in Paris.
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
            },
          ),
          ),
          ),

          if (_scrimUp)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _scrimSolid ? 1 : 0,
                  duration: const Duration(milliseconds: 340),
                  curve: Curves.easeOut,
                  child: _wakeShot && _shot != null
                      ? RawImage(image: _shot, fit: BoxFit.fill)
                      : DecoratedBox(
                          decoration:
                              BoxDecoration(color: _scrimColor(state)),
                        ),
                ),
              ),
            ),

          // First-launch boot screen while the hosted style loads.
          if (!_everLoaded && waiting && !_fatal)
            Positioned.fill(child: _MapBoot(theme: t)),

          // Subsequent style switches / fallback status chip.
          if (waiting && _everLoaded && !_fatal)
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
                            Expanded(child: _SearchPill(onTap: _openSearch)),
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
                if (!panelUp) ...[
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
                ValueListenableBuilder<double>(
                  valueListenable: _bearing,
                  builder: (_, b, _) => RoundFab(
                    icon: Symbols.explore_rounded,
                    tooltip: S.of('compass'),
                    active: b.abs() > 2,
                    onTap: () {
                      DLog.w('navcam', 'compass follow=${navCam.following} '
                          'north=$_northUp brg=${b.round()}');
                      if (!navCam.following) {
                        unawaited(navCam.level());
                        return;
                      }
                      _northUp = !_northUp;
                      unawaited(navCam.north(_northUp));
                    },
                    child: Transform.rotate(
                      angle: -b * math.pi / 180,
                      child: Icon(
                        Symbols.explore_rounded,
                        size: 22,
                        color: b.abs() > 2 ? t.onPrimary : t.onBackground,
                      ),
                    ),
                  ),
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

          if (!_fatal &&
              _everLoaded &&
              state.navPhase == NavPhase.idle &&
              state.destination == null)
            Positioned(
              left: 12,
              bottom: 240 + bottomInset,
              child: _ScaleBar(engine: engine),
            ),

          // Travel mode capsule (bottom-left, above the panel).
          if (state.navPhase == NavPhase.idle && state.destination == null)
            Positioned(
              left: 12,
              bottom: 18 + bottomInset,
              child: _ModeCapsule(
                mode: state.mode,
                onPick: (m) async {
                  state.setMode(m);
                  await _rebuildForMode();
                },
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

          // Persistent notice: the map is running in simplified mode.
          if (_useFallback && !_fatal && !waiting)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Center(
                  child: _StatusChip(
                    icon: Icon(Symbols.bolt_rounded, size: 15, color: t.primary),
                    label: S.of('simpleBanner'),
                  ),
                ),
              ),
            ),

          // Fatal: neither the hosted style nor the raster fallback loaded.
          // Guidance goes on without a map picture.
          if (_fatal && !navSheet)
            Positioned.fill(
              child: _MapFatal(
                theme: t,
                onRetry: _retryMap,
                onSimple: _forceSimpleMode,
              ),
            ),
          ],
        ],
      ),
      ),
      ),
    );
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
    final picked = await openPlaceSearch(context,
        camera: _viewCam(), query: query, onTrip: (t) => trip = t);
    if (!mounted) return;
    if (trip case final again?) return _repeatTrip(again);
    if (picked == null) return;
    await _showPicked(picked);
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

  final AppLinks _links = AppLinks();

  /// A place from another app: its card, or the route when it asked for one.
  Future<void> _openLink(String raw) async {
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

  Future<void> _openSaved() async {
    final pick = await showSavedSheet(context);
    if (pick == null || !mounted) return;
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

  Future<void> _openLayers() async {
    await showLayersSheet(context);
  }

  Future<void> _openSettings() async {
    await openSettings(context);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _bearing.dispose();
    _scrimGuard?.cancel();
    _compassSub?.cancel();
    _boundState?.removeListener(_syncFavorites);
    _followDebounce?.cancel();
    _camSaveDebounce?.cancel();
    _shotTimer?.cancel();
    _shot?.dispose();
    _gpsSaveDebounce?.cancel();
    _watchdog?.cancel();
    _autoRecover?.cancel();
    _scrimTimer?.cancel();
    _notifThrottle?.cancel();
    _autoNightTimer?.cancel();
    transitRide?.dispose();
    engine.disposeEngine();
    location.dispose();
    super.dispose();
  }
}

/// Full-screen boot card shown until the very first style load. Makes the
/// loading state explicit — no silent solid background, ever.
class _MapBoot extends StatefulWidget {
  const _MapBoot({required this.theme});
  final LuxTheme theme;

  @override
  State<_MapBoot> createState() => _MapBootState();
}

class _MapBootState extends State<_MapBoot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    return Container(
      color: t.background,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ScaleTransition(
              scale: Tween(begin: 0.94, end: 1.08).animate(
                CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
              ),
              child: Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  color: t.primary.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(Symbols.near_me_rounded, size: 40, color: t.primary),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              S.of('appName'),
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: t.onBackground,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              S.of('mapLoading'),
              style: TextStyle(fontSize: 14.5, color: t.textMuted),
            ),
            const SizedBox(height: 26),
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                strokeWidth: 2.6,
                color: t.primary,
              ),
            ),
            const SizedBox(height: 34),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                S.of('mapLoadingSub'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: t.textMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small glass status chip (updating / simplified mode).
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.icon, required this.label});
  final Widget icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: t.surface.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.outline.withValues(alpha: 0.7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          const SizedBox(width: 7),
          Text(label, style: const TextStyle(fontSize: 12.5)),
        ],
      ),
    );
  }
}

/// The map could not load in any mode — explicit card, user stays in
/// control (retry / simplified).
class _MapFatal extends StatelessWidget {
  const _MapFatal({
    required this.theme,
    required this.onRetry,
    required this.onSimple,
  });
  final LuxTheme theme;
  final VoidCallback onRetry;
  final VoidCallback onSimple;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    return Container(
      color: t.background.withValues(alpha: 0.97),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 74,
                height: 74,
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Symbols.cloud_off_rounded,
                  size: 36,
                  color: Colors.redAccent,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                S.of('mapLoadFailed'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: t.onBackground,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                S.of('mapLoadFailedSub'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: t.textMuted),
              ),
              const SizedBox(height: 22),
              PrimaryButton(label: S.of('retry'), onTap: onRetry),
              const SizedBox(height: 10),
              TextButton(onPressed: onSimple, child: Text(S.of('simpleMode'))),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScaleBar extends StatefulWidget {
  const _ScaleBar({required this.engine});
  final MapEngine engine;

  @override
  State<_ScaleBar> createState() => _ScaleBarState();
}

class _ScaleBarState extends State<_ScaleBar> {
  Timer? _t;
  double _zoom = 12;
  double _lat = 48.8566;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 800), (_) {
      final pos = widget.engine.cameraPosition;
      if (pos == null || !mounted) return;
      if ((pos.zoom - _zoom).abs() < 0.01 &&
          (pos.target.latitude - _lat).abs() < 0.0005) {
        return;
      }
      setState(() {
        _zoom = pos.zoom;
        _lat = pos.target.latitude;
      });
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  (String, String) _niceDistance(double meters) {
    const steps = [
      (20.0, '20', 'м'),
      (50.0, '50', 'м'),
      (100.0, '100', 'м'),
      (200.0, '200', 'м'),
      (500.0, '500', 'м'),
      (1000.0, '1', 'км'),
      (2000.0, '2', 'км'),
      (5000.0, '5', 'км'),
      (10000.0, '10', 'км'),
      (20000.0, '20', 'км'),
      (50000.0, '50', 'км'),
      (100000.0, '100', 'км'),
      (200000.0, '200', 'км'),
      (500000.0, '500', 'км'),
    ];
    for (final s in steps) {
      if (meters <= s.$1) return (s.$2, s.$3);
    }
    return ('1000', 'км');
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    // Web-Mercator ground resolution for 512 px tiles.
    final mpp =
        40075016.686 *
        math.cos(_lat * math.pi / 180) /
        (512 * math.pow(2, _zoom));
    final (value, unit) = _niceDistance(90 * mpp);
    return Tooltip(
      message: S.of('scaleBadge'),
      child: LiquidGlass(
        child: SizedBox(
        width: 48,
        height: 48,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: value.length > 3 ? 11.5 : 12.5,
                height: 1.05,
                fontWeight: FontWeight.w800,
                color: t.onBackground,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              unit,
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.3,
                color: t.textMuted,
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

/// v5.8: the LONG-PRESS map menu — four quick power actions over the
/// pressed point.
class _MapLongPressMenu extends StatelessWidget {
  const _MapLongPressMenu({
    required this.place,
    this.from,
    required this.onRouteHere,
    required this.onRouteFrom,
    required this.onFavorite,
    required this.onShare,
  });

  final LuxPlace place;
  final LuxPlace? from;
  final VoidCallback onRouteHere;
  final VoidCallback onRouteFrom;
  final VoidCallback onFavorite;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    Widget action(IconData icon, String label, VoidCallback onTap,
        {Color? tint}) {
      final fg = tint ?? t.primary;
      return Expanded(
        child: Material(
          color: t.surfaceAlt,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: SizedBox(
              height: 64,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 23, color: fg, fill: 1),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: t.onBackground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final coords =
        '${place.lat.toStringAsFixed(5)}, ${place.lon.toStringAsFixed(5)}';
    final sub = place.subtitle.isNotEmpty && place.subtitle != coords
        ? place.subtitle
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFFE5484D).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Symbols.location_on_rounded,
                  size: 26, color: Color(0xFFE5484D), fill: 1),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    place.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                  if (sub != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        sub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: t.textMuted),
                      ),
                    ),
                  const SizedBox(height: 4),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: coords));
                      HapticFeedback.selectionClick();
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Symbols.my_location_rounded,
                            size: 14, color: t.textMuted),
                        const SizedBox(width: 5),
                        Text(
                          coords,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: t.textMuted,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(Symbols.content_copy_rounded,
                            size: 13, color: t.textMuted),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        GoButtons(
          place: place,
          from: from,
          onTo: onRouteHere,
          onFrom: onRouteFrom,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            action(Symbols.bookmark_rounded, S.of('savePlace'), onFavorite,
                tint: const Color(0xFFF2A93B)),
            const SizedBox(width: 8),
            action(Symbols.ios_share_rounded, S.of('share'), onShare),
          ],
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}

class _SearchPill extends StatelessWidget {
  const _SearchPill({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return LiquidGlass(
      radius: 26,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(26),
          child: SizedBox(
            height: 52,
            child: Row(
              children: [
                const SizedBox(width: 16),
                Icon(Symbols.search_rounded, size: 23, color: t.onBackground),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    S.of('searchHint'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: t.onBackground.withValues(alpha: 0.62),
                      fontSize: 15.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeCapsule extends StatelessWidget {
  const _ModeCapsule({required this.mode, required this.onPick});
  final TravelMode mode;
  final ValueChanged<TravelMode> onPick;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    Widget chip(TravelMode m, IconData icon, String tip) {
      final active = m == mode;
      return Tooltip(
        message: tip,
        child: GestureDetector(
          onTap: () => onPick(m),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: active ? t.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(23),
            ),
            child: Icon(
              icon,
              size: 22,
              fill: active ? 1 : 0,
              color: active ? t.onPrimary : t.onBackground,
            ),
          ),
        ),
      );
    }

    return LiquidGlass(
      radius: 28,
      child: Padding(
      padding: const EdgeInsets.all(5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          chip(TravelMode.car, Symbols.directions_car_rounded, S.of('car')),
          const SizedBox(height: 4),
          chip(TravelMode.bike, Symbols.directions_bike_rounded, S.of('bike')),
          const SizedBox(height: 4),
          chip(TravelMode.foot, Symbols.directions_walk_rounded, S.of('foot')),
          const SizedBox(height: 4),
          chip(
            TravelMode.transit,
            Symbols.directions_transit_rounded,
            S.of('transit'),
          ),
        ],
      ),
    ),
    );
  }
}

class _BottomPanel extends StatelessWidget {
  const _BottomPanel({
    super.key,
    required this.state,
    required this.onStart,
    required this.onStop,
    required this.onRouteTo,
    required this.onModeChanged,
    required this.onClose,
    this.canStart = true,
    this.onPickAlt,
    // v5.7: public transport.
    this.onTransitStart,
    this.onTransitPick,
    this.onRideLeg,
    // v5.7: route overview while navigating.
    this.onOverview,
    this.overviewActive = false,
    this.onToggleSound,
    required this.onEdit,
    required this.onSteps,
    required this.onWhen,
    required this.onSort,
  });

  final VoidCallback onEdit, onSteps;
  final ValueChanged<TransitWhen> onWhen;
  final ValueChanged<TransitSort> onSort;
  final VoidCallback? onToggleSound;

  final AppState state;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final ValueChanged<LuxPlace> onRouteTo;
  final ValueChanged<TravelMode> onModeChanged;
  final VoidCallback onClose;

  /// v5.3: whether the route starts at the device (turn-by-turn possible).
  final bool canStart;

  /// v5.5: switch to another route variant.
  final ValueChanged<int>? onPickAlt;

  /// v5.7: transit callbacks.
  final VoidCallback? onTransitStart;
  final ValueChanged<int>? onTransitPick;
  final ValueChanged<int>? onRideLeg;

  /// v5.7: route overview toggle (car + transit HUD).
  final VoidCallback? onOverview;
  final bool overviewActive;

  @override
  Widget build(BuildContext context) {
    switch (state.navPhase) {
      case NavPhase.routing:
        return GlassCard(
          child: Row(
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
              const SizedBox(width: 14),
              Text(S.of('calculating')),
            ],
          ),
        );
      case NavPhase.preview:
        if (state.isTransit) {
          return TransitPreviewCard(
            state: state,
            onStart: onTransitStart ?? onStart,
            onClose: onClose,
            onPick: onTransitPick ?? (_) {},
            onModeChanged: onModeChanged,
            canStart: canStart,
            onEdit: onEdit,
            onWhen: onWhen,
            onSort: onSort,
          );
        }
        return RoutePreviewCard(
          state: state,
          canStart: canStart,
          onStart: onStart,
          onEdit: onEdit,
          onSteps: onSteps,
          onClose: onClose,
          onModeChanged: onModeChanged,
          onPickAlt: onPickAlt,
        );
      case NavPhase.navigating || NavPhase.rerouting:
        // v5.7: the TRANSIT HUD while riding the itinerary.
        if (state.isTransit) {
          return RideHud(
            state: state,
            onStop: onStop,
            onOverview: onOverview ?? () {},
            onToggleSound: onToggleSound ?? () {},
            onLeg: onRideLeg ?? (_) {},
            overviewActive: overviewActive,
          );
        }
        return NavHud(
          state: state,
          onStop: onStop,
          onOverview: onOverview ?? () {},
          onToggleSound: onToggleSound ?? () {},
          overviewActive: overviewActive,
        );
      case NavPhase.arrived:
        // v5.8: the premium arrival summary — time / distance / average
        // speed + Save / Share / Done.
        return ArrivalSummaryCard(
          state: state,
          onClose: onClose,
          onSave: state.destination == null
              ? null
              : () => editPlace(context, state.destination!),
          onShare: state.destination == null
              ? null
              : () => NavNotifications.shareText(
                  S.of('arrived'),
                  '${S.of('arrived')}: ${state.destination!.name}\n'
                  'https://www.openstreetmap.org/?mlat=${state.destination!.lat}&mlon=${state.destination!.lon}#map=17/${state.destination!.lat}/${state.destination!.lon}',
                ),
        );
      case NavPhase.idle:
        if (state.routeError != null) {
          return GlassCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
              children: [
                Icon(
                  Symbols.error_outline_rounded,
                  color: Colors.redAccent.shade200,
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(state.routeError!)),
                IconButton(onPressed: onClose, icon: const Icon(Symbols.close_rounded)),
              ],
            ),
                if (state.destination != null) ...[
                  const SizedBox(height: 8),
                  ModeRow(mode: state.mode, onPick: onModeChanged),
                ],
              ],
            ),
          );
        }
        return const SizedBox.shrink();
    }
  }
}
