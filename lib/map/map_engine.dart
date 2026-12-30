/// Map engine: the life of a style, the layers of the app over it (route,
/// pins, found places) and camera work.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'gl/gl.dart';

import '../core/app_state.dart';
import '../core/geo_math.dart' show bearingDeg;
import '../core/suncalc.dart' show sunPlace;
import '../core/dlog.dart';
import '../core/strings.dart';
import '../places/place_text.dart' show pt;
import '../places/street_cover.dart';
import '../places/street_coverage.dart';
import '../places/street_photos.dart';
import 'carto/place_translit.dart';
import '../places/traffic.dart';
import 'carto/carto_palette.dart';
import 'carto/carto_style.dart' show kCartoPoiLayers, kChipIconSize;
import 'map_extras.dart';
import 'map_gate.dart';
import 'over_map.dart';
import 'poi_chips.dart';
import 'sprites.dart';
import 'style_pack.dart';

const String kRouteSrc = 'lux-route';

/// The 3D houses, over the roads; the route lies under them. Missing, it goes on top.
const String _belowHouses = 'building-3d';
const String kTraveledSrc = 'lux-traveled';
const String kTurnSrc = 'lux-turn';
const String kSelSrc = 'lux-sel';
const String kPinSrc = 'lux-pins';
const String kFoundSrc = 'lux-found';
const String kChosenSrc = 'lux-chosen';
const String kFavSrc = 'lux-favs';
const String kCarSrc = 'lux-car';
const String kIncSrc = 'lux-inc';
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
  bool _styleReady = false, _dark = false, _plain = false;
  Timer? _pulse;
  String _cachedSig = '';
  String _cachedDoc = '';

  /// A new map starts with nothing of ours on it.
  void attach(MapLibreMapController c) {
    _c = c;
    _styleReady = false;
    extras.attach(c);
  }

  late final MapExtras extras = MapExtras(calm);

  /// The user and the chosen place, drawn over the map.
  final OverMap over = OverMap();
  MapLibreMapController? get view => _c;

  bool get ready => _c != null && _styleReady;

  bool _streetOn = false;
  int _streetGen = 0;
  String _streetShown = '';

  /// Street coverage: thin lines along the roads that have photos.
  Future<void> setStreetLayer(bool on) async {
    _streetOn = on;
    final c = _c;
    if (c == null || !_styleReady) return;
    try {
      await c.setLayerVisibility('cover-line', on);
    } catch (_) {}
    if (on) await _fillStreet();
  }

  Future<void> _addStreet(MapLibreMapController c) async {
    _streetShown = '';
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
    );
    await c.setLayerVisibility('cover-line', _streetOn);
  }

  /// Fetches the coverage tiles in view, nearest to the centre first, and
  /// shows each one as it arrives.
  Future<void> _fillStreet() async {
    final c = _c, cam = cameraPosition;
    if (c == null || cam == null || !_streetOn) return;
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

  /// Where a point is on the map view, in logical pixels.
  Offset? project(double lat, double lon) => _c?.map.toScreen(LatLng(lat, lon));

  Future<LatLng?> toLatLng(Offset px) async {
    final c = _c;
    if (c == null) return null;
    try {
      return await c.toLatLng(math.Point<double>(px.dx, px.dy));
    } catch (_) {
      return null;
    }
  }

  CameraPosition? get cameraPosition => _c?.cameraPosition;
  final Stopwatch _still = Stopwatch()..start();
  bool get moving => _still.elapsedMilliseconds < 220;

  /// Waits until the map has stopped, so that heavy work costs no frames.
  Future<void> calm() async {
    final t = Stopwatch()..start();
    while (moving && t.elapsedMilliseconds < 12000) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  }

  /// Stands the pegman on a point as part of the map itself.
  Future<bool> showPegman(LatLng at, Uint8List png) async {
    final c = _c;
    if (c == null || !_styleReady) return false;
    final data = _fc([
      feature('Point', [at.longitude, at.latitude]),
    ]);
    try {
      await c.addImage('pegman', png);
      await c.setGeoJsonSource('pegman', data);
      return true;
    } catch (e) {
      DLog.w('pegman', 'pin failed $e');
      return false;
    }
  }

  static Future<void> _addPegman(MapLibreMapController c) async {
    await c.addGeoJsonSource('pegman', _emptyFeatures());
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
      );
  }

  Future<void> hidePegman() async {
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

  /// The document for the current settings.
  String styleJson(AppState state) {
    final sig =
        '${state.renderedStyle.name}|${S.current.languageCode}';
    if (sig == _cachedSig && _cachedDoc.isNotEmpty) return _cachedDoc;
    _cachedSig = sig;
    return _cachedDoc = styleFor(state.renderedStyle);
  }

  /// Puts the layers of the app into a new style and shows it. It must not
  /// throw: one broken piece may not take the map with it.
  Future<void> onStyleLoaded(AppState state) async {
    final c = _c;
    if (c == null) return;
    _styleReady = true;
    _jamSig = '';
    final style = state.renderedStyle;
    _dark = style.isDark;
    _plain = style.plain;
    Future<void> add(String what, Future<void> Function() step) async {
      try {
        await step();
      } catch (e) {
        DLog.w('map', 'install $what $e');
      }
    }

    await add('sprites', () => registerSprites((name, bytes) async {
          if (!name.contains('-puck-') && !name.contains('-pin-')) return c.addImage(name, bytes);
          final codec = await ui.instantiateImageCodec(bytes);
          over.pictures[name] = (await codec.getNextFrame()).image;
        }, state.effectiveTheme.primary));
    await add('chips', () async => (await chipImages()).forEach(c.addPicture));
    await add('overlays', () => _installOverlays(state));
    await add('street', () => _addStreet(c));
    await add('jams', () => _addJams(c));
    await add('events', () => _addEvents(c));
    await add('pegman', () => _addPegman(c));
    await add('extras', () => extras.build(style.isDark, style.plain));
    await _pushFound();
    await _markImage();
    await _pushMark();
    await applyBuildingsMode(state.shownBuildings);
    await applySmall(state.smallIcons);
    if (_sun != null) c.engine.setLight(_sun);
    if (_shade != null) c.engine.setTranslate('building-shade', _shade);
    if (!identical(c, _c)) return;
    c.commit();
    if (_streetOn) unawaited(_fillStreet());
    unawaited(extras.afterStyle());
    placeNames.onStyleLoaded(cartoStyle: true, lang: S.current.languageCode);
    placeNames.schedule(c);
  }

  /// Transliterated place labels for the carto styles.
  final PlaceTranslit placeNames = PlaceTranslit();

  /// Camera moving: hold back label work.
  void onCameraMove() {
    _still.reset();
    placeNames.cancel();
  }

  /// Camera settled: refresh labels that depend on loaded tiles.
  void onCameraIdle() {
    final c = _c;
    if (c != null && _styleReady) placeNames.schedule(c);
    if (_streetOn) _fillStreet();
    unawaited(_houses());
    unawaited(extras.refresh());
  }

  /// Where the register knows the houses, the basemap keeps its numbers to
  /// itself: both would write each one twice.
  Future<void> _houses({bool again = true}) async {
    final c = _c;
    if (c == null || !_styleReady || (cameraPosition?.zoom ?? 0) < 16.6) return;
    try {
      final all = await c.querySourceFeatures('register', 'adresses', (_) => true);
      await c.setLayerVisibility('house-number', all.length < 5);
      if (again && all.isEmpty) {
        Timer(const Duration(milliseconds: 1500), () => unawaited(_houses(again: false)));
      }
    } catch (_) {}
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

  static Map<String, dynamic> _emptyLine() => _fc(const []);
  static Map<String, dynamic> _emptyPoint() =>
      _fc(const []);
  static Map<String, dynamic> _emptyPolygon() => _fc(const []);
  static Map<String, dynamic> _emptyFeatures() => _fc(const []);

  static Map<String, dynamic> _fc(List<Map<String, dynamic>> features) => {
        'type': 'FeatureCollection',
        'features': features,
      };

  // ── Overlay layers ─────────────────────────────────────────────────────
  Future<void> _installOverlays(AppState state) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final t = state.effectiveTheme;
    final lightMap = !state.renderedStyle.isDark;
    final routeLineHex = lightMap ? '#1E78FF' : '#3FA8FF';
    final routeCasingHex = lightMap ? '#FFFFFF' : '#0E2440';
    _routeInk = Color(lightMap ? 0xFF1E78FF : 0xFF3FA8FF);
    _routeRim = Color(lightMap ? 0xFFFFFFFF : 0xFF0E2440);
    final traveledHex = lightMap ? '#9AA6B8' : '#5E6B80';

    over.tailColor = Color(int.parse('FF${traveledHex.substring(1)}', radix: 16));

    // One failing layer must not take the others with it.
    Future<void> add(String what, Future<void> Function() step) async {
      try {
        await step();
      } catch (e) {
        DLog.w('map', 'overlay $what $e');
      }
    }

    await add('src route', () => c.addGeoJsonSource(kRouteSrc, _emptyLine(), keep: true));
    await add('src traveled', () => c.addGeoJsonSource(kTraveledSrc, _emptyLine(), keep: true));
    await add('src sel', () => c.addGeoJsonSource(kSelSrc, _emptyPoint(), keep: true));
    await add('src found', () => c.addGeoJsonSource(kFoundSrc, _emptyFeatures()));
    await add('src chosen', () => c.addGeoJsonSource(kChosenSrc, _emptyFeatures()));
    await add('src pins', () => c.addGeoJsonSource(kPinSrc, _emptyFeatures(), keep: true));
    await add('src favs', () => c.addGeoJsonSource(kFavSrc, _emptyFeatures()));
    await add('src car', () => c.addGeoJsonSource(kCarSrc, _emptyFeatures()));
    await add('src incidents', () => c.addGeoJsonSource(kIncSrc, _emptyFeatures(), keep: true));
    await add('src transit', () => c.addGeoJsonSource(kTransitSrc, _emptyFeatures(), keep: true));
    await add('src cams', () => c.addGeoJsonSource(kCamSrc, _emptyFeatures(), keep: true));
    await add('src bldsel', () => c.addGeoJsonSource(kBldSrc, _emptyPolygon(), keep: true));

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
        // Under the 3D houses, so a house in front hides the line.
        belowLayerId: _belowHouses,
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
        belowLayerId: _belowHouses,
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
        belowLayerId: _belowHouses,
      ),
    );

    await add('layer turn', () async {
      final edge = Color.lerp(Color(int.parse('FF${routeLineHex.substring(1)}', radix: 16)), Colors.black, 0.35)!;
      await c.addImage('turn-head', await turnHeadPng(edge));
      await c.addGeoJsonSource(kTurnSrc, _emptyFeatures());
      final edgeHex = colorToHex(edge);
      await c.addLineLayer(
        kTurnSrc,
        'ov-turn-casing',
        LineLayerProperties(
          lineColor: edgeHex,
          lineWidth: const ['interpolate', ['linear'], ['zoom'], 15, 5.5, 17, 9],
          lineJoin: 'round',
          lineCap: 'butt',
        ),
        belowLayerId: _belowHouses,
        filter: ['==', ['geometry-type'], 'LineString'],
        minzoom: 15,
      );
      await c.addLineLayer(
        kTurnSrc,
        'ov-turn',
        const LineLayerProperties(
          lineColor: '#FFFFFF',
          lineWidth: ['interpolate', ['linear'], ['zoom'], 15, 3, 17, 5.4],
          lineJoin: 'round',
          lineCap: 'butt',
        ),
        belowLayerId: _belowHouses,
        filter: ['==', ['geometry-type'], 'LineString'],
        minzoom: 15,
      );
      await c.addSymbolLayer(
        kTurnSrc,
        'ov-turn-head',
        const SymbolLayerProperties(
          iconImage: 'turn-head',
          iconSize: ['interpolate', ['linear'], ['zoom'], 15, 0.6, 17, 1.05],
          iconRotate: ['get', 'b'],
          iconRotationAlignment: 'map',
          iconPitchAlignment: 'map',
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
        ),
        belowLayerId: _belowHouses,
        filter: ['==', ['geometry-type'], 'Point'],
        minzoom: 15,
      );
    });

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
      ),
    );

    await add(
      'layer found',
      () => c.addSymbolLayer(
        kFoundSrc,
        'ov-found',
        const SymbolLayerProperties(
          iconImage: ['get', 'icon'],
          iconSize: 1.1,
          iconColor: ['get', 'disc'],
          iconHaloColor: ['get', 'rim'],
          iconHaloWidth: 1.3,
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
      ),
    );
    await add(
      'layer chosen',
      () => c.addSymbolLayer(
        kChosenSrc,
        'ov-chosen',
        const SymbolLayerProperties(
          // Room for the picture drawn over the map.
          iconImage: 'ov-room',
          iconSize: 1,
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
      ),
    );
    await add(
      'layer pins',
      () => c.addSymbolLayer(
        kPinSrc,
        'ov-pins',
        SymbolLayerProperties(
          // Only the room; the pins themselves are drawn over the map.
          iconImage: 'ov-room',
          iconSize: 0.5,
          iconAnchor: 'bottom',
          iconAllowOverlap: true,
        ),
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
      ),
    );
    // The parked car lies on the road; its tag stands over it. Both are
    // drawn each frame like the pins, so they never trail the map.
    await add(
      'layer car',
      () => c.addSymbolLayer(
        kCarSrc,
        'ov-car',
        const SymbolLayerProperties(
          iconImage: 'lux-car-parked',
          iconSize: ['interpolate', ['linear'], ['zoom'], 11, 0.6, 17, 1.2],
          iconRotate: ['get', 'b'],
          iconRotationAlignment: 'map',
          iconPitchAlignment: 'map',
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
        ),
      ),
    );
    await add(
      'layer car tag',
      () => c.addSymbolLayer(
        kCarSrc,
        'ov-car-tag',
        const SymbolLayerProperties(
          iconImage: ['get', 't'],
          iconSize: 1,
          iconAnchor: 'bottom',
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
        ),
        minzoom: 13,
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
      ),
    );
    await add('room', () async => c.addPicture('ov-room', await _room()));
    _favImages.clear();
    _favDark = !lightMap;
    await add('favs reapply', _pushFavorites);
    await add('car reapply', _pushCar);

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
      ),
    );
  }

  /// A clear picture as large as that of a chosen place.
  static Future<VmapImage> _room() async {
    final r = ui.PictureRecorder();
    Canvas(r);
    return VmapImage(await r.endRecording().toImage(6, 8), pixelRatio: 6 / 58);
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

  int _drawing = 0;
  Color _routeInk = const Color(0xFF3FA8FF), _routeRim = const Color(0xFF0E2440);

  /// Draws a new route from its start to its end; the map takes it over
  /// once it is whole.
  Future<void> growRoute(List<List<double>> line) async {
    if (line.length < 2 || _c == null || !_styleReady) return drawRoute(line);
    await drawRoute(null);
    final mine = _drawing;
    await over.grow([for (final p in line) LatLng(p[0], p[1])],
        color: _routeInk, casing: _routeRim);
    if (mine != _drawing) return;
    await _putRoute(line);
    // The map needs a moment to cut the line into its tiles.
    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (mine == _drawing) over.dropGrow();
  }

  /// The route from the user onwards: the way behind leaves the map.
  Future<void> trimRoute(List<List<double>> ahead) =>
      ahead.length < 2 ? Future.value() : _putRoute(ahead);

  Future<void> drawRoute(List<List<double>>? line) {
    _drawing++;
    over.dropGrow();
    return _putRoute(line);
  }

  Future<void> _putRoute(List<List<double>>? line) async {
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

  /// Accidents, closures and works that lie on the route.
  Future<void> drawEvents(List<RoadEvent> events) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final data = _fc([
      for (final e in events)
        feature('Point', [e.lon, e.lat], {'k': e.kind.name}),
    ]);
    await c.setGeoJsonSource(kEventSrc, data);
  }

  static Future<void> _addEvents(MapLibreMapController c) async {
    for (final k in RoadEventKind.values) {
      await c.addImage('re-${k.name}', await MapExtras.signOf(k), shrink: 0.45);
    }
    await c.addGeoJsonSource(kEventSrc, _emptyFeatures());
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
    );
  }

  static Future<void> _addJams(MapLibreMapController c) async {
    await c.addGeoJsonSource(kJamSrc, _emptyFeatures());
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
    );
  }

  /// Slow parts painted over the route: line and level.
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
    await c.setGeoJsonSource(kJamSrc, data);
    _jamSig = sig;
  }

  Future<void> drawTraveled(List<List<double>> line) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    if (line.isEmpty) over.clearTail();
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
    over.pins = [
      for (final (i, p) in (points ?? const <List<double>>[]).indexed)
        (LatLng(p[0], p[1]), icons?[i] ?? 'lux-pin-drop'),
    ];
    final c = _c;
    if (c == null || !_styleReady) return;
    if (points == null || points.isEmpty) {
      await c.setGeoJsonSource(kPinSrc, _emptyFeatures());
      return;
    }
    final feats = <Map<String, dynamic>>[];
    for (var i = 0; i < points.length; i++) {
      feats.add(
        feature('Point', _xy(points[i])),
      );
    }
    await c.setGeoJsonSource(kPinSrc, _fc(feats));
  }

  /// Places of one kind found by a search, nearest first; replayed after a
  /// style reload.
  List<LuxPlace> _foundPlaces = const [];
  String? _foundChip;
  int _chosen = -1;

  Future<void> setFound(List<LuxPlace> places, {required String chip}) async {
    _foundPlaces = places;
    _foundChip = chip;
    _chosen = -1;
    await _pushFound();
  }

  Future<void> clearFound() async {
    _foundChip = null;
    _foundPlaces = const [];
    _chosen = -1;
    await _pushFound();
  }

  Future<void> _pushFound() async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final chip = _foundChip;
    final p0 = CartoPalette.of(dark: _dark, plain: _plain);
    try {
      await c.setGeoJsonSource(
          kFoundSrc,
          _fc([
            if (chip != null)
              for (final (i, p) in _foundPlaces.indexed)
                if (i != _chosen)
                  feature('Point', _xy([p.lat, p.lon]), {
                    'icon': chip,
                    'name': p.name,
                    'disc': p0.chipDisc(chip),
                    'rim': p0.rim,
                    'color': p0.chipText(chip),
                    'halo': p0.halo,
                    'rank': i,
                  }),
          ]));
    } catch (_) {}
  }

  ({double lat, double lon, String name, String chip})? _mark;
  int _markGen = 0;

  /// Grows the chip of a place into a large one over its spot.
  Future<void> markPlace(LuxPlace p, String chip) async {
    final gen = ++_markGen;
    _mark = (lat: p.lat, lon: p.lon, name: p.name, chip: chip);
    over.chosenSize = 0;
    await _markImage();
    if (gen != _markGen) return;
    final i = _foundPlaces.indexWhere((e) => e.lat == p.lat && e.lon == p.lon);
    if (i >= 0) {
      _chosen = i;
      unawaited(_pushFound());
    }
    unawaited(_pushMark());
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

  Future<void> _swell(int gen, double to, int ms, Curve curve) {
    final from = over.chosenSize;
    final done = Completer<void>();
    late final Ticker t;
    t = Ticker((at) {
      final k = math.min(1.0, at.inMicroseconds / 1000 / ms);
      final gone = gen != _markGen;
      if (!gone) over.chosenSize = from + (to - from) * curve.transform(k);
      if (!gone && k < 1) return;
      t.dispose();
      done.complete();
    });
    t.start();
    return done.future;
  }

  Future<void> _markImage() async {
    final m = _mark;
    if (m == null) return;
    try {
      final photo = await extras.sightPhoto(m.lat, m.lon);
      final png = await chosenPng(m.chip, dark: _dark, plain: _plain, photo: photo);
      final codec = await ui.instantiateImageCodec(png);
      over.showChosen((await codec.getNextFrame()).image, LatLng(m.lat, m.lon));
    } catch (_) {}
  }

  /// The name of the chosen place, for which the map makes room.
  Future<void> _pushMark() async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final m = _mark;
    try {
      await c.setGeoJsonSource(
          kChosenSrc,
          _fc([
            if (m != null)
              feature('Point', _xy([m.lat, m.lon]), {
                'name': m.name,
                'ink': _dark ? '#FFFFFF' : '#1C222B',
                'halo': _dark ? '#12161E' : '#FFFFFF',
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

  ({double lat, double lon, double heading})? _car;

  /// The parked car on the map, or none while one drives it.
  Future<void> showCar(({double lat, double lon, double heading})? car) async {
    _car = car;
    await _pushCar();
  }

  Future<void> _pushCar() async {
    final c = _c, car = _car;
    if (c == null || !_styleReady) return;
    final name = pt('myCar'), tag = 'lux-car-tag-$name';
    if (car != null) {
      for (final (key, png) in [
        ('lux-car-parked', parkedCarPng),
        (tag, () => carTagPng(name)),
      ]) {
        if (!_favImages.add(key)) continue;
        try {
          await c.addImage(key, await png());
        } catch (_) {
          _favImages.remove(key);
        }
      }
    }
    if (c != _c || !identical(car, _car)) return;
    await c.setGeoJsonSource(
        kCarSrc,
        car == null
            ? _emptyFeatures()
            : _fc([feature('Point', _xy([car.lat, car.lon]), {'b': car.heading, 't': tag})]));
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

  /// Small park icons and dashed footpaths on or off.
  Map<String, Object>? _sun;
  Object? _shade;

  /// Lights the houses from where the sun stands over [lat], [lon]: warm and
  /// low in the morning and evening, white at noon, the theme's own at night.
  /// Off gives the style's own light back.
  bool _sunOn = false;

  void applySun(bool on, double lat, double lon, [DateTime? at]) {
    _sunOn = on;
    final when = at ?? DateTime.now();
    _sun = on ? sunLight(when, lat, lon) : null;
    _shade = on ? sunShade(when, lat, lon) : null;
    _c?.engine
      ?..setLight(_sun)
      ..setTranslate('building-shade', _shade);
    unawaited(_showReal());
  }

  /// The ground shade of the houses cast away from the sun, longer when it
  /// is low; null at night.
  static Object? sunShade(DateTime at, double lat, double lon) {
    final s = sunPlace(at, lat, lon);
    if (s.altitude < 3) return null;
    final f = (1 / math.tan(s.altitude * math.pi / 180)).clamp(0.5, 2.4);
    final a = s.azimuth * math.pi / 180;
    final dx = -math.sin(a) * f, dy = math.cos(a) * f;
    List<double> at2(double k) => [dx * k, dy * k];
    return ['interpolate', ['linear'], ['zoom'], 15.5, ['literal', at2(3)], 19, ['literal', at2(18)]];
  }

  static Map<String, Object>? sunLight(DateTime at, double lat, double lon) {
    final s = sunPlace(at, lat, lon);
    final up = s.altitude;
    if (up < -2) return null;
    final low = (1 - (up / 25).clamp(0.0, 1.0)).toDouble();
    String mix(int a, int b) => (a + (b - a) * low).round().toRadixString(16).padLeft(2, '0');
    return {
      'anchor': 'map',
      'position': [1.15, s.azimuth, (90 - up).clamp(18.0, 66.0)],
      'color': '#ff${mix(255, 236)}${mix(255, 208)}',
      'intensity': 0.4 - 0.12 * low,
    };
  }

  Future<void> applySmall(bool on) async {
    final c = _c;
    if (c == null) return;
    try {
      await c.setLayerVisibility('poi-small', on);
    } catch (_) {}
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
    _mode = mode;
    await _showReal();
  }

  BuildingsMode _mode = BuildingsMode.flat;

  /// The turn ahead drawn on the road as a white arrow; [line] holds
  /// [lat, lon] pairs ending at its head. Empty takes it away.
  Future<void> showTurn(List<List<double>> line) async {
    final c = _c;
    if (c == null || !_styleReady) return;
    Object data = _emptyFeatures();
    if (line.length >= 2) {
      final a = line[line.length - 2], b = line.last;
      final brg = bearingDeg(a[0], a[1], b[0], b[1]);
      data = _fc([
        feature('LineString', [for (final p in line) _xy(p)]),
        feature('Point', _xy(b), {'b': brg}),
      ]);
    }
    try {
      await c.setGeoJsonSource(kTurnSrc, data as Map<String, dynamic>);
    } catch (_) {}
  }

  /// The extras of the life-like look: forest, bridge and sun shades.
  Future<void> _showReal() async {
    final c = _c;
    if (c == null || !_styleReady) return;
    final real = _mode == BuildingsMode.threeD && _sunOn;
    for (final (id, on) in [
      ('building-shade', _mode == BuildingsMode.flat || (real && _shade != null)),
      ('bridge-shade', real),
    ]) {
      try {
        await c.setLayerVisibility(id, on);
      } catch (_) {}
    }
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
    if (c == null || !_styleReady) {
      return null;
    }
    try {
      if (!await MapGate.I.ready()) return null;
      var feats = await c.queryRenderedFeatures(
        math.Point<double>(screenPoint.dx, screenPoint.dy),
        [...kCartoPoiLayers, ...extras.tapLayers],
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
    if (c == null || !_styleReady) return null;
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
    over.dispose();
    _pulse?.cancel();
    _c = null;
  }
}
