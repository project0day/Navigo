import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/dlog.dart';
import '../places/air.dart';
import '../places/fires.dart';
import '../places/traffic.dart';
import 'carto/carto_style.dart';
import 'landmarks.dart';
import 'poi_chips.dart';
import 'transit_net.dart';

/// Optional layers over the basemap: transit lines, air quality and fires.
class MapExtras {
  MapExtras(this._calm);
  final Future<void> Function() _calm;

  static const _over = 'road-label';
  static const stopLayer = 'ln-rail-stops', _markLayer = 'lm-name';

  MapLibreMapController? _c;
  bool _ready = false, _dark = false;
  bool _lines = false, _air = false, _fire = false, _hidden = false;
  bool _flow = false;
  Timer? _tick;
  List<RoadEvent> _events = const [];
  final Set<String> _built = {};
  final Map<String, String> _shown = {};
  int _gen = 0;
  AirGrid? _grid;
  List<Fire> _fires = const [];

  /// Layers of ours that answer a tap like a basemap place.
  List<String> get tapLayers => [
        if (_ready && !_hidden) ...[
          if (_lines && _built.contains('rail')) stopLayer,
          if (_built.contains('marks')) _markLayer,
        ],
      ];

  void attach(MapLibreMapController c) {
    _c = c;
    _ready = false;
    _reset();
  }

  void _reset() {
    _gen++;
    _built.clear();
    _shown.clear();
    _grid = null;
  }

  Future<void> onStyle(bool dark) async {
    _dark = dark;
    _ready = true;
    _reset();
    await refresh();
  }

  void onStyleGone() {
    _ready = false;
    _reset();
  }

  Future<void> set({
    required bool lines,
    required bool air,
    required bool fire,
    required bool traffic,
    required bool hidden,
  }) async {
    _flow = traffic;
    _tick?.cancel();
    _tick = traffic && !hidden
        ? Timer.periodic(const Duration(minutes: 4), (_) => refresh())
        : null;
    _lines = lines;
    _air = air;
    _fire = fire;
    _hidden = hidden;
    await _show('rail', const ['ln-rail-case', 'ln-rail', stopLayer, 'ln-rail-ref'],
        lines && !hidden);
    await _show('bus', const ['ln-bus', 'ln-bus-ref'], lines && !hidden);
    await _show('air', const ['air-img', 'air-num'], air && !hidden);
    await _show('fire', const ['fire-dot'], fire && !hidden);
    await _show('marks', const [_markLayer], !hidden);
    await _show('flow', const ['tr-line', 'tr-event'], traffic && !hidden);
    await refresh();
  }

  Future<void> _show(String group, List<String> layers, bool on) async {
    final c = _c;
    if (c == null || !_ready || !_built.contains(group)) return;
    for (final l in layers) {
      try {
        await c.setLayerVisibility(l, on);
      } catch (_) {}
    }
  }

  /// Brings the layers up to date with the view.
  Future<void> refresh() async {
    final gen = ++_gen;
    final c = _c, cam = _c?.cameraPosition;
    if (c == null || cam == null || !_ready || _hidden) return;
    final marks = cam.zoom >= 10.6 && cam.zoom < 14.7;
    if (!_lines && !_air && !_fire && !_flow && !marks) return;
    final LatLngBounds b;
    try {
      b = await c.getVisibleRegion();
    } catch (_) {
      return;
    }
    if (gen != _gen) return;
    await Future.wait([
      if (marks) _marks(c, b, cam, gen),
      if (_lines && cam.zoom >= 11.2) _net(c, NetKind.rail, b, cam, gen),
      if (_lines && cam.zoom >= 14.2) _net(c, NetKind.bus, b, cam, gen),
      if (_air) _airView(c, b, gen),
      if (_fire) _fireView(c, cam, gen),
      if (_flow && cam.zoom >= 6.5) _flowView(c, b, cam, gen),
    ]);
  }

