/// Map engine: owns the MapLibre controller, style lifecycle, sprites,
/// overlay layers (route, pins, selection pulse, user puck) and camera work.
///
/// v4: the base map is always a hosted StylePack (see style_pack.dart) —
/// the engine only manages overlays, hit-testing and the camera. POI
/// hit-testing uses dynamically discovered layer ids when available.
///
/// Built against maplibre_gl 0.27.x APIs: layers use *LayerProperties,
/// style changes flow through the widget's `styleString`, and the selection
/// pulse is data-driven (source properties), not paint mutation.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/strings.dart';
import '../places/street_cover.dart';
import '../places/street_coverage.dart';
import '../places/street_photos.dart';
import 'carto/place_translit.dart';
import '../places/traffic.dart';
import 'carto/carto_style.dart' show kChipIconSize;
import 'map_extras.dart';
import 'map_gate.dart';
import 'poi_chips.dart';
import 'sprites.dart';
import 'style_pack.dart';

const String kRouteSrc = 'lux-route';
const String kTraveledSrc = 'lux-traveled';
const String kTailSrc = 'lux-tail';
const String kSelSrc = 'lux-sel';
const String kPinSrc = 'lux-pins';
const String kFoundSrc = 'lux-found';
const String kChosenSrc = 'lux-chosen';
const String kFavSrc = 'lux-favs';
const String kIncSrc = 'lux-inc';
const String kPuckSrc = 'lux-puck';
const String kTransitSrc = 'lux-transit';
const String kCamSrc = 'lux-cams';
const String kJamSrc = 'lux-jam';
const String kEventSrc = 'lux-event';
const String kBldSrc = 'lux-bldsel';

/// Layer properties cross the platform channel, whose codec cannot encode
/// a Color, so every color is passed as a #rrggbb string.
String colHex(String rgb) => '#$rgb';

String colorToHex(Color c) {
  final v = c.toARGB32() & 0xFFFFFF;
  return '#${v.toRadixString(16).padLeft(6, '0')}';
}

/// Last known puck position/kind — survives style reloads (the layer is
/// re-created on every style load, the marker must re-appear instantly).
class _PuckState {
  const _PuckState({
    required this.kind,
    required this.lat,
    required this.lon,
    required this.bearing,
    required this.shown,
  });

  final PuckKind kind;
  final double lat, lon, bearing;
  final bool shown;
}

/// A POI feature picked on the map.
class PickedFeature {
  const PickedFeature(this.name, this.category, this.lat, this.lon,
      {this.cls = ''});
  final String name;
  final String category; // tile class/subclass

  /// Class the map chose its icon by.
  final String cls;
  final double lat, lon;
}

class BuildingPick {
  const BuildingPick({
    required this.ring,
    required this.lat,
    this.lon = 0,
    this.heightM,
    this.name,
  });

  final List<List<double>> ring;
  final double lat, lon;
  final double? heightM;
  final String? name;

  double get centroidLat {
    if (ring.isEmpty) return lat;
    var s = 0.0;
    for (final p in ring) {
      s += p[0];
    }
    return s / ring.length;
  }

  double get centroidLon {
    if (ring.isEmpty) return lon;
    var s = 0.0;
    for (final p in ring) {
      s += p[1];
    }
    return s / ring.length;
  }
}

/// v5.7: one colored polyline of a transit itinerary leg.
class TransitLineLeg {
  const TransitLineLeg(this.line, {required this.walk, required this.color});
  final List<List<double>> line; // [lat, lon]
  final bool walk; // walking legs render dashed + neutral
  final String color; // '#rrggbb'
}

class MapEngine {
  MapLibreMapController? _c;
  bool _styleReady = false;
  Timer? _pulse;
  String _cachedSig = '';
  String _cachedDoc = '';

  /// v5.4: true when the current style is the HOSTED Liberty URL (the only
  /// major style whose flat building layer keeps the maxzoom=14 cap —
  /// inline recolors are patched in the document itself).

  /// Hit-test layers of the currently loaded style.
  List<String> _poiLayers = const [];

  /// Whether the current style is vector (POI tap + 3D toggle meaningful).
  bool _vector = false;

  /// v6.1: attach is RE-ENTRANT — the wake rebuild (home_screen) creates a
  /// fresh native map view and attaches its controller. The new style has
  /// nothing installed yet, so every cached “ready” flag must reset;
  /// overlays re-install in onStyleLoaded as after any style switch.
  void attach(MapLibreMapController c) {
    _c = c;
    _styleReady = false;
    _jamSig = '';
    _streetBuilt = false;
    _pegBuilt = false;
    _momentum = null;
    extras.attach(c);
  }

  late final MapExtras extras = MapExtras(calm);

  bool get ready => _c != null && _styleReady;

  bool _streetOn = false;
  bool _streetBuilt = false;
  int _streetGen = 0;
  String _streetShown = '';

  /// Street coverage: thin lines along the roads that have photos.
  Future<void> setStreetLayer(bool on) async {
    _streetOn = on;
    final c = _c;
    if (c == null || !_styleReady) return;
    if (!_streetBuilt) {
      if (!on) return;
      _streetBuilt = true;
      _streetShown = '';
      try {
        await c.addGeoJsonSource('cover', _emptyFeatures());
        await c.addLineLayer(
          'cover',
          'cover-line',
          const LineLayerProperties(
            lineColor: '#4C9BFF',
            lineWidth: [
              'interpolate', ['linear'], ['zoom'],
              12, 0.8, 14, 1.4, 16, 2.2, 18, 3.2, 20, 4,
            ],
            lineOpacity: 0.95,
            lineCap: 'round',
            lineJoin: 'round',
          ),
          belowLayerId: 'ov-route-casing',
          minzoom: 12,
          enableInteraction: false,
        );
      } catch (e) {
        _streetBuilt = false;
        DLog.w('street', 'layer failed $e');
        return;
      }
    }
    try {
      await c.setLayerVisibility('cover-line', on);
    } catch (_) {}
    if (on) await _fillStreet();
  }

  /// Fetches the coverage tiles in view, nearest to the centre first, and
  /// shows each one as it arrives.
  Future<void> _fillStreet() async {
    final c = _c, cam = cameraPosition;
    if (c == null || cam == null || !_streetOn || !_streetBuilt) return;
    if (cam.zoom < 12.4) return;
    final gen = ++_streetGen;
    final LatLngBounds b;
    try {
      b = await c.getVisibleRegion();
    } catch (_) {
      return;
    }
    final (x0, y0) = Coverage.tileOf(b.northeast.latitude, b.southwest.longitude);
    final (x1, y1) = Coverage.tileOf(b.southwest.latitude, b.northeast.longitude);
    final (cx, cy) = Coverage.tileOf(cam.target.latitude, cam.target.longitude);
    final want = [
      for (var x = x0; x <= x1; x++)
        for (var y = y0; y <= y1; y++) (x, y),
    ]..sort((a, b) => ((a.$1 - cx).abs() + (a.$2 - cy).abs())
        .compareTo((b.$1 - cx).abs() + (b.$2 - cy).abs()));
    final list = want.take(6).toList();

    Future<void> show() async {
      await calm();
      final got = [for (final t in list) ?StreetCover.I.peek(t.$1, t.$2)];
      final key = '${StreetPhotos.useMly}${StreetPhotos.usePmx}'
          '${got.map((t) => '${t.x}/${t.y}').join(',')}';
      if (got.isEmpty || key == _streetShown || gen != _streetGen) return;
      _streetShown = key;
      final sw = Stopwatch()..start();
      try {
        await c.setGeoJsonSource(
          'cover',
          _fc([for (final t in got) feature('MultiLineString', t.lines)]),
        );
        DLog.w('street', 'lines tiles=${got.length}/${list.length} '
            'set=${sw.elapsedMilliseconds}ms');
      } catch (_) {
        _streetShown = '';
      }
    }

    await show();
    for (var i = 0; i < list.length; i += 2) {
      if (gen != _streetGen || !_streetOn) return;
      await Future.wait([
        for (final t in list.skip(i).take(2)) StreetCover.I.tile(t.$1, t.$2),
      ]);
      // Each redraw takes all tiles anew: once for the middle, once for all.
      if (i == 0) await show();
    }
    await show();
  }