  static dynamic _byZoom(List<num> stops, [dynamic Function(num)? f]) => [
        'interpolate', ['linear'], ['zoom'],
        for (final (i, v) in stops.indexed) i.isEven ? v : f?.call(v) ?? v,
      ];

  static Map<String, dynamic> _fc(List<Map<String, dynamic>> f) =>
      {'type': 'FeatureCollection', 'features': f};

  static List<(int, int)> _tilesFor(LatLngBounds b, CameraPosition cam, int z) {
    final (x0, y0) =
        TransitNet.tileOf(b.northeast.latitude, b.southwest.longitude, z);
    final (x1, y1) =
        TransitNet.tileOf(b.southwest.latitude, b.northeast.longitude, z);
    final (cx, cy) =
        TransitNet.tileOf(cam.target.latitude, cam.target.longitude, z);
    int far((int, int) t) => (t.$1 - cx).abs() + (t.$2 - cy).abs();
    return ([
      for (var x = x0; x <= x1; x++)
        for (var y = y0; y <= y1; y++) (x, y),
    ]..sort((p, q) => far(p).compareTo(far(q))))
        .take(6)
        .toList();
  }

  // ── Landmarks ────────────────────────────────────────────────────────
  Future<void> _marks(MapLibreMapController c, LatLngBounds b,
      CameraPosition cam, int gen) async {
    final list = _tilesFor(b, cam, Landmarks.zoom);

    Future<void> draw() async {
      final got = [
        for (final t in list)
          if (Landmarks.I.peek(t.$1, t.$2) != null) t,
      ];
      final key = (got.map((g) => '$g').toList()..sort()).join();
      if (got.isEmpty || key == _shown['marks']) return;
      await _calm();
      if (gen != _gen || !_ready) return;
      try {
        if (_built.add('marks')) await _addMarks(c);
        await c.setGeoJsonSource(
          'lm',
          _fc([
            for (final t in got)
              for (final m in Landmarks.I.peek(t.$1, t.$2)!)
                {
                  'type': 'Feature',
                  'geometry': {
                    'type': 'Point',
                    'coordinates': [m.lon, m.lat],
                  },
                  'properties': {
                    'name': m.name,
                    'class': m.kind == 'park' ? 'park' : 'mall',
                    'z': m.from,
                    'w': -m.weight,
                  },
                },
          ]),
        );
        _shown['marks'] = key;
      } catch (e) {
        DLog.w('marks', 'layer failed $e');
      }
    }

    await draw();
    for (final (i, t) in list.indexed) {
      if (Landmarks.I.peek(t.$1, t.$2) != null) continue;
      await Landmarks.I.tile(t.$1, t.$2);
      if (gen != _gen || !_ready) return;
      if (i == 0) await draw();
    }
    await draw();
  }

  Future<void> _addMarks(MapLibreMapController c) async {
    final ink = landmarkInk(_dark);
    await c.addGeoJsonSource('lm', _fc(const []));
    await c.addSymbolLayer(
      'lm',
      _markLayer,
      SymbolLayerProperties(
        iconImage: ['match', ['get', 'class'], 'park', 'a-park', 'a-shop'],
        iconSize: _byZoom([11, kChipIconSize * 0.8, 13.5, kChipIconSize]),
        iconPadding: 8,
        textField: ['get', 'name'],
        textFont: ['literal', ['Noto Sans Bold']],
        textSize: _byZoom([11, 11, 14, 12.5]),
        textAnchor: 'left',
        textJustify: 'left',
        textOffset: ['literal', [1.2, 0]],
        textMaxWidth: 8,
        textLineHeight: 1.05,
        textPadding: 4,
        textOptional: false,
        textColor: ['match', ['get', 'class'], 'park', ink.park, ink.shop],
        textHaloColor: ink.halo,
        textHaloWidth: 1.6,
        symbolSortKey: ['get', 'w'],
      ),
      belowLayerId: 'place-suburb',
      minzoom: 10.6,
      // From here on the basemap has the names itself.
      maxzoom: 14.5,
      filter: ['>=', ['zoom'], ['get', 'z']],
      enableInteraction: false,
    );
  }