  /// Where a point is on a map view of [size], in logical pixels, from the
  /// live camera and without a platform call.
  Offset? project(double lat, double lon, Size size) {
    final cam = cameraPosition;
    if (cam == null) return null;
    double my(double v) {
      final r = v * math.pi / 180;
      return (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2;
    }

    final world = 512 * math.pow(2, cam.zoom);
    final dx = (lon - cam.target.longitude) / 360 * world;
    final dy = (my(lat) - my(cam.target.latitude)) * world;
    final b = cam.bearing * math.pi / 180, t = cam.tilt * math.pi / 180;
    final x = dx * math.cos(b) + dy * math.sin(b);
    final y = dy * math.cos(b) - dx * math.sin(b);
    final d = size.height * 1.5;
    final k = d / math.max(d * 0.1, d - y * math.sin(t));
    return Offset(size.width / 2 + x * k, size.height / 2 + y * math.cos(t) * k);
  }

  Future<LatLng?> toLatLng(Offset px) async {
    final c = _c;
    if (c == null) return null;
    try {
      return await c.toLatLng(math.Point<double>(px.dx, px.dy));
    } catch (_) {
      return null;
    }
  }

  /// v5.4: the live camera (trackCameraPosition is enabled on the widget).
  CameraPosition? get cameraPosition => _momentum ?? _c?.cameraPosition;
  CameraPosition? _momentum;
  final Stopwatch _still = Stopwatch()..start();
  bool get moving => _still.elapsedMilliseconds < 220;

  /// Waits until the map has stopped, so that heavy work costs no frames.
  Future<void> calm() async {
    final t = Stopwatch()..start();
    while (moving && t.elapsedMilliseconds < 12000) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  }

  /// A camera step of the native zoom momentum.
  void onMomentum(List<double> v) {
    _still.reset();
    placeNames.cancel();
    _momentum = CameraPosition(
        target: LatLng(v[0], v[1]), zoom: v[2], bearing: v[3], tilt: v[4]);
  }

  bool _pegBuilt = false;

  /// Stands the pegman on a point as part of the map itself.
  Future<bool> showPegman(LatLng at, Uint8List png) async {
    final c = _c;
    if (c == null || !_styleReady) return false;
    final data = _fc([
      feature('Point', [at.longitude, at.latitude]),
    ]);
    try {
      if (_pegBuilt) {
        await c.setGeoJsonSource('pegman', data);
        return true;
      }
      await c.addImage('pegman', png);
      await c.addGeoJsonSource('pegman', data);
      await c.addSymbolLayer(
        'pegman',
        'pegman-pin',
        const SymbolLayerProperties(
          iconImage: 'pegman',
          iconSize: 1,
          iconAnchor: 'bottom',
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
        ),
        enableInteraction: false,
      );
      _pegBuilt = true;
      return true;
    } catch (e) {
      DLog.w('pegman', 'pin failed $e');
      return false;
    }
  }

  Future<void> hidePegman() async {
    if (!_pegBuilt) return;
    try {
      await _c?.setGeoJsonSource('pegman', _emptyFeatures());
    } catch (_) {}
  }

  /// Physical pixels of a point on the map view.
  Future<Offset?> toScreen(LatLng at) async {
    try {
      final p = await _c?.toScreenLocation(at);
      return p == null ? null : Offset(p.x.toDouble(), p.y.toDouble());
    } catch (_) {
      return null;
    }
  }

  bool get vectorStyle => _vector;

  /// The style string for the current settings (URL or inline JSON doc).
  /// The widget passes this as `styleString`; when the signature changes
  /// the widget reloads the style natively and [onStyleLoaded] re-installs
  /// overlays. v5.2: the signature tracks pack readiness so a premium
  /// recolor that finishes generating AFTER the map booted hot-swaps in.
  /// v6.7: the DRAWN theme is `state.renderedStyle` — AUTO-NIGHT's shade
  /// changes what the basemap looks like without touching the saved pick.
  String styleJson(AppState state) {
    final sig =
        '${state.renderedStyle.name}|${S.current.languageCode}';
    if (sig == _cachedSig && _cachedDoc.isNotEmpty) return _cachedDoc;
    _cachedSig = sig;
    final pack = packFor(state.renderedStyle);
    _poiLayers = pack.poiLayerIds;
    _vector = pack.vector;
    _cachedDoc = pack.styleString;
    return _cachedDoc;
  }

  /// Called by the widget when the style finished (re)loading.
  ///
  /// CRITICAL (v5): this must NEVER throw. Sprites/overlays/3D are
  /// best-effort decorations; a failure here must not prevent the app from
  /// recognizing that the MAP ITSELF has loaded.
  Future<void> onStyleLoaded(AppState state) async {
    final c = _c;
    if (c == null) return;
    _styleReady = true;
    _jamSig = '';
    _streetBuilt = false;
    _pegBuilt = false;
    try {
      await registerSprites(
        (name, bytes) => c.addImage(name, bytes),
        state.effectiveTheme.primary,
      );
    } catch (_) {
      // Sprite registration is optional (addImage of an existing name,
      // GPU-less early frames, …) — the basemap does not depend on it.
    }
    try {
      // POI chips are canvas-drawn per theme palette and cached per theme.
      await registerPoiChips(
        (n, b) => c.addImage(n, b),
        state.renderedStyle.isDark,
        plain: state.renderedStyle.plain,
        cacheId: state.renderedStyle.name,
        tag: chipTagFor(state.renderedStyle),
      );
    } catch (_) {
      // Chip registration is optional — POIs degrade to labels only.
    }
    try {
      await _installOverlays(state);
    } catch (_) {}
    await _pushFound();
    await _markImage();
    await _pushMark();
    try {
      await applyBuildingsMode(state.buildingsMode);
    } catch (_) {}
    if (_streetOn) await setStreetLayer(true);
    unawaited(extras.onStyle(
        state.renderedStyle.isDark, state.renderedStyle.plain));
    placeNames.onStyleLoaded(
      cartoStyle: _vector,
      lang: S.current.languageCode,
    );
    placeNames.schedule(c);
  }

  /// Transliterated place labels for the carto styles.
  final PlaceTranslit placeNames = PlaceTranslit();

  /// Camera moving: hold back label work.
  void onCameraMove() {
    _still.reset();
    _momentum = null;
    placeNames.cancel();
  }

  /// Camera settled: refresh labels that depend on loaded tiles.
  void onCameraIdle() {
    _momentum = null;
    final c = _c;
    if (c != null && _styleReady) placeNames.schedule(c);
    if (_streetOn) _fillStreet();
    unawaited(extras.refresh());
  }

  // ── GeoJSON helpers ───────────────────────────────────────────────────
  static Map<String, dynamic> feature(
    String type,
    List<dynamic> coordinates, [
    Map<String, dynamic>? props,
  ]) =>
      {
        'type': 'Feature',
        'geometry': {'type': type, 'coordinates': coordinates},
        'properties': props ?? const {},
      };

  static List<double> _xy(List<double> p) => [p[1], p[0]];

  static List<List<double>> _line(List<List<double>> latlng) =>
      latlng.map(_xy).toList();

  static Map<String, dynamic> _emptyLine() =>
      _fc([feature('LineString', <double>[])]);
  static Map<String, dynamic> _emptyPoint() =>
      _fc(const []);
  static Map<String, dynamic> _emptyPolygon() =>
      // A degenerate-but-VALID polygon (empty `coordinates: []` is rejected
      // by the native GeoJSON converter).
      _fc([
        feature('Polygon', <dynamic>[
          <List<double>>[
            <double>[0, 0],
            <double>[0.0001, 0],
            <double>[0, 0.0001],
            <double>[0, 0],
          ],
        ]),
      ]);
  static Map<String, dynamic> _emptyFeatures() => _fc(const []);

  static Map<String, dynamic> _fc(List<Map<String, dynamic>> features) => {
        'type': 'FeatureCollection',
        'features': features,
      };

  // ── Overlay layers ─────────────────────────────────────────────────────
  /// Idempotent install (v5): a repeated onStyleLoaded (style reload,
  /// new view) used to throw "source already exists" and
  /// break the whole load chain. Remove stale ids first, ignore errors.
  Future<void> _installOverlays(AppState state) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final t = state.effectiveTheme;
    final lightMap = !state.renderedStyle.isDark;
    final routeLineHex = lightMap ? '#1E78FF' : '#3FA8FF';
    final routeCasingHex = lightMap ? '#FFFFFF' : '#0E2440';
    final traveledHex = lightMap ? '#9AA6B8' : '#5E6B80';

    for (final id in const [
      'ov-route-casing', 'ov-route-line', 'ov-jam', 'ov-route-traveled',
      'ov-route-tail',
      'ov-sel-halo', 'ov-sel-core', 'ov-found', 'ov-chosen', 'ov-pins', 'ov-favs', 'ov-fav-names',
      'ov-incidents', 'ov-puck',
      'ov-transit-walk-casing', 'ov-transit-walk', 'ov-transit-ride', 'ov-cams',
      'ov-bld-sel',
    ]) {
      try {
        await c.removeLayer(id);
      } catch (_) {}
    }
    for (final src in const [
      kRouteSrc, kJamSrc, kEventSrc, kTraveledSrc, kSelSrc, kFoundSrc, kChosenSrc, kPinSrc, kFavSrc, kIncSrc, kPuckSrc,
      kTransitSrc, kCamSrc, kBldSrc, kTailSrc,
    ]) {
      try {
        await c.removeSource(src);
      } catch (_) {}
    }

    /// v5 hardening: EVERY install step is isolated. If any single source or
    /// layer fails (race with a style switch, transient native error), the
    /// remaining overlays still get installed — one broken piece must not
    /// take down route + pins + user puck + favorites with it.
    /// v5.5: failures are logged (debugPrint) so a future device report can
    /// be diagnosed from logcat instead of staying invisible.
    Future<void> add(String what, Future<void> Function() step) async {
      try {
        await step();
      } catch (e) {
        debugPrint('[Navigo] overlay install failed: $what — $e');
      }
    }

    await add('src route', () => c.addGeoJsonSource(kRouteSrc, _emptyLine()));
    await add('src traveled', () => c.addGeoJsonSource(kTraveledSrc, _emptyLine()));
    await add('src tail', () => c.addGeoJsonSource(kTailSrc, _emptyLine()));
    await add('src sel', () => c.addGeoJsonSource(kSelSrc, _emptyPoint()));
    await add('src found', () => c.addGeoJsonSource(kFoundSrc, _emptyFeatures()));
    await add('src chosen', () => c.addGeoJsonSource(kChosenSrc, _emptyFeatures()));
    await add('src pins', () => c.addGeoJsonSource(kPinSrc, _emptyFeatures()));
    await add('src favs', () => c.addGeoJsonSource(kFavSrc, _emptyFeatures()));
    await add('src incidents', () => c.addGeoJsonSource(kIncSrc, _emptyFeatures()));
    await add('src puck', () => c.addGeoJsonSource(kPuckSrc, _emptyFeatures()));
    await add('src transit', () => c.addGeoJsonSource(kTransitSrc, _emptyFeatures()));
    await add('src cams', () => c.addGeoJsonSource(kCamSrc, _emptyFeatures()));
    await add('src bldsel', () => c.addGeoJsonSource(kBldSrc, _emptyPolygon()));

    await add(
      'layer route-casing',
      () => c.addLineLayer(
        kRouteSrc,
        'ov-route-casing',
        LineLayerProperties(
          // v5.5: STRING colors — Color objects crash the platform codec.
          lineColor: routeCasingHex,
          lineWidth: const [
            'interpolate', ['linear'], ['zoom'],
            12, 10, 15, 12, 17, 17,
          ],
          lineOpacity: 0.9,
          lineJoin: 'round',
          lineCap: 'round',
        ),
        enableInteraction: false,
      ),
    );
    await add(
      'layer route-line',
      () => c.addLineLayer(
        kRouteSrc,
        'ov-route-line',
        LineLayerProperties(
          lineColor: routeLineHex,
          lineWidth: const [
            'interpolate', ['linear'], ['zoom'],
            12, 6.5, 15, 8.5, 17, 12,
          ],
          lineOpacity: 1,
          lineJoin: 'round',
          lineCap: 'round',
        ),
        enableInteraction: false,
      ),
    );
    await add(
      'layer route-traveled',
      () => c.addLineLayer(
        kTraveledSrc,
        'ov-route-traveled',
        LineLayerProperties(
          lineColor: traveledHex,
          lineWidth: const [
            'interpolate', ['linear'], ['zoom'],
            12, 6.5, 15, 8.5, 17, 12,
          ],
          lineOpacity: 1,
          lineJoin: 'round',
          lineCap: 'round',
        ),
        enableInteraction: false,
      ),
    );

    // The last metres behind the marker, kept up to date by NavCam.kt.
    await add(
      'layer route-tail',
      () => c.addLineLayer(
        kTailSrc,
        'ov-route-tail',
        LineLayerProperties(
          lineColor: traveledHex,
          lineWidth: const [
            'interpolate', ['linear'], ['zoom'],
            12, 6.5, 15, 8.5, 17, 12,
          ],
          lineJoin: 'round',
          lineCap: 'round',
        ),
        enableInteraction: false,
      ),
    );

    // v5.9: the SELECTED BUILDING fill — the house the user tapped lights
    // up in the theme accent. Lives directly under the route casing so the
    // line, pins and labels always stay on top of the highlight.
    await add(
      'layer bld-sel',
      () => c.addFillLayer(
        kBldSrc,
        'ov-bld-sel',
        FillLayerProperties(
          fillColor: colorToHex(t.primary),
          fillOpacity: 0.32,
          fillOutlineColor: colorToHex(t.primary),
        ),
        belowLayerId: 'ov-route-casing',
        enableInteraction: false,
      ),
    );

    await add(
      'layer sel-halo',
      () => c.addCircleLayer(
        kSelSrc,
        'ov-sel-halo',
        CircleLayerProperties(
          circleRadius: ['get', 'r'],
          circleColor: colorToHex(t.primary),
          circleOpacity: ['get', 'o'],
          circleStrokeWidth: 0,
        ),
        enableInteraction: false,
      ),
    );
    await add(
      'layer sel-core',
      () => c.addCircleLayer(
        kSelSrc,
        'ov-sel-core',
        CircleLayerProperties(
          circleRadius: 7,
          circleColor: '#ffffff',
          circleOpacity: 0.95,
          circleStrokeWidth: 3,
          circleStrokeColor: colorToHex(t.primary),
        ),
        enableInteraction: false,
      ),
    );
    // v5.5: roadworks / closures along the route (OpenStreetMap data) —
    // amber warning dots that survive every theme.
    await add(
      'layer incidents',
      () => c.addCircleLayer(
        kIncSrc,
        'ov-incidents',
        const CircleLayerProperties(
          circleRadius: 6.5,
          circleColor: '#FFB300',
          circleOpacity: 0.95,
          circleStrokeWidth: 2.4,
          circleStrokeColor: '#FFFFFF',
        ),
        enableInteraction: false,
      ),
    );

    await add(
      'layer found',
      () => c.addSymbolLayer(
        kFoundSrc,
        'ov-found',
        const SymbolLayerProperties(
          iconImage: ['get', 'icon'],
          iconSize: kChipIconSize * 1.15,
          iconAllowOverlap: true,
          symbolSortKey: ['get', 'rank'],
          textField: ['get', 'name'],
          textFont: ['literal', ['Noto Sans Bold']],
          textSize: 12.5,
          textAnchor: 'left',
          textJustify: 'left',
          textOffset: ['literal', [1.3, 0]],
          textMaxWidth: 8,
          textOptional: true,
          textColor: ['get', 'color'],
          textHaloColor: ['get', 'halo'],
          textHaloWidth: 1.6,
        ),
        filter: ['has', 'icon'],
        enableInteraction: false,
      ),
    );
    await add(
      'layer chosen',
      () => c.addSymbolLayer(
        kChosenSrc,
        'ov-chosen',
        const SymbolLayerProperties(
          iconImage: ['get', 'icon'],
          iconSize: ['get', 'size'],
          // Grows out of the very point it marks.
          iconAnchor: 'bottom',
          iconAllowOverlap: true,
          textField: ['get', 'name'],
          textFont: ['literal', ['Noto Sans Bold']],
          textSize: 13.5,
          textAnchor: 'top',
          textOffset: ['literal', [0, 0.5]],
          textMaxWidth: 10,
          textAllowOverlap: true,
          textColor: ['get', 'ink'],
          textHaloColor: ['get', 'halo'],
          textHaloWidth: 2,
        ),
        filter: ['has', 'name'],
        enableInteraction: false,
      ),
    );
    await add(
      'layer pins',
      () => c.addSymbolLayer(
        kPinSrc,
        'ov-pins',
        SymbolLayerProperties(
          iconImage: ['get', 'icon'],
          iconSize: 1,
          iconAnchor: ['coalesce', ['get', 'anchor'], 'bottom'],
          iconAllowOverlap: true,
        ),
        filter: ['has', 'icon'],
        enableInteraction: false,
      ),
    );
    await add(
      'layer fav names',
      () => c.addSymbolLayer(
        kFavSrc,
        'ov-fav-names',
        const SymbolLayerProperties(
          iconImage: ['get', 'name'],
          iconSize: 1,
          iconAnchor: 'top',
        ),
        filter: ['!=', ['get', 'name'], ''],
        minzoom: 12.5,
        enableInteraction: false,
      ),
    );
    await add(
      'layer favs',
      () => c.addSymbolLayer(
        kFavSrc,
        'ov-favs',
        const SymbolLayerProperties(
          iconImage: ['get', 'icon'],
          iconSize: 1,
          // v5.7: tip-on-point anchors for the Home/Work/Favorites pins.
          iconAnchor: 'bottom',
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
          symbolSortKey: ['get', 'rank'],
        ),
        enableInteraction: false,
      ),
    );
    // v5.8: fixed speed cameras along the route (OSM) — red badges that
    // sit right above the incidents layer and below the pins.
    await add(
      'layer cams',
      () => c.addSymbolLayer(
        kCamSrc,
        'ov-cams',
        const SymbolLayerProperties(
          iconImage: 'lux-cam',
          iconSize: 1,
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
          symbolSortKey: 2,
        ),
        enableInteraction: false,
      ),
    );
    await add(
      'layer puck',
      () => c.addSymbolLayer(
        kPuckSrc,
        'ov-puck',
        const SymbolLayerProperties(
          iconImage: ['get', 'icon'],
          iconSize: 1,
          iconRotate: ['get', 'bearing'],
          iconRotationAlignment: 'map',
          iconPitchAlignment: 'map',
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
        ),
        enableInteraction: false,
      ),
    );
    // Re-apply the last puck state on the freshly (re)loaded style.
    await add('puck reapply', () => _applyPuck());
    // v6.7: same for the saved places — the fav source was just recreated
    // empty, and the UI won't push it again unless the places changed.
    _favImages.clear();
    _favDark = !lightMap;
    await add('favs reapply', _pushFavorites);

    // Walking is a row of round dots in the colour of the route.
    await add(
      'layer transit-walk-casing',
      () => c.addLineLayer(
        kTransitSrc,
        'ov-transit-walk-casing',
        LineLayerProperties(
          lineColor: routeCasingHex,
          lineWidth: 10.5,
          lineOpacity: 1,
          lineDasharray: const [0.01, 1.1333],
          lineJoin: 'round',
          lineCap: 'round',
        ),
        filter: ['==', ['get', 'kind'], 'walk'],
        belowLayerId: 'ov-pins',
        enableInteraction: false,
      ),
    );
    await add(
      'layer transit-walk',
      () => c.addLineLayer(
        kTransitSrc,
        'ov-transit-walk',
        LineLayerProperties(
          lineColor: routeLineHex,
          lineWidth: 7,
          lineOpacity: 1,
          lineDasharray: const [0.01, 1.7],
          lineJoin: 'round',
          lineCap: 'round',
        ),
        filter: ['==', ['get', 'kind'], 'walk'],
        belowLayerId: 'ov-pins',
        enableInteraction: false,
      ),
    );
    await add(
      'layer transit-ride',
      () => c.addLineLayer(
        kTransitSrc,
        'ov-transit-ride',
        LineLayerProperties(
          // GTFS line color per feature, premium casing via the theme.
          lineColor: ['get', 'color'],
          lineWidth: 6.5,
          lineOpacity: 1,
          lineJoin: 'round',
          lineCap: 'round',
        ),
        filter: ['==', ['get', 'kind'], 'ride'],
        belowLayerId: 'ov-pins',
        enableInteraction: false,
      ),
    );
  }