  // ── Transit lines ────────────────────────────────────────────────────
  Future<void> _net(MapLibreMapController c, NetKind k, LatLngBounds b,
      CameraPosition cam, int gen) async {
    final z = TransitNet.zoomOf(k);
    final list = _tilesFor(b, cam, z);

    Future<void> draw() async {
      final got = [
        for (final t in list)
          if (TransitNet.I.peek(k, t.$1, t.$2) case final n?) (t, n),
      ];
      final key = (got.map((g) => '${g.$1}').toList()..sort()).join();
      if (got.isEmpty || key == _shown[k.name]) return;
      final sw = Stopwatch()..start();
      final shape =
          await TransitNet.shape(k, [for (final g in got) g.$2]);
      await _calm();
      if (gen != _gen || !_ready) return;
      if (!_built.contains(k.name)) {
        _built.add(k.name);
        try {
          await (k == NetKind.rail ? _addRail(c) : _addBus(c));
        } catch (e) {
          DLog.w('lines', 'layer failed $e');
        }
      }
      try {
        await c.setGeoJsonSource('ln-${k.name}', _fc(shape.lines));
        if (k == NetKind.rail) {
          await c.setGeoJsonSource('ln-stops', _fc(shape.stops));
        }
        _shown[k.name] = key;
        DLog.w('lines', '${k.name} tiles=${got.length} '
            'lines=${shape.lines.length} stops=${shape.stops.length} '
            '${sw.elapsedMilliseconds}ms');
      } catch (_) {}
    }

    await draw();
    for (final (i, t) in list.indexed) {
      if (TransitNet.I.peek(k, t.$1, t.$2) != null) continue;
      await TransitNet.I.tile(k, t.$1, t.$2);
      if (gen != _gen || !_ready) return;
      if (i == 0) await draw();
    }
    await draw();
  }

  dynamic get _tone => ['get', _dark ? 'd' : 'c'];

  static const _width = [11, 1.1, 13, 2.1, 15, 3.2, 17, 4.6, 19, 6];

  Future<void> _addRail(MapLibreMapController c) async {
    await c.addGeoJsonSource('ln-rail', _fc(const []));
    await c.addGeoJsonSource('ln-stops', _fc(const []));
    final offset = _byZoom(
      [11, 1.5, 13, 2.7, 15, 4, 17, 5.6, 19, 7.2],
      (v) => ['*', ['get', 'o'], v],
    );
    final fade = _byZoom([11, 0, 11.7, 0.92]);
    await c.addLineLayer(
      'ln-rail',
      'ln-rail-case',
      LineLayerProperties(
        lineColor: _dark ? '#10151F' : '#FFFFFF',
        lineWidth: _byZoom(_width, (v) => v + 1.6),
        lineOffset: offset,
        lineOpacity: _byZoom([11, 0, 12, 0.75]),
        lineJoin: 'round',
        lineCap: 'round',
      ),
      belowLayerId: _over,
      minzoom: 11,
      enableInteraction: false,
    );
    await c.addLineLayer(
      'ln-rail',
      'ln-rail',
      LineLayerProperties(
        lineColor: _tone,
        lineWidth: _byZoom(_width),
        lineOffset: offset,
        lineOpacity: fade,
        lineJoin: 'round',
        lineCap: 'round',
      ),
      belowLayerId: _over,
      minzoom: 11,
      enableInteraction: false,
    );
    await c.addSymbolLayer(
      'ln-rail',
      'ln-rail-ref',
      _refs(_tone, ['get', 't'], 11.5),
      belowLayerId: _over,
      minzoom: 13.2,
      enableInteraction: false,
    );
    for (final (name, icon) in [
      ('tram', Symbols.tram_rounded),
      ('subway', Symbols.subway_rounded),
      ('station', Symbols.train_rounded),
    ]) {
      await c.addImage('ln-$name', await _badge(icon));
    }
    await c.addSymbolLayer(
      'ln-stops',
      stopLayer,
      SymbolLayerProperties(
        iconImage: ['concat', 'ln-', ['get', 'class']],
        iconSize: _byZoom([12, kChipIconSize * 0.5, 14, kChipIconSize * 0.72]),
        iconPadding: 1,
      ),
      belowLayerId: _over,
      // The basemap draws named stops from here on.
      minzoom: 12.3,
      maxzoom: 14,
      enableInteraction: false,
    );
  }

  Future<void> _addBus(MapLibreMapController c) async {
    await c.addGeoJsonSource('ln-bus', _fc(const []));
    final below = _built.contains('rail') ? 'ln-rail-case' : _over;
    await c.addLineLayer(
      'ln-bus',
      'ln-bus',
      LineLayerProperties(
        lineColor: _dark ? '#5FB3D9' : '#2F7FA8',
        lineWidth: _byZoom([14, 1, 16, 1.8, 18, 3]),
        lineOpacity: _byZoom([14, 0, 14.8, 0.6]),
        lineJoin: 'round',
        lineCap: 'round',
      ),
      belowLayerId: below,
      minzoom: 14,
      enableInteraction: false,
    );
    await c.addSymbolLayer(
      'ln-bus',
      'ln-bus-ref',
      _refs(_dark ? '#2C6E8C' : '#2F7FA8', '#FFFFFF', 10.5),
      belowLayerId: _over,
      minzoom: 15,
      enableInteraction: false,
    );
  }

  static SymbolLayerProperties _refs(dynamic back, dynamic ink, double size) =>
      SymbolLayerProperties(
        symbolPlacement: 'line',
        symbolSpacing: 240,
        textField: ['get', 'r'],
        textFont: ['literal', ['Noto Sans Bold']],
        textSize: size,
        textColor: ink,
        textHaloColor: back,
        textHaloWidth: 2.6,
        textPadding: 6,
        textRotationAlignment: 'viewport',
        textPitchAlignment: 'viewport',
      );