  _PuckState _puck = const _PuckState(kind: PuckKind.arrow, lat: 0, lon: 0, bearing: 0, shown: false);

  /// Shows / hides the custom moving marker. [shown=false] clears the layer
  /// (the native blue dot takes over again).
  Future<void> setPuck({
    required bool shown,
    PuckKind kind = PuckKind.arrow,
    required double lat,
    required double lon,
    required double bearing,
  }) async {
    _puck = _PuckState(kind: kind, lat: lat, lon: lon, bearing: bearing, shown: shown);
    final c = _c;
    if (c == null || !_styleReady) return;
    try {
      await _applyPuck();
    } catch (_) {}
  }

  Future<void> _applyPuck() async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final p = _puck;
    final data = (p.shown && p.kind != PuckKind.dot)
        ? _fc([
            feature('Point', [p.lon, p.lat], {
              'icon': 'lux-puck-${p.kind.name}',
              'bearing': p.bearing,
            }),
          ])
        : _emptyFeatures();
    try {
      await c.setGeoJsonSource(kPuckSrc, data);
    } catch (_) {
      try {
        await c.addGeoJsonSource(kPuckSrc, data);
      } catch (_) {}
    }
  }

  // ── Public overlays API ───────────────────────────────────────────────

  /// v5.7: draws a transit itinerary — every leg in ITS color (GTFS line
  /// colors), walking legs dashed. null clears the layer.
  Future<void> drawTransit(List<TransitLineLeg>? legs) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final data = (legs == null || legs.isEmpty)
        ? _emptyFeatures()
        : _fc([
            for (final leg in legs)
              if (leg.line.length >= 2)
                feature(
                  'LineString',
                  _line(leg.line),
                  {
                    'kind': leg.walk ? 'walk' : 'ride',
                    'color': leg.color,
                  },
                ),
          ]);
    try {
      await c.setGeoJsonSource(kTransitSrc, data);
    } catch (_) {
      try {
        await c.addGeoJsonSource(kTransitSrc, data);
      } catch (_) {}
    }
  }

  Future<void> drawRoute(List<List<double>>? line) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final data = (line == null || line.length < 2)
        ? _emptyLine()
        : _fc([feature('LineString', _line(line))]);
    try {
      await c.setGeoJsonSource(kRouteSrc, data);
    } catch (_) {
      // v5.5 hardening: the source may be missing right after a style
      // reload raced the install — recreate it with the data directly.
      try {
        await c.addGeoJsonSource(kRouteSrc, data);
      } catch (_) {}
    }
  }

  String _jamSig = '';

  /// Slow parts painted over the route: line and level.
  /// Accidents, closures and works that lie on the route.
  Future<void> drawEvents(List<RoadEvent> events) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final data = _fc([
      for (final e in events)
        feature('Point', [e.lon, e.lat], {'k': e.kind.name}),
    ]);
    try {
      await c.setGeoJsonSource(kEventSrc, data);
    } catch (_) {
      if (events.isEmpty) return;
      try {
        for (final k in RoadEventKind.values) {
          await c.addImage('re-${k.name}', await MapExtras.signOf(k));
        }
        await c.addGeoJsonSource(kEventSrc, data);
        await c.addSymbolLayer(
          kEventSrc,
          'ov-event',
          const SymbolLayerProperties(
            iconImage: ['concat', 're-', ['get', 'k']],
            iconSize: [
              'interpolate', ['linear'], ['zoom'],
              7, kChipIconSize * 0.8, 14, kChipIconSize * 1.3,
            ],
            iconAllowOverlap: true,
          ),
          enableInteraction: false,
        );
      } catch (e) {
        DLog.w('traffic', 'event layer $e');
      }
    }
  }

  Future<void> drawJams(List<(List<List<double>>, int)> parts) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final sig = parts
        .map((p) => '${p.$2}${p.$1.first}${p.$1.length}')
        .join('|');
    if (sig == _jamSig) return;
    final data = _fc([
      for (final (l, level) in parts)
        feature('LineString', _line(l), {'v': level}),
    ]);
    try {
      await c.setGeoJsonSource(kJamSrc, data);
      _jamSig = sig;
    } catch (_) {
      if (parts.isEmpty) return;
      try {
        await c.addGeoJsonSource(kJamSrc, data);
        await c.addLineLayer(
          kJamSrc,
          'ov-jam',
          const LineLayerProperties(
            lineColor: MapExtras.flowColour,
            lineWidth: ['interpolate', ['linear'], ['zoom'], 6, 3, 12, 4.5, 17, 9],
            lineCap: 'round',
            lineJoin: 'round',
          ),
          belowLayerId: 'ov-route-traveled',
          enableInteraction: false,
        );
        _jamSig = sig;
      } catch (e) {
        DLog.w('traffic', 'jam layer $e');
      }
    }
  }

  Future<void> drawTraveled(List<List<double>> line) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    if (line.isEmpty) await c.setGeoJsonSource(kTailSrc, _emptyLine());
    await c.setGeoJsonSource(
      kTraveledSrc,
      line.length < 2
          ? _emptyLine()
          : _fc([feature('LineString', _line(line))]),
    );
  }

  Future<void> setPins({
    List<List<double>>? points,
    List<String>? icons,
  }) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    if (points == null || points.isEmpty) {
      await c.setGeoJsonSource(kPinSrc, _emptyFeatures());
      return;
    }
    final feats = <Map<String, dynamic>>[];
    for (var i = 0; i < points.length; i++) {
      feats.add(
        feature('Point', _xy(points[i]), {
          'icon': icons?[i] ?? 'lux-pin-drop',
          'anchor': icons?[i] == 'lux-pin-start' ? 'center' : 'bottom',
        }),
      );
    }
    await c.setGeoJsonSource(kPinSrc, _fc(feats));
  }

  /// Places of one kind found by a search, nearest first; replayed after a
  /// style reload.
  List<LuxPlace> _foundPlaces = const [];
  ({String icon, String color, String halo})? _foundLook;
  int _chosen = -1;

  Future<void> setFound(List<LuxPlace> places,
      {required String icon, required String color, required String halo}) async {
    _foundPlaces = places;
    _foundLook = (icon: icon, color: color, halo: halo);
    _chosen = -1;
    await _pushFound();
  }

  Future<void> clearFound() async {
    _foundLook = null;
    _foundPlaces = const [];
    _chosen = -1;
    await _pushFound();
  }

  Future<void> _pushFound() async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final look = _foundLook;
    try {
      await c.setGeoJsonSource(
          kFoundSrc,
          _fc([
            if (look != null)
              for (final (i, p) in _foundPlaces.indexed)
                if (i != _chosen)
                  feature('Point', _xy([p.lat, p.lon]), {
                    'icon': look.icon,
                    'name': p.name,
                    'color': look.color,
                    'halo': look.halo,
                    'rank': i,
                  }),
          ]));
    } catch (_) {}
  }

  ({double lat, double lon, String name, String chip, bool dark, bool plain})?
      _mark;
  int _markGen = 0;

  /// Every picture has its own name: the map keeps the one it has seen.
  String _markIcon = '';
  double _markSize = 0;

  /// Grows the chip of a place into a large one over its spot.
  Future<void> markPlace(LuxPlace p, String chip,
      {required bool dark, bool plain = false}) async {
    final gen = ++_markGen;
    _mark = (
      lat: p.lat, lon: p.lon, name: p.name,
      chip: chip, dark: dark, plain: plain,
    );
    _markSize = 0;
    await _markImage();
    if (gen != _markGen) return;
    final i = _foundPlaces.indexWhere((e) => e.lat == p.lat && e.lon == p.lon);
    if (i >= 0) {
      _chosen = i;
      unawaited(_pushFound());
    }
    await _swell(gen, 1, 400, const Cubic(0.3, 1.7, 0.5, 1));
  }

  Future<void> unmarkPlace() async {
    if (_mark == null) return;
    final gen = ++_markGen;
    if (_chosen >= 0) {
      _chosen = -1;
      unawaited(_pushFound());
    }
    await _swell(gen, 0, 170, Curves.easeIn);
    if (gen != _markGen) return;
    _mark = null;
    await _pushMark();
  }

  Future<void> _swell(int gen, double to, int ms, Curve curve) async {
    final from = _markSize;
    final clock = Stopwatch()..start();
    while (gen == _markGen) {
      final t = math.min(1.0, clock.elapsedMilliseconds / ms);
      _markSize = from + (to - from) * curve.transform(t);
      await _pushMark();
      if (t >= 1) return;
      await Future<void>.delayed(const Duration(milliseconds: 26));
    }
  }

  Future<void> _markImage() async {
    final c = _c, m = _mark;
    if (c == null || m == null || !_styleReady) return;
    try {
      final photo = await extras.sightPhoto(m.lat, m.lon);
      _markIcon = photo == null
          ? 'big-${m.chip}-${m.dark}-${m.plain}'
          : 'big-${m.lat},${m.lon}';
      await c.addImage(
          _markIcon,
          await chosenPng(m.chip,
              dark: m.dark, plain: m.plain, photo: photo));
    } catch (_) {}
  }

  Future<void> _pushMark() async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final m = _mark;
    final full = 56 *
        ui.PlatformDispatcher.instance.views.first.devicePixelRatio /
        kChosenDisc;
    try {
      await c.setGeoJsonSource(
          kChosenSrc,
          _fc([
            if (m != null)
              feature('Point', _xy([m.lat, m.lon]), {
                'icon': _markIcon,
                'name': _markSize > 0.6 ? m.name : '',
                'ink': m.dark ? '#FFFFFF' : '#1C222B',
                'halo': m.dark ? '#12161E' : '#FFFFFF',
                'size': math.max(0.01, _markSize * full),
              }),
          ]));
    } catch (_) {}
  }

  /// Shows every point, with room for what covers the map.
  Future<void> fitPoints(List<List<double>> pts,
      {double top = 130, double bottom = 380, double side = 56}) async {
    if (pts.length == 1) {
      await _c?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(pts[0][0], pts[0][1]), 16),
          duration: const Duration(milliseconds: 850));
      return;
    }
    await fitLine(pts, top: top, bottom: bottom, side: side);
  }

  /// The last favorites push, kept so a style reload can replay it.
  /// Null until the UI pushes the saved places for the first time.
  List<LuxPlace>? _favs;

  /// Pictures the current style already has.
  final Set<String> _favImages = {};
  bool _favDark = false;

  /// Home and work come with their kinds, everything else is a favorite.
  Future<void> setFavorites(List<LuxPlace> places) async {
    _favs = places;
    await _pushFavorites();
  }

  Future<void> _pushFavorites() async {
    final c = _c;
    final favs = _favs;
    if (c == null || !_styleReady || favs == null) return;
    Future<void> image(String key, Future<Uint8List> Function() png) async {
      if (!_favImages.add(key)) return;
      try {
        await c.addImage(key, await png());
      } catch (_) {
        _favImages.remove(key);
      }
    }

    final feats = <Map<String, dynamic>>[];
    for (final p in favs) {
      final own = p.kind == 'home' || p.kind == 'work';
      final icon = own ? 'lux-${p.kind}' : 'lux-fav-${p.colorIdx}-${p.icon}';
      final name = own ? '' : 'lux-favname-$_favDark-${p.name}';
      if (!own) {
        await image(icon, () => favPinPng(p));
        await image(name, () => favNamePng(p.name, dark: _favDark));
      }
      feats.add(feature('Point', _xy([p.lat, p.lon]), {
        'icon': icon,
        'name': name,
        'rank': own ? 10 : 5,
      }));
    }
    if (c != _c || !identical(favs, _favs)) return;
    await c.setGeoJsonSource(
        kFavSrc, feats.isEmpty ? _emptyFeatures() : _fc(feats));
  }

  Future<void> showSelection(double lat, double lon) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    _selPoint = [lon, lat];
    await c.setGeoJsonSource(
      kSelSrc,
      _fc([feature('Point', _selPoint, {'r': 15, 'o': 0.22})]),
    );
  }

  Future<void> clearSelection() async {
    _stopPulse();
    final c = _c;
    if (c == null || !_styleReady) return;
    await c.setGeoJsonSource(kSelSrc, _emptyPoint());
  }

  List<double> _selPoint = const [];

  void _stopPulse() {
    _pulse?.cancel();
    _pulse = null;
  }

  /// Buildings mode (flat / 3D / off) applied to the live map.
  Future<void> applyBuildingsMode(BuildingsMode mode) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final extrusion = mode == BuildingsMode.threeD;
    final flat = mode != BuildingsMode.off;
    try {
      await c.setLayerVisibility('building-3d', extrusion);
    } catch (_) {}
    try {
      await c.setLayerVisibility('building', flat);
    } catch (_) {}
  }

  /// v5.5: roadworks / closures along the active route (amber dots).
  Future<void> setIncidents(List<List<double>> points) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final data = points.isEmpty
        ? _emptyFeatures()
        : _fc([
            for (final p in points) feature('Point', _xy(p)),
          ]);
    try {
      await c.setGeoJsonSource(kIncSrc, data);
    } catch (_) {
      try {
        await c.addGeoJsonSource(kIncSrc, data);
      } catch (_) {}
    }
  }

  /// v5.8: fixed speed cameras found around the route (OSM) — drawn as red
  /// badges. The symbol layer survives style reloads via [restoreCams].
  List<List<double>> _lastCams = const [];

  Future<void> setCameras(List<List<double>> points) async {
    _lastCams = points;
    final c = _c;
    if (c == null || !_styleReady) return;
    final data = points.isEmpty
        ? _emptyFeatures()
        : _fc([
            for (final p in points) feature('Point', _xy(p)),
          ]);
    try {
      await c.setGeoJsonSource(kCamSrc, data);
    } catch (_) {
      try {
        await c.addGeoJsonSource(kCamSrc, data);
      } catch (_) {}
    }
  }

  /// Re-apply after a style reload.
  Future<void> restoreCams() => setCameras(_lastCams);

  // ── Hit testing ───────────────────────────────────────────────────────
  Future<PickedFeature?> pickPoi(
    Offset screenPoint,
    double lat,
    double lon,
  ) async {
    final c = _c;
    if (c == null || !_styleReady || !_vector || _poiLayers.isEmpty) {
      return null;
    }
    try {
      if (!await MapGate.I.ready()) return null;
      var feats = await c.queryRenderedFeatures(
        math.Point<double>(screenPoint.dx, screenPoint.dy),
        [..._poiLayers, ...extras.tapLayers],
        null,
      );
      if (feats.isEmpty) {
        // A dot is smaller than a finger.
        final r = 9 * ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
        feats = await c.queryRenderedFeaturesInRect(
            Rect.fromCircle(center: screenPoint, radius: r),
            const ['poi-dots'],
            null);
      }
      if (feats.isEmpty) return null;
      // Prefer features that actually carry a human-readable name.
      dynamic best = feats.first;
      var bestName = '';
      for (final f in feats) {
        final props = (f['properties'] as Map?)?.cast<String, dynamic>() ?? {};
        final n = (props['name'] ?? props['name:ru'] ?? props['name:latin'] ?? '')
            as String;
        if (n.trim().isNotEmpty) {
          best = f;
          bestName = n;
          break;
        }
      }
      if (bestName.isEmpty) return null;
      return _toPicked(best, lat, lon);
    } catch (_) {
      return null;
    }
  }

  PickedFeature _toPicked(dynamic f, double lat, double lon) {
    final props = (f['properties'] as Map?)?.cast<String, dynamic>() ?? {};
    final geo = f['geometry'] as Map?;
    final coords = geo?['coordinates'] as List?;
    final name = (props['name'] ?? props['name:ru'] ?? props['name:latin'] ?? '')
        as String;
    final cls = (props['subclass'] ?? props['class'] ?? '') as String;
    return PickedFeature(
      name.isEmpty ? cls : name,
      cls,
      (coords != null && coords.length >= 2)
          ? (coords[1] as num).toDouble()
          : lat,
      (coords != null && coords.length >= 2)
          ? (coords[0] as num).toDouble()
          : lon,
      cls: '${props['class'] ?? ''}',
    );
  }

  /// The flat footprints the user can tap. Works on every vector theme:
  /// hosted Liberty exposes them via our `lux-building-flat` overlay, the
  /// premium recolors via the uncapped `building` layer. The extrusion is
  /// queried too so 3D-mode taps still resolve.
  static const List<String> _inlineBuildingLayers = [
    'building',
    'building-3d',
  ];

  /// Hit-tests the building layers at [screenPoint]; returns the footprint
  /// ring ([lat, lon] pairs), its centroid and whatever metadata the tiles
  /// carry (render height / name). null → no building under the finger.
  Future<BuildingPick?> pickBuilding(
    Offset screenPoint,
    double lat,
    double lon,
  ) async {
    final c = _c;
    if (c == null || !_styleReady || !_vector) return null;
    const layers = _inlineBuildingLayers;
    try {
      if (!await MapGate.I.ready()) return null;
      final feats = await c.queryRenderedFeatures(
        math.Point<double>(screenPoint.dx, screenPoint.dy),
        layers,
        null,
      );
      for (final f in feats) {
        final geo = f['geometry'] as Map?;
        if (geo == null) continue;
        final ring = _outerRing(geo);
        if (ring.length < 3) continue;
        final props =
            (f['properties'] as Map?)?.cast<String, dynamic>() ?? {};
        final height = (props['render_height'] as num?)?.toDouble();
        final name = (props['name'] ?? '') as String;
        return BuildingPick(
          ring: ring,
          lat: lat,
          lon: lon,
          heightM: (height != null && height > 1) ? height : null,
          name: name.trim().isEmpty ? null : name.trim(),
        );
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Extracts the outer ring of a Polygon/MultiPolygon returned by
  /// queryRenderedFeatures and converts it to [lat, lon] pairs.
  static List<List<double>> _outerRing(Map geo) {
    final type = geo['type'] as String? ?? '';
    final coords = geo['coordinates'] as List?;
    if (coords == null || coords.isEmpty) return const [];
    dynamic polygon = coords;
    if (type == 'MultiPolygon') {
      polygon = coords.first;
    }
    if (polygon is! List || polygon.isEmpty) return const [];
    final ring0 = polygon.first;
    if (ring0 is! List) return const [];
    final out = <List<double>>[];
    for (final p in ring0) {
      if (p is List && p.length >= 2) {
        out.add([(p[1] as num).toDouble(), (p[0] as num).toDouble()]);
      }
    }
    return out;
  }

  /// Lights the picked footprint up in the theme accent (fill + outline).
  Future<void> highlightBuilding(List<List<double>> ring) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final data = _fc([
      feature(
        'Polygon',
        [ring.map(_xy).toList()],
        const {},
      ),
    ]);
    try {
      await c.setGeoJsonSource(kBldSrc, data);
    } catch (_) {
      try {
        await c.addGeoJsonSource(kBldSrc, data);
      } catch (_) {}
    }
  }

  /// Clears the building highlight.
  Future<void> clearBuildingHighlight() async {
    final c = _c;
    if (c == null || !_styleReady) return;
    try {
      await c.setGeoJsonSource(kBldSrc, _emptyPolygon());
    } catch (_) {}
  }

  // ── Camera ────────────────────────────────────────────────────────────
  Future<void> fitLine(
    List<List<double>> line, {
    double top = 130,
    double bottom = 350,
    double side = 48,
  }) async {
    final c = _c;
    if (c == null || line.length < 2) return;
    // Bounds with uneven margins would move the map's own middle for good.
    final v = ui.PlatformDispatcher.instance.views.first;
    await overview(line, v.physicalSize / v.devicePixelRatio,
        top: top, bottom: bottom, side: side);
  }

  /// The whole line from straight above, north up, inside a view of [size].
  Future<void> overview(
    List<List<double>> line,
    ui.Size size, {
    double top = 190,
    double bottom = 230,
    double side = 44,
  }) async {
    final c = _c;
    if (c == null || line.length < 2) return;
    double my(double lat) =>
        0.5 -
        math.log(math.tan(math.pi / 4 + lat * math.pi / 360)) / (2 * math.pi);
    double mx(double lon) => lon / 360 + 0.5;
    var x0 = 1.0, x1 = 0.0, y0 = 1.0, y1 = 0.0;
    for (final p in line) {
      final x = mx(p[1]), y = my(p[0]);
      x0 = math.min(x0, x);
      x1 = math.max(x1, x);
      y0 = math.min(y0, y);
      y1 = math.max(y1, y);
    }
    final w = math.max(50, size.width - 2 * side);
    final h = math.max(50, size.height - top - bottom);
    final world = math.min(w / math.max(x1 - x0, 1e-9),
        h / math.max(y1 - y0, 1e-9));
    final zoom = (math.log(world / 512) / math.ln2).clamp(2.0, 16.5);
    final scale = 512 * math.pow(2, zoom);
    final cx = (x0 + x1) / 2;
    final cy = (y0 + y1) / 2 + (bottom - top) / 2 / scale;
    final lat = 360 / math.pi * math.atan(math.exp((0.5 - cy) * 2 * math.pi)) -
        90;
    await c.animateCamera(
      CameraUpdate.newCameraPosition(CameraPosition(
        target: LatLng(lat, (cx - 0.5) * 360),
        zoom: zoom,
      )),
      duration: const Duration(milliseconds: 900),
    );
  }

  Future<void> zoomTo(double zoom, {Duration duration = const Duration(milliseconds: 600)}) async {
    final c = _c;
    if (c == null) return;
    try {
      final pos = c.cameraPosition;
      await c.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: pos!.target, zoom: zoom),
        ),
        duration: duration,
      );
    } catch (_) {}
  }

  Future<void> moveTo(LatLng target, {double? zoom, Duration duration = const Duration(milliseconds: 700)}) async {
    final c = _c;
    if (c == null) return;
    final cur = c.cameraPosition;
    await c.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: target,
          zoom: zoom ?? cur?.zoom ?? 14,
          bearing: cur?.bearing ?? 0,
          tilt: cur?.tilt ?? 0,
        ),
      ),
      duration: duration,
    );
  }

  Future<void> navFollow(double lat, double lon, double bearing) async {
    final c = _c;
    if (c == null) return;
    await c.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: LatLng(lat, lon),
          zoom: 17.2,
          bearing: bearing,
          tilt: 38,
        ),
      ),
      duration: const Duration(milliseconds: 450),
    );
  }

  Future<void> disposeEngine() async {
    _pulse?.cancel();
    _c = null;
  }
}