  static Future<Uint8List> _draw(
      void Function(Canvas c, double s) paint) async {
    final rec = ui.PictureRecorder();
    paint(Canvas(rec), kChipSrc);
    final img =
        await rec.endRecording().toImage(kChipSrc.toInt(), kChipSrc.toInt());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  static void _glyph(Canvas c, IconData icon, double s, double size, Color ink,
      [double dy = 0]) {
    final p = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: size,
          height: 1,
          color: ink,
          fontVariations: const [FontVariation('FILL', 1)],
        ),
      ),
    )..layout();
    p.paint(c, Offset((s - p.width) / 2, (s - p.height) / 2 + dy));
  }

  Future<Uint8List> _badge(IconData icon) => _draw((c, s) {
        RRect box(double k) => RRect.fromRectAndRadius(
            Rect.fromCircle(center: Offset(s / 2, s / 2), radius: s * k),
            Radius.circular(s * k * 0.55));
        c.drawRRect(box(0.46),
            Paint()..color = _dark ? const Color(0xFF10151F) : Colors.white);
        c.drawRRect(
            box(0.41),
            Paint()
              ..color =
                  _dark ? const Color(0xFFB9C6DA) : const Color(0xFF45566E));
        _glyph(c, icon, s, s * 0.62,
            _dark ? const Color(0xFF1B2230) : Colors.white);
      });

  // ── Air quality ──────────────────────────────────────────────────────
  Future<void> _airView(MapLibreMapController c, LatLngBounds b, int gen) async {
    final s = b.southwest.latitude, w = b.southwest.longitude;
    final n = b.northeast.latitude, e = b.northeast.longitude;
    if (e <= w) return;
    final g = AirService.gridFor(s, w, n, e);
    if (_grid?.id == g.id) return;
    if (!await AirService.I.fill(g)) {
      DLog.w('air', 'no data ${g.id}');
      return;
    }
    final img = await g.paint();
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    await _calm();
    if (gen != _gen || !_ready || png == null) return;
    final top = g.lat(g.rows - 1), left = g.lon(0);
    final low = g.lat(0), right = g.lon(g.cols - 1);
    final quad = LatLngQuad(
      topLeft: LatLng(top, left),
      topRight: LatLng(top, right),
      bottomRight: LatLng(low, right),
      bottomLeft: LatLng(low, left),
    );
    final bytes = png.buffer.asUint8List();
    final nums = _fc([
      for (var j = 0; j < g.rows; j++)
        for (var i = 0; i < g.cols; i++)
          {
            'type': 'Feature',
            'geometry': {
              'type': 'Point',
              'coordinates': [g.lon(i), g.lat(j)],
            },
            'properties': {
              'v': '${g.at(i, j).round()}',
              'c': _hex(AirService.band(g.at(i, j)).$1),
            },
          },
    ]);
    try {
      if (_built.add('air')) {
        final under = _built.contains('bus')
            ? 'ln-bus'
            : _built.contains('rail')
                ? 'ln-rail-case'
                : _over;
        await c.addImageSource('air-img', bytes, quad);
        await c.addRasterLayer(
          'air-img',
          'air-img',
          const RasterLayerProperties(
              rasterOpacity: 0.42, rasterFadeDuration: 0),
          belowLayerId: under,
        );
        await c.addGeoJsonSource('air-num', nums);
        await c.addSymbolLayer(
          'air-num',
          'air-num',
          const SymbolLayerProperties(
            textField: ['get', 'v'],
            textFont: ['literal', ['Noto Sans Bold']],
            textSize: 12,
            textColor: '#1B2230',
            textHaloColor: ['get', 'c'],
            textHaloWidth: 5,
            textPadding: 10,
          ),
          enableInteraction: false,
        );
      } else {
        await c.updateImageSource('air-img', bytes, quad);
        await c.setGeoJsonSource('air-num', nums);
      }
      _grid = g;
      if (!_air || _hidden) await _show('air', const ['air-img', 'air-num'], false);
    } catch (e) {
      DLog.w('air', 'layer failed $e');
    }
  }

  static String _hex(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  // ── Traffic ──────────────────────────────────────────────────────────
  static const flowColour = [
    'match', ['get', 'v'],
    1, '#F6A02D',
    2, '#E5402F',
    3, '#9C1B1F',
    '#45B36B',
  ];

  Future<List<String>> _roads(MapLibreMapController c) async {
    try {
      final got = await c.queryRenderedFeaturesInRect(
          const Rect.fromLTWH(0, 0, 4000, 4000), const ['road-shield'], null);
      return [
        for (final f in got)
          if (f case {'properties': {'ref': final String r}}) r,
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _flowView(MapLibreMapController c, LatLngBounds b,
      CameraPosition cam, int gen) async {
    final s = b.southwest.latitude, w = b.southwest.longitude;
    final n = b.northeast.latitude, e = b.northeast.longitude;
    final city = cam.zoom >= 10.5;
    final (flows, events) =
        await Traffic.I.inside(s, w, n, e, await _roads(c), city: city);
    if (gen != _gen || !_ready) return;
    final key = '$city|${flows.length}|${events.length}|'
        '${flows.fold(0, (a, f) => (a * 31 + f.level) & 0xFFFFFF)}|'
        '${events.fold(0.0, (a, v) => a + v.lat)}';
    if (key == _shown['flow']) return;
    final data = await _flowJson(flows, events);
    await _calm();
    if (gen != _gen || !_ready) return;
    try {
      if (_built.add('flow')) await _addFlow(c);
      await c.setGeoJsonSource('tr-line', data.$1);
      await c.setGeoJsonSource('tr-event', data.$2);
      _shown['flow'] = key;
      _events = events;
      if (!_flow || _hidden) {
        await _show('flow', const ['tr-line', 'tr-event'], false);
      }
      DLog.w('traffic', 'lines=${flows.length} events=${events.length}');
    } catch (e) {
      DLog.w('traffic', 'layer failed $e');
    }
  }

  static Future<(Map<String, dynamic>, Map<String, dynamic>)> _flowJson(
          List<RoadFlow> flows, List<RoadEvent> events) =>
      Isolate.run(() => (
            _fc([
              for (final f in flows)
                {
                  'type': 'Feature',
                  'geometry': {
                    'type': 'LineString',
                    'coordinates': [
                      for (var i = 0; i + 1 < f.line.length; i += 2)
                        [f.line[i + 1], f.line[i]],
                    ],
                  },
                  'properties': {'v': f.level, 'f': f.fine ? 1 : 0},
                },
            ]),
            _fc([
              for (final e in events)
                {
                  'type': 'Feature',
                  'geometry': {
                    'type': 'Point',
                    'coordinates': [e.lon, e.lat],
                  },
                  'properties': {'k': e.kind.name, 'p': e.kind.index},
                },
            ]),
          ));

  Future<void> _addFlow(MapLibreMapController c) async {
    for (final k in RoadEventKind.values) {
      final (icon, tint) = eventLook(k);
      await c.addImage('tr-${k.name}', await _sign(icon, tint));
    }
    await c.addGeoJsonSource('tr-line', _fc(const []));
    await c.addGeoJsonSource('tr-event', _fc(const []));
    await c.addLineLayer(
      'tr-line',
      'tr-line',
      LineLayerProperties(
        lineColor: flowColour,
        lineWidth: _byZoom([7, 1.4, 11, 2.2, 14, 3.6, 17, 6]),
        // Both directions of one road lie side by side.
        lineOffset: _byZoom(
          [9, 0.4, 13, 1.6, 17, 4],
          (v) => ['*', ['-', 1, ['get', 'f']], v],
        ),
        lineOpacity: ['match', ['get', 'v'], 0, 0.72, 0.95],
        lineSortKey: ['get', 'v'],
        lineCap: 'round',
        lineJoin: 'round',
      ),
      belowLayerId: _built.contains('bus')
          ? 'ln-bus'
          : _built.contains('rail')
              ? 'ln-rail-case'
              : _over,
      enableInteraction: false,
    );
    await c.addSymbolLayer(
      'tr-event',
      'tr-event',
      SymbolLayerProperties(
        iconImage: ['concat', 'tr-', ['get', 'k']],
        iconSize: _byZoom([7, kChipIconSize * 0.62, 12, kChipIconSize]),
        iconPadding: 1,
        symbolSortKey: ['get', 'p'],
      ),
      enableInteraction: false,
    );
  }

  static (IconData, Color) eventLook(RoadEventKind k) => switch (k) {
        RoadEventKind.accident => (
            Symbols.car_crash_rounded,
            const Color(0xFFD93A32)
          ),
        RoadEventKind.closed => (
            Symbols.block_rounded,
            const Color(0xFFB3261E)
          ),
        RoadEventKind.jam => (Symbols.traffic_rounded, const Color(0xFFE5702F)),
        RoadEventKind.hazard => (
            Symbols.warning_rounded,
            const Color(0xFFE09A1F)
          ),
        RoadEventKind.works => (
            Symbols.construction_rounded,
            const Color(0xFFC77700)
          ),
      };

  static Future<Uint8List> signOf(RoadEventKind k) {
    final (icon, tint) = eventLook(k);
    return _sign(icon, tint);
  }

  static Future<Uint8List> _sign(IconData icon, Color tint) =>
      _draw((c, s) {
        final o = Offset(s / 2, s / 2);
        c.drawCircle(o, s * 0.46, Paint()..color = Colors.white);
        c.drawCircle(o, s * 0.41, Paint()..color = tint);
        _glyph(c, icon, s, s * 0.56, Colors.white);
      });

  /// The road event within [reach] metres of a tap.
  RoadEvent? eventAt(double lat, double lon, double reach) {
    if (!_flow || _hidden || !_built.contains('flow')) return null;
    return _nearest(_events, lat, lon, reach, (e) => (e.lat, e.lon));
  }

  static T? _nearest<T>(List<T> all, double lat, double lon, double reach,
      (double, double) Function(T) at) {
    T? best;
    var bd = reach;
    final k = math.cos(lat * math.pi / 180);
    for (final f in all) {
      final (a, o) = at(f);
      final dy = (a - lat) * 111320, dx = (o - lon) * 111320 * k;
      final d = math.sqrt(dx * dx + dy * dy);
      if (d < bd) {
        bd = d;
        best = f;
      }
    }
    return best;
  }

  // ── Fires ────────────────────────────────────────────────────────────
  Future<void> _fireView(
      MapLibreMapController c, CameraPosition cam, int gen) async {
    final got = await FireService.I
        .around(cam.target.latitude, cam.target.longitude);
    if (got == null) {
      DLog.w('fire', 'no data');
      return;
    }
    if (gen != _gen || !_ready) return;
    final at = cam.target;
    final step = FireService.room(cam.zoom) / 2;
    final key = '${got.length}|${cam.zoom.floor()}|'
        '${(at.latitude / step).round()}|${(at.longitude / step).round()}';
    if (key == _shown['fire']) return;
    await _calm();
    if (gen != _gen || !_ready) return;
    final spots =
        FireService.near(got, at.latitude, at.longitude, cam.zoom);
    try {
      if (_built.add('fire')) {
        await c.addImage('fire-spot', await _flame());
        await c.addGeoJsonSource('fire', _fc(const []));
        await c.addSymbolLayer(
          'fire',
          'fire-dot',
          SymbolLayerProperties(
            iconImage: 'fire-spot',
            iconSize: [
              'interpolate', ['linear'], ['zoom'],
              4, _byPower(0.3, 0.55),
              9, _byPower(0.55, 1),
              14, _byPower(0.8, 1.4),
            ],
            iconAllowOverlap: true,
            iconIgnorePlacement: true,
            symbolSortKey: ['get', 'p'],
          ),
          filter: ['>=', ['zoom'], ['get', 'z']],
          enableInteraction: false,
        );
      }
      await c.setGeoJsonSource(
        'fire',
        _fc([
          for (final f in spots)
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [f.lon, f.lat],
              },
              'properties': {'p': f.power, 'z': f.from},
            },
        ]),
      );
      _fires = spots;
      _shown['fire'] = key;
      if (!_fire || _hidden) await _show('fire', const ['fire-dot'], false);
      DLog.w('fire', 'spots=${spots.length}/${got.length}');
    } catch (e) {
      DLog.w('fire', 'layer failed $e');
    }
  }

  static List<dynamic> _byPower(double a, double b) => [
        'interpolate', ['linear'], ['get', 'p'],
        1, kChipIconSize * a,
        80, kChipIconSize * b,
      ];

  static Future<Uint8List> _flame() => _draw((c, s) {
        final o = Offset(s / 2, s / 2);
        c.drawCircle(o, s * 0.46, Paint()..color = Colors.white);
        c.drawCircle(
          o,
          s * 0.41,
          Paint()
            ..shader = ui.Gradient.linear(Offset(0, s * 0.1),
                Offset(0, s * 0.9), const [Color(0xFFFF9A3D), Color(0xFFE23B2E)]),
        );
        _glyph(c, Symbols.local_fire_department_rounded, s, s * 0.6,
            Colors.white);
      });

  /// The fire within [reach] metres of a tap.
  Fire? fireAt(double lat, double lon, double reach) {
    if (!_fire || _hidden || !_built.contains('fire')) return null;
    final z = (_c?.cameraPosition?.zoom ?? 20).floor();
    return _nearest([for (final f in _fires) if (f.from <= z) f], lat, lon,
        reach, (f) => (f.lat, f.lon));
  }
}
