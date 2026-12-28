import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'gl/gl.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/dlog.dart';
import '../places/air.dart';
import '../places/fires.dart';
import '../places/live_traffic.dart';
import '../places/traffic.dart';
import '../places/wildfires.dart';
import '../route/route_track.dart';
import 'carto/amber_style.dart' show kAmberWide;
import 'carto/carto_palette.dart';
import 'carto/carto_style.dart';
import 'landmarks.dart';
import 'sights.dart';
import 'map_gate.dart';
import 'poi_chips.dart';
import '../places/doors.dart';
import '../core/strings.dart';
import '../route/road_signs.dart';
import 'street_bits.dart';
import 'tile_pool.dart';
import 'transit_net.dart';

/// Optional layers over the basemap: transit lines, air quality and fires.
class MapExtras {
  MapExtras(this._calm);
  final Future<void> Function() _calm;

  static const _over = 'road-label';
  static const stopLayer = 'ln-rail-stops', signLayer = 'ln-rail-signs';
  static const _markLayer = 'lm-name';

  /// Basemap stations that step back where one of ours has a sign.
  static final _chipLayers = [
    'poi-dots',
    ...kCartoPoiLayers.where((l) => l.startsWith('poi-')),
  ];
  static const _twins = ['poi-subway', 'poi-station'];
  List<String> _named = const [];

  MapLibreMapController? _c;
  bool _ready = false, _dark = false, _plain = false;
  bool _chips = true, _sights = true;
  bool _lines = false, _air = false, _fire = false, _hidden = false;
  bool _flow = false, _street = false;
  Timer? _tick;
  List<RoadEvent> _events = const [];
  final Set<String> _built = {};
  final Map<String, String> _shown = {};
  int _gen = 0;

  /// What each source holds: a new set makes the map lay it all out again.
  final Map<String, TilePool> _pools = {
    'bits': TilePool(16),
    NetKind.rail.name: TilePool(6),
    NetKind.bus.name: TilePool(9),
  };
  Future<void> _turn = Future.value();
  Map<String, RoadEvent> _pins = {};
  DateTime _pinsAt = DateTime(0), _flowAt = DateTime.now();
  int _pinsZoom = -1;
  bool _drawn = false;
  AirGrid? _grid;
  List<Fire> _fires = const [];
  List<Wildfire> _wild = const [];

  /// Layers of ours that answer a tap like a basemap place.
  List<String> get tapLayers => [
        if (_ready && !_hidden) ...[
          if (_lines && _built.contains('rail')) ...[signLayer, stopLayer],
          if (_built.contains('marks')) _markLayer,
          if (_built.contains('sights')) _sightLayer,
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
    for (final p in _pools.values) {
      p.clear();
    }
    _pins = {};
    _pinsZoom = -1;
    _drawn = false;
    _named = const [];
    _medals.clear();
    _grid = null;
  }

  /// Adds every layer to a style being put together, empty and mostly
  /// hidden: one added later would make the map load again.
  Future<void> build(bool dark, bool plain) async {
    final c = _c;
    if (c == null) return;
    _plain = plain;
    _dark = dark;
    _ready = true;
    _reset();
    Future<void> group(String name, Future<void> Function() add) async {
      _built.add(name);
      try {
        await add();
      } catch (e) {
        DLog.w('map', '$name $e');
      }
    }

    final ids = await c.getLayerIds();
    // Pictures from space have no drawn roads to put things on.
    final roads = ids.contains('road-minor') || ids.contains('street');
    if (ids.contains('road-minor')) _built.add('roads');
    _built.add('chips');
    if (roads) {
      await group('arrows', () => _addArrows(c));
      if (_street) await _widen(true);
    }
    await group('rail', () => _addRail(c));
    await group('bus', () => _addBus(c));
    if (roads) await group('bits', () => _addBits(c));
    await group('air', () => _addAir(c));
    await group('flow', () => _addFlow(c));
    await group('wild', () => _addWild(c));
    await group('fire', () => _addFire(c));
    await group('marks', () => _addMarks(c));
    await group('sights', () => _addSights(c));
    await group('tr-part', () => _addWay(c, 'tr-part', '#D93A32', 'tr-event'));
    await group('tr-way', () => _addWay(c, 'tr-way', '#6FA3EE', 'ov-route-casing'));
    await group('tr-door', () => _addDoor(c));
    await group('tr-signs', () => _addRouteSigns(c));
    await group('tr-ruler', () => _addWay(c, 'tr-ruler', '#2F6FE0', null));
    await group('tr-ruler-dots', () => _addRulerDots(c));
    await _own();
    await _showAll();
  }

  Future<void> afterStyle() => refresh();

  Future<void> set({
    bool chips = true,
    bool sights = true,
    required bool lines,
    required bool air,
    required bool fire,
    required bool traffic,
    required bool street,
    required bool hidden,
  }) async {
    _street = street;
    _flow = traffic;
    _tick?.cancel();
    _tick = traffic && !hidden
        ? Timer.periodic(const Duration(minutes: 4), (_) => refresh())
        : null;
    _chips = chips;
    _sights = sights;
    _lines = lines;
    _air = air;
    _fire = fire;
    _hidden = hidden;
    await _showAll();
    await _widen(street);
    await refresh();
  }

  Future<void> _showAll() async {
    final lines = _lines, hidden = _hidden, street = _street;
    await _show(
        'rail',
        const ['ln-rail-case', 'ln-rail', stopLayer, signLayer, 'ln-rail-ref'],
        lines && !hidden);
    await _hideTwins();
    await _show('bus', const ['ln-bus', 'ln-bus-ref'], lines && !hidden);
    await _show('air', const ['air-img', 'air-num'], _air && !hidden);
    await _show('fire', const ['fire-dot'], _fire && !hidden);
    await _show('wild', _wildLayers, _fire && !hidden);
    await _show('marks', const [_markLayer], _chips && !hidden);
    await _show('sights', const [_sightLayer], _sights && !hidden);
    await _show('chips', _chipLayers, _chips);
    await _show('flow', _flowLayers, _flow && !hidden);
    await _show('arrows', const ['st-arrow'], street && !hidden);
    await _show('bits', _bitLayers, street && !hidden);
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

  Future<void> _hideTwins() async {
    final c = _c;
    if (c == null || !_ready || !_built.contains('rail')) return;
    final names = _lines && !_hidden ? _named : const <String>[];
    for (final id in _twins) {
      c.mute(id, names);
    }
  }

  /// Brings the layers up to date with the view.
  Future<void> refresh() async {
    final gen = ++_gen;
    final c = _c, cam = _c?.cameraPosition;
    if (c == null || cam == null || !_ready || _hidden) return;
    if (!await MapGate.I.ready() || gen != _gen) return;
    final marks = _chips && cam.zoom >= 10.6 && cam.zoom < 14.7;
    final street = _street && cam.zoom >= 15;
    final sights = _sights && cam.zoom >= 11.3;
    if (!_lines && !_air && !_fire && !_flow && !marks && !street && !sights) {
      return;
    }
    final LatLngBounds b;
    try {
      b = await c.getVisibleRegion();
    } catch (_) {
      return;
    }
    if (gen != _gen) return;
    await Future.wait([
      if (marks) _marks(c, b, cam, gen),
      if (sights) _sightsView(c, b, cam, gen),
      if (street) _streetView(c, b, cam, gen),
      if (_lines && cam.zoom >= 11.2) _net(c, NetKind.rail, b, cam, gen),
      if (_lines && cam.zoom >= 14.2) _net(c, NetKind.bus, b, cam, gen),
      if (_air) _airView(c, b, gen),
      if (_fire) _wildView(c, gen),
      if (_fire && cam.zoom >= _heatFrom) _fireView(c, cam, gen),
      if (_flow && cam.zoom >= 6.5) _flowView(c, b, cam, gen),
    ]);
  }

  /// New data goes to a resting map, one source at a time.
  Future<void> _inTurn(int gen, Future<void> Function() job) {
    final next = _turn.then((_) async {
      await _calm();
      if (gen != _gen || !_ready) return;
      await job();
      await Future<void>.delayed(const Duration(milliseconds: 120));
    });
    _turn = next.catchError((_) {});
    return next;
  }

  static dynamic _byZoom(List<Object> stops, [dynamic Function(num)? f]) => [
        'interpolate', ['linear'], ['zoom'],
        for (final (i, v) in stops.indexed) i.isEven ? v : f?.call(v as num) ?? v,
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

  // ── Sights ───────────────────────────────────────────────────────────
  static const _sightLayer = 'sg-medals';

  /// Those whose picture is on the map, with the zoom they show from.
  final Map<String, (Sight, double)> _medals = {};

  Future<void> _sightsView(MapLibreMapController c, LatLngBounds b,
      CameraPosition cam, int gen) async {
    final lang = S.current.languageCode;
    final high = b.northeast.latitude - b.southwest.latitude;
    final broad = b.northeast.longitude - b.southwest.longitude;
    bool seen(Sight s, double pad) =>
        s.lat > b.southwest.latitude - high * pad &&
        s.lat < b.northeast.latitude + high * pad &&
        s.lon > b.southwest.longitude - broad * pad &&
        s.lon < b.northeast.longitude + broad * pad;
    void show(Sight s, double from, ui.Image medal) {
      c.addPicture('sg-${s.id}',
          VmapImage(medal, pixelRatio: MapLibreMapController.dpr));
      _medals[s.id] = (s, from);
    }

    for (final t in _tilesFor(b, cam, Sights.zoom).take(4)) {
      final all = Sights.I.peek(t.$1, t.$2, lang) ??
          await Sights.I.tile(t.$1, t.$2, lang);
      if (gen != _gen || !_ready) return;
      if (all == null) continue;
      final want = [
        for (final (i, s) in all.indexed)
          if (seen(s, 0.5) &&
              s.from(i) <= cam.zoom + 0.3 &&
              !_medals.containsKey(s.id))
            (s, s.from(i)),
      ].take(28).toList();
      if (want.isEmpty) continue;
      _dropFar(c, cam);
      // What the phone has comes up at once and together.
      final kept = await Future.wait([for (final (s, _) in want) Sights.I.kept(s)]);
      if (gen != _gen || !_ready) return;
      final missing = <(Sight, double)>[];
      for (final (i, medal) in kept.indexed) {
        final (s, from) = want[i];
        if (medal != null) {
          show(s, from, medal);
        } else if (seen(s, 0.15)) {
          missing.add((s, from));
        }
      }
      if (kept.any((m) => m != null)) await _drawSights(c);
      var fresh = 0;
      for (final (s, from) in missing.take(24)) {
        final medal = await Sights.I.medal(s);
        if (gen != _gen || !_ready) return;
        if (medal == null) continue;
        await _calm();
        if (gen != _gen || !_ready) return;
        show(s, from, medal);
        // The first ones at once, the rest by the handful.
        if (++fresh == 2 || fresh % 6 == 0) await _drawSights(c);
      }
      if (fresh > 0) await _drawSights(c);
    }
  }

  /// Keeps the photos nearest to the middle and gives up the rest.
  void _dropFar(MapLibreMapController c, CameraPosition cam) {
    if (_medals.length <= 56) return;
    double off(Sight s) {
      final y = s.lat - cam.target.latitude;
      final x = (s.lon - cam.target.longitude) * math.cos(s.lat * math.pi / 180);
      return x * x + y * y;
    }

    final far = _medals.values.map((m) => m.$1).toList()
      ..sort((a, b) => off(b).compareTo(off(a)));
    final gone = far.take(_medals.length - 32).map((s) => s.id).toList();
    gone.forEach(_medals.remove);
    c.dropPictures([for (final id in gone) 'sg-$id']);
  }

  Future<void> _drawSights(MapLibreMapController c) async {
    try {
      await c.setGeoJsonSource(
        'sg',
        _fc([
          for (final (s, from) in _medals.values)
            _dot(s.lat, s.lon, {
              'name': s.name,
              'class': 'attraction',
              'icon': 'sg-${s.id}',
              'z': from,
              'w': -s.fame,
            }),
        ]),
      );
    } catch (e) {
      DLog.w('sights', 'layer failed $e');
    }
  }

  Future<void> _addSights(MapLibreMapController c) async {
    final k = _dpr / kMedalPx;
    List<Object> under(double y) => ['literal', [0, y]];
    await c.addGeoJsonSource('sg', _fc(const []));
    await c.addSymbolLayer(
      'sg',
      _sightLayer,
      SymbolLayerProperties(
        iconImage: ['get', 'icon'],
        iconSize: _byZoom([11.5, 28 * k, 14, 38 * k, 16, 50 * k, 18, 62 * k]),
        iconPadding: 4,
        textField: ['get', 'name'],
        textFont: ['literal', ['Noto Sans Bold']],
        textSize: _byZoom([11.5, 10.5, 14, 11.5, 17, 13]),
        textAnchor: 'top',
        textOffset: _byZoom([
          11.5, under(1.4), 14, under(1.7), 16, under(2.05), 18, under(2.45), //
        ]),
        textMaxWidth: 8,
        textLineHeight: 1.05,
        textPadding: 3,
        textOptional: true,
        textColor: _dark ? '#FFFFFF' : '#1C222B',
        textHaloColor: _dark ? '#12161E' : '#FFFFFF',
        textHaloWidth: 1.6,
        symbolSortKey: ['get', 'w'],
      ),
      belowLayerId: 'place-suburb',
      minzoom: 11.3,
      filter: ['>=', ['zoom'], ['get', 'z']],
    );
  }

  /// The picture of the sight at this very spot, if one is on the map.
  Future<Uint8List?> sightPhoto(double lat, double lon) async {
    for (final (s, _) in _medals.values) {
      if ((s.lat - lat).abs() < 5e-5 && (s.lon - lon).abs() < 5e-5) {
        return Sights.I.picture(s);
      }
    }
    return null;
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
                    'class': m.kind == 'park' || m.kind == 'hospital'
                        ? m.kind
                        : 'mall',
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
    final ink = landmarkInk(_dark, _plain);
    final p = CartoPalette.of(dark: _dark, plain: _plain);
    await c.addGeoJsonSource('lm', _fc(const []));
    await c.addSymbolLayer(
      'lm',
      _markLayer,
      SymbolLayerProperties(
        iconImage: [
          'match', ['get', 'class'],
          'park', 'a-park', 'hospital', 'a-hospital', 'a-shop',
        ],
        iconSize: _byZoom([11, 0.8, 13.5, 1]),
        iconColor: [
          'match', ['get', 'class'],
          'park', p.chipDisc('a-park'),
          'hospital', p.chipDisc('a-hospital'), p.chipDisc('a-shop'),
        ],
        iconHaloColor: p.rim,
        iconHaloWidth: 1.3,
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
        textColor: [
          'match', ['get', 'class'],
          'park', ink.park, 'hospital', p.chipText('a-hospital'), ink.shop,
        ],
        textHaloColor: ink.halo,
        textHaloWidth: 1.6,
        symbolSortKey: ['get', 'w'],
      ),
      belowLayerId: 'place-suburb',
      minzoom: 10.6,
      // From here on the basemap has the names itself.
      maxzoom: 14.5,
      filter: [
        'all',
        ['>=', ['zoom'], ['get', 'z']],
        ['any', ['!=', ['get', 'class'], 'hospital'], ['<', ['zoom'], 13.4]],
      ],
    );
  }

  // ── Street details ───────────────────────────────────────────────────
  static const _bitLayers = ['st-zebra', 'st-light'];
  Timer? _bitsLater;

  static double get _dpr =>
      ui.PlatformDispatcher.instance.views.first.devicePixelRatio;

  Future<void> _streetView(MapLibreMapController c, LatLngBounds b,
      CameraPosition cam, int gen) async {
    if (!_built.contains('bits')) return;
    if (cam.zoom < 16.2) return;
    final list = _tilesFor(b, cam, StreetBits.zoom);

    Future<void> draw() async {
      final pool = _pools['bits']!;
      final view = [
        for (final t in list)
          if (StreetBits.I.peek(t.$1, t.$2) != null) (t, false),
      ];
      if (view.isEmpty || pool.covers(view)) return;
      await _inTurn(gen, () async {
        final got = [
          for (final t in pool.plus(view))
            if (StreetBits.I.peek(t.$1, t.$2) case final l?) (t, l),
        ];
        try {
          await c.setGeoJsonSource(
            'st-bits',
            _fc([
              for (final (_, l) in got)
                for (final s in l)
                  {
                    'type': 'Feature',
                    'geometry': {
                      'type': 'Point',
                      'coordinates': [s.lon, s.lat],
                    },
                    'properties': {'k': s.kind.name, 'a': s.turn, 'c': s.road},
                  },
            ]),
          );
          pool.hold([for (final g in got) (g.$1, false)]);
          DLog.w('street', 'tiles=${got.length} '
              'bits=${got.fold(0, (n, g) => n + g.$2.length)}');
        } catch (e) {
          DLog.w('street', 'layer failed $e');
        }
      });
    }

    await draw();
    _bitsLater?.cancel();
    final full = await StreetBits.I.load(list);
    if (gen != _gen || !_ready) return;
    await draw();
    if (full) return;
    DLog.w('street', 'no data');
    // Free servers are often busy: asked again while the map stands still.
    _bitsLater = Timer(const Duration(seconds: 65), () {
      if (gen == _gen && _ready) unawaited(refresh());
    });
  }

  /// Streets near their real width close up, or as the basemap has them.
  Future<void> _widen(bool on) async {
    final c = _c;
    if (c == null || !_ready || !_built.contains('roads')) return;
    if (_built.contains('wide') == on) return;
    on ? _built.add('wide') : _built.remove('wide');
    for (final MapEntry(key: id, value: plain) in kRoadWidths.entries) {
      final w = [
        ...plain.take(on ? plain.length - 2 : plain.length),
        if (on) ...kRoadWide[id.substring(5)]!,
      ];
      dynamic width(double Function(double) f) => [
            'interpolate', ['exponential', 1.5], ['zoom'],
            for (final (i, v) in w.indexed) i.isEven ? v : f(v),
          ];
      try {
        final ink = roadInk(id, _dark, on, _plain);
        // Whatever is left out here falls back to plain black lines.
        LineLayerProperties line(Object colour, dynamic w) =>
            LineLayerProperties(
              lineColor: colour,
              lineWidth: w,
              lineCap: 'round',
              lineJoin: 'round',
            );
        await c.setLayerProperties(id, line(ink.fill, width((v) => v)));
        if (ink.edge case final edge?) {
          await c.setLayerProperties(
              '$id-casing', line(edge, width(on && _plain ? roadKerb : roadCasing)));
        }
      } catch (e) {
        DLog.w('street', 'width $id $e');
      }
    }
  }

  Future<void> _addArrows(MapLibreMapController c) async {
    await c.addImage('st-arrow', await _draw(_paintArrow), shrink: 0.33);
    await c.addSymbolLayer(
      'openmaptiles',
      'st-arrow',
      SymbolLayerProperties(
        symbolPlacement: 'line',
        // Copies double with every zoom and are all worked on, seen or not.
        symbolSpacing: _byZoom([16, 170, 17, 260, 18, 420, 19, 700, 20, 1000]),
        iconImage: 'st-arrow',
        iconSize: _byZoom([15.5, 0.11, 17, 0.17, 19, 0.3]),
        iconRotate: ['case', ['==', ['get', 'oneway'], -1], 180, 0],
        iconRotationAlignment: 'map',
        iconPitchAlignment: 'map',
        iconPadding: 2,
        iconOpacity: _byZoom([15.6, 0, 16, 0.9]),
      ),
      sourceLayer: 'transportation',
      belowLayerId: _over,
      minzoom: 15.6,
      filter: [
        'all',
        ['in', ['get', 'oneway'], ['literal', [1, -1]]],
        isOneOf(['get', 'class'],
            ['minor', 'tertiary', 'secondary', 'primary', 'trunk']),
        ['!=', ['coalesce', ['get', 'brunnel'], ''], 'tunnel'],
      ],
    );
  }

  void _paintArrow(Canvas c, double s) {
    final m = s / 2;
    final path = Path()
      ..moveTo(s * 0.1, m - s * 0.07)
      ..lineTo(s * 0.52, m - s * 0.07)
      ..lineTo(s * 0.52, m - s * 0.24)
      ..lineTo(s * 0.92, m)
      ..lineTo(s * 0.52, m + s * 0.24)
      ..lineTo(s * 0.52, m + s * 0.07)
      ..lineTo(s * 0.1, m + s * 0.07)
      ..close();
    c.drawPath(path,
        Paint()
          ..color = _plain
              ? (_dark ? const Color(0xFF8497B0) : const Color(0xFF5A6C80))
              : _dark
                  ? const Color(0xFFA9B8D0)
                  : const Color(0xFF6D7A8F));
  }

  static const _stripes = {'zb-s': 4, 'zb-m': 6, 'zb-l': 8};

  Future<void> _addBits(MapLibreMapController c) async {
    for (final MapEntry(key: id, value: n) in _stripes.entries) {
      await c.addImage(id, await _zebra(n));
    }
    await c.addImage('st-light', await _lamp(), shrink: 0.33);
    await c.addImage('st-stop', await _draw(_paintStop), shrink: 0.33);
    await c.addGeoJsonSource('st-bits', _fc(const []));
    // The picture is as wide as the road under it at every zoom.
    final k = _dpr / kChipSrc * 0.94;
    dynamic wide(int at) => [
          'match', ['get', 'c'],
          for (final MapEntry(key: cls, value: w)
              in (CartoPalette.wide ? kAmberWide : kRoadWide).entries)
            ...[cls, w[w.indexOf(at.toDouble()) + 1] * k],
          0.1,
        ];
    await c.addSymbolLayer(
      'st-bits',
      'st-zebra',
      SymbolLayerProperties(
        iconImage: [
          'match', ['get', 'c'],
          ['service', 'minor'], 'zb-s',
          ['tertiary', 'secondary'], 'zb-m',
          'zb-l',
        ],
        iconSize: [
          'interpolate', ['exponential', 1.5], ['zoom'],
          16, wide(16), 17, wide(17), 18, wide(18), 20, wide(20), 21,
          wide(21),
        ],
        iconRotate: ['get', 'a'],
        iconRotationAlignment: 'map',
        iconPitchAlignment: 'map',
        iconAllowOverlap: true,
        iconIgnorePlacement: true,
        iconOpacity: _byZoom([16.3, 0, 16.8, 1]),
      ),
      belowLayerId: 'ln-bus',
      minzoom: 16.3,
      filter: ['==', ['get', 'k'], 'zebra'],
    );
    await c.addSymbolLayer(
      'st-bits',
      'st-light',
      SymbolLayerProperties(
        iconImage: ['concat', 'st-', ['get', 'k']],
        iconSize: _byZoom([16.6, 0.13, 17.5, 0.2, 19, 0.27]),
        iconPadding: 0,
        iconOpacity: _byZoom([16.6, 0, 17, 1]),
      ),
      belowLayerId: _over,
      minzoom: 16.6,
      filter: ['!=', ['get', 'k'], 'zebra'],
    );
  }

  static Future<Uint8List> _png(
      double w, double h, void Function(Canvas c) paint) async {
    final rec = ui.PictureRecorder();
    paint(Canvas(rec));
    final img = await rec.endRecording().toImage(w.round(), h.round());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data!.buffer.asUint8List();
  }

  Future<Uint8List> _zebra(int n) {
    const w = kChipSrc;
    // Stripe, gap, stripe: as deep as three and a half of them.
    final bar = w / (n * 2 - 1), h = bar * 5.5;
    return _png(w, h, (c) {
      final p = Paint()
        ..color = _plain
            ? (_dark ? const Color(0xFF86A0BB) : const Color(0xFFDFE6EE))
            : _dark
                ? const Color(0xFFCBD6E6)
                : Colors.white;
      for (var i = 0; i < n; i++) {
        c.drawRect(Rect.fromLTWH(i * bar * 2, 0, bar, h), p);
      }
    });
  }

  static void _paintStop(Canvas c, double s) {
    Path octagon(double r) => Path()
      ..addPolygon([
        for (var i = 0; i < 8; i++)
          Offset(s / 2 + r * math.cos((i + 0.5) * math.pi / 4),
              s / 2 + r * math.sin((i + 0.5) * math.pi / 4)),
      ], true);
    c
      ..drawPath(octagon(s * 0.48), Paint()..color = Colors.white)
      ..drawPath(octagon(s * 0.42), Paint()..color = const Color(0xFFD5322B));
    final word = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: 'STOP',
        style: TextStyle(
            fontSize: s * 0.27,
            height: 1,
            fontWeight: FontWeight.w800,
            color: Colors.white),
      ),
    )..layout();
    word.paint(c, Offset((s - word.width) / 2, (s - word.height) / 2));
  }

  static Future<Uint8List> _lamp() {
    const w = 92.0, h = kChipSrc;
    return _png(w, h, (c) {
      RRect box(double inset) => RRect.fromRectAndRadius(
          Rect.fromLTRB(inset, inset, w - inset, h - inset),
          Radius.circular(w / 2 - inset));
      c
        ..drawRRect(box(2), Paint()..color = Colors.white)
        ..drawRRect(box(10), Paint()..color = const Color(0xFF2B3442));
      for (final (i, tint) in const [
        Color(0xFFF0483E),
        Color(0xFFFFC02E),
        Color(0xFF37C46A),
      ].indexed) {
        c.drawCircle(
            Offset(w / 2, h / 2 + (i - 1) * 50), 20, Paint()..color = tint);
      }
    });
  }

  // ── Transit lines ────────────────────────────────────────────────────
  Future<void> _net(MapLibreMapController c, NetKind k, LatLngBounds b,
      CameraPosition cam, int gen) async {
    final z = TransitNet.zoomOf(k);
    final list = _tilesFor(b, cam, z);

    Future<void> draw() async {
      final pool = _pools[k.name]!;
      final view = [
        for (final t in list)
          if (TransitNet.I.peek(k, t.$1, t.$2) case final n?) (t, n.old),
      ];
      if (view.isEmpty || pool.covers(view)) return;
      final got = [
        for (final t in pool.plus(view))
          if (TransitNet.I.peek(k, t.$1, t.$2) case final n?) (t, n),
      ];
      final sw = Stopwatch()..start();
      final shape =
          await TransitNet.shape(k, [for (final g in got) g.$2]);
      await _inTurn(gen, () async {
        try {
          await c.setGeoJsonSource('ln-${k.name}', _fc(shape.lines));
          if (k == NetKind.rail) {
            await _addSigns(c, shape.stops);
            await c.setGeoJsonSource('ln-stops', _fc(shape.stops));
            // A new filter lays out the whole basemap again.
            if (!setEquals(_named.toSet(), shape.named.toSet())) {
              _named = shape.named;
              await _hideTwins();
            }
          }
          pool.hold([for (final g in got) (g.$1, g.$2.old)]);
          DLog.w('lines', '${k.name} tiles=${got.length} '
              'lines=${shape.lines.length} stops=${shape.stops.length} '
              '${sw.elapsedMilliseconds}ms');
        } catch (_) {}
      });
    }

    await draw();
    for (final (i, t) in list.indexed) {
      if (TransitNet.I.peek(k, t.$1, t.$2) case final n? when !n.old) continue;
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
    );
    await c.addSymbolLayer(
      'ln-rail',
      'ln-rail-ref',
      _refs(_tone, ['get', 't'], 11.5),
      belowLayerId: _over,
      minzoom: 13.2,
    );
    for (final (name, icon) in [
      ('tram', Symbols.tram_rounded),
      ('subway', Symbols.subway_rounded),
      ('station', Symbols.train_rounded),
    ]) {
      await c.addImage('ln-$name', await _badge(icon), shrink: 0.45);
    }
    await c.addSymbolLayer(
      'ln-stops',
      stopLayer,
      SymbolLayerProperties(
        iconImage: ['concat', 'ln-', ['get', 'class']],
        iconSize: _byZoom([12, kChipIconSize * 0.44, 14, kChipIconSize * 0.54]),
        iconPadding: 1,
      ),
      belowLayerId: _over,
      // The basemap draws named stops from here on.
      minzoom: 12.3,
      maxzoom: 14,
      filter: ['!', ['has', 'm']],
    );
    final ink = stationInk(_dark, _plain);
    await c.addSymbolLayer(
      'ln-stops',
      signLayer,
      SymbolLayerProperties(
        // From afar only the fast city trains, then every station.
        iconImage: [
          'step', ['zoom'],
          ['match', ['get', 'f'], ['rer', 's'], ['concat', 'sg-', ['get', 'f']], ''],
          12, ['concat', 'sg-', ['get', 'm']],
        ],
        iconSize: _byZoom([
          14.3, kChipIconSize * 0.475, 14.5, kChipIconSize * 0.58, //
          15, kChipIconSize * 0.58, 15.3, kChipIconSize * 0.85,
          16, kChipIconSize * 0.85, 16.3, kChipIconSize * 0.98,
        ]),
        iconPadding: 1,
        iconAllowOverlap: ['step', ['zoom'], false, 12, true],
        textField: ['step', ['zoom'], '', 14, ['get', 'name']],
        textFont: ['literal', ['Noto Sans Bold']],
        textSize: _byZoom([14, 11.5, 17, 13]),
        textOpacity: _byZoom([14.3, 0, 14.6, 1]),
        textVariableAnchor: ['literal', ['right', 'left', 'top', 'bottom']],
        textJustify: 'auto',
        textRadialOffset: _byZoom([
          15, ['case', ['<', ['get', 'w'], -1], 1.4, 0.8], //
          15.3, ['case', ['<', ['get', 'w'], -1], 2, 1.15],
        ]),
        textMaxWidth: 8,
        textLineHeight: 1.05,
        textPadding: 3,
        textOptional: true,
        textColor: ink.text,
        textHaloColor: ink.halo,
        textHaloWidth: 1.6,
        symbolSortKey: ['get', 'w'],
      ),
      // High enough to be placed before streets and shops.
      belowLayerId: 'place-suburb',
      minzoom: 11.6,
      filter: ['has', 'm'],
    );
  }

  /// One picture for every set of signs that meets at a station.
  Future<void> _addSigns(
      MapLibreMapController c, List<Map<String, dynamic>> stops) async {
    final sets = {
      for (final s in stops)
        if (s['properties'] case {'m': final String m, 'f': final String f}) ...[
          m,
          f,
        ],
    };
    for (final m in sets) {
      if (_built.add('sg-$m')) {
        await c.addImage('sg-$m', await _signs(m.split('-')), shrink: 0.45);
      }
    }
  }

  static Future<Uint8List> _signs(List<String> marks) async {
    const s = kChipSrc, step = s * 0.98;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    for (final (i, m) in marks.indexed) {
      c
        ..save()
        ..translate(step * i, 0);
      _paintSign(c, m, s);
      c.restore();
    }
    final img = await rec
        .endRecording()
        .toImage((step * (marks.length - 1) + s).round(), s.round());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data!.buffer.asUint8List();
  }

  static void _paintSign(Canvas c, String m, double s) {
    const dark = Color(0xFF1B2230);
    final (back, ink) = switch (m) {
      'u' => (const Color(0xFF0B57A4), Colors.white),
      's' => (const Color(0xFF178A3C), Colors.white),
      _ => (Colors.white, dark),
    };
    final round = m == 'm' || m == 's';
    void plate(double r, Color colour) => c.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCircle(center: Offset(s / 2, s / 2), radius: s * r),
            Radius.circular(s * r * (round ? 1 : 0.36))),
        Paint()..color = colour);
    plate(0.48, Colors.white);
    plate(0.445, ink == dark ? dark : back);
    if (ink == dark) plate(0.39, back);
    final p = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: m.toUpperCase(),
        style: TextStyle(
          fontSize: s * (m == 'rer' ? 0.35 : 0.6),
          height: 1,
          letterSpacing: m == 'rer' ? -s * 0.012 : 0,
          fontWeight: FontWeight.w800,
          color: ink,
        ),
      ),
    )..layout();
    p.paint(c, Offset((s - p.width) / 2, (s - p.height) / 2));
    p.dispose();
  }

  Future<void> _addBus(MapLibreMapController c) async {
    await c.addGeoJsonSource('ln-bus', _fc(const []));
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
      belowLayerId: 'ln-rail-case',
      minzoom: 14,
    );
    await c.addSymbolLayer(
      'ln-bus',
      'ln-bus-ref',
      _refs(_dark ? '#2C6E8C' : '#2F7FA8', '#FFFFFF', 10.5),
      belowLayerId: _over,
      minzoom: 15,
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
      await c.updateImageSource('air-img', bytes, quad);
      await c.setGeoJsonSource('air-num', nums);
      _grid = g;
    } catch (e) {
      DLog.w('air', 'layer failed $e');
    }
  }

  static Future<void> _addAir(MapLibreMapController c) async {
    await c.addImageSource('air-img', null, null);
    await c.addRasterLayer(
      'air-img',
      'air-img',
      const RasterLayerProperties(rasterOpacity: 0.42, rasterFadeDuration: 0),
      belowLayerId: 'ln-bus',
    );
    await c.addGeoJsonSource('air-num', _fc(const []));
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
    );
  }

  static String _hex(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  // ── Traffic ──────────────────────────────────────────────────────────
  static const _flowLayers = [
    if (LiveTraffic.on) 'tt-flow',
    'tr-line',
    'tr-event',
  ];

  static const flowColour = [
    'match', ['get', 'v'],
    1, '#F6A02D',
    2, '#E5402F',
    3, '#9C1B1F',
    '#45B36B',
  ];

  Future<List<String>> _roads(MapLibreMapController c) async {
    try {
      if (!await MapGate.I.ready()) return const [];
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
    final z = cam.zoom.floor().clamp(6, 15);
    final live = await LiveTraffic.I.events(z, _tilesFor(b, cam, z));
    final (flows, inView) = live != null
        ? (const <RoadFlow>[], live)
        : await Traffic.I.inside(s, w, n, e, await _roads(c), city: city);
    if (gen != _gen || !_ready) return;
    final now = DateTime.now();
    if (LiveTraffic.on && now.difference(_flowAt).inSeconds > 230) {
      _flowAt = now;
      c.renew('tt-flow');
    }
    final seen = {
      for (final v in inView) '${v.kind.index}|${v.lat}|${v.lon}': v,
    };
    // Signs stay on the map while they are fresh, seen or not.
    final add = live != null &&
        z == _pinsZoom &&
        _pins.length < 800 &&
        now.difference(_pinsAt).inSeconds < 230;
    final pins = add ? {..._pins, ...seen} : seen;
    if (!add) {
      _pinsAt = now;
      _pinsZoom = live != null ? z : -1;
    }
    _pins = pins;
    final events = pins.values.toList();
    final key = '$city|${flows.length}|'
        '${flows.fold(0, (a, f) => (a * 31 + f.level) & 0xFFFFFF)}|'
        '${(pins.keys.toList()..sort()).join(';')}';
    if (key == _shown['flow']) return;
    final data = await _flowJson(flows, events);
    await _inTurn(gen, () async {
      try {
        if (flows.isNotEmpty || _drawn) {
          await c.setGeoJsonSource('tr-line', data.$1);
          _drawn = flows.isNotEmpty;
        }
        await c.setGeoJsonSource('tr-event', data.$2);
        _shown['flow'] = key;
        _events = events;
        DLog.w('traffic', 'lines=${flows.length} events=${events.length}');
      } catch (e) {
        DLog.w('traffic', 'layer failed $e');
      }
    });
  }

  static Future<(Map<String, dynamic>, Map<String, dynamic>)> _flowJson(
          List<RoadFlow> flows, List<RoadEvent> events) =>
      Isolate.run(() => (
            _fc([
              for (final f in flows)
                if (f.level > 0) {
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
      await c.addImage('tr-${k.name}', await _sign(icon, tint), shrink: 0.45);
    }
    await c.addGeoJsonSource('tr-line', _fc(const []));
    await c.addGeoJsonSource('tr-event', _fc(const []));
    if (LiveTraffic.on) await _addLive(c);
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
      belowLayerId: 'ln-bus',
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
    );
  }

  /// The speed on every street comes in tiles, so moving costs nothing here.
  Future<void> _addLive(MapLibreMapController c) async {
    const level = ['coalesce', ['get', 'traffic_level'], 1];
    const shut = ['to-boolean', ['get', 'road_closure']];
    await c.addSource(
        'tt-flow',
        const VectorSourceProperties(
            tiles: [LiveTraffic.flowTiles], minzoom: 5, maxzoom: 15, passing: true));
    dynamic wide(num v) => [
          '*', v,
          [
            'match', ['get', 'road_type'],
            ['Motorway', 'International road', 'Major road'], 1.25,
            1,
          ],
        ];
    await c.addLineLayer(
      'tt-flow',
      'tt-flow',
      LineLayerProperties(
        lineColor: [
          'case', shut, '#7C8494',
          [
            'step', level, '#9C1B1F', //
            0.2, '#E5402F', 0.45, '#F6A02D',
          ],
        ],
        lineWidth: _byZoom([6, 1.0, 11, 1.7, 14, 3, 17, 5.5], wide),
        // One-sided lines run with the cars, on their side of the road.
        lineOffset: _byZoom(
          [9, 0.4, 13, 1.6, 17, 4.5],
          (v) => [
            '*', v,
            [
              'case',
              ['!=', ['get', 'traffic_road_coverage'], 'one_side'], 0,
              ['to-boolean', ['get', 'left_hand_traffic']], -1,
              1,
            ],
          ],
        ),
        lineOpacity: 0.95,
        lineSortKey: ['-', 1, level],
        lineCap: 'round',
        lineJoin: 'round',
      ),
      sourceLayer: LiveTraffic.flowLayer,
      // Free roads are left alone.
      filter: ['any', shut, ['<', level, 0.72]],
      belowLayerId: 'ln-bus',
      minzoom: 5,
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

  /// Shows the part of a road a card is about, or hides it again.
  Future<void> markPart(List<List<double>> line) => _mark('tr-part', line);

  /// Shows a way that could be taken instead of the present one.
  Future<void> markWay(List<List<double>> line) =>
      _mark('tr-way', line);

  Door? _door;
  List<RoadSign> _onRoute = const [];
  List<List<double>> _ruler = const [];

  /// Things of the present trip have to come back after a new style.
  Future<void> _own() async {
    if (_door != null) await showDoor(_door);
    if (_onRoute.isNotEmpty) await showSigns(_onRoute);
    if (_ruler.isNotEmpty) await drawRuler(_ruler);
  }

  static Map<String, dynamic> _dot(double lat, double lon,
          [Map<String, Object> props = const {}]) =>
      {
        'type': 'Feature',
        'geometry': {
          'type': 'Point',
          'coordinates': [lon, lat],
        },
        'properties': props,
      };

  Future<void> _put(String src, List<Map<String, dynamic>> features) async {
    final c = _c;
    if (c == null || !_ready) return;
    try {
      await c.setGeoJsonSource(src, _fc(features));
    } catch (e) {
      DLog.w('map', '$src $e');
    }
  }

  /// The way into the chosen building.
  Future<void> showDoor(Door? at) {
    _door = at;
    return _put('tr-door', [if (at != null) _dot(at.$1, at.$2)]);
  }

  static Future<void> _addDoor(MapLibreMapController c) async {
    await c.addGeoJsonSource('tr-door', _fc(const []));
      await c.addImage(
          'tr-door', await _sign(Symbols.door_front_rounded, const Color(0xFF2F6FE0)), shrink: 0.45);
      await c.addSymbolLayer(
        'tr-door',
        'tr-door',
        SymbolLayerProperties(
          iconImage: 'tr-door',
          iconSize: _byZoom([15, 0.16, 18, 0.34]),
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
        ),
        belowLayerId: 'ov-cams',
        minzoom: 15,
      );
  }

  /// Traffic lights and stop signs on the route.
  Future<void> showSigns(List<RoadSign> signs) {
    _onRoute = signs;
    return _put('tr-signs', [
      for (final s in signs)
        _dot(s.lat, s.lon, {'k': s.stop ? 'rs-stop' : 'rs-light'}),
    ]);
  }

  static Future<void> _addRouteSigns(MapLibreMapController c) async {
    await c.addGeoJsonSource('tr-signs', _fc(const []));
      await c.addImage('rs-light', await _lamp(), shrink: 0.55);
      await c.addImage('rs-stop', await _draw(_paintStop), shrink: 0.55);
      await c.addSymbolLayer(
        'tr-signs',
        'tr-signs',
        SymbolLayerProperties(
          iconImage: ['get', 'k'],
          iconSize: _byZoom([13.5, 0.2, 15, 0.32, 16.5, 0.42, 18, 0.5]),
          // Stands on its place at the stop line, over whatever is there.
          iconAnchor: 'bottom',
          iconAllowOverlap: true,
        ),
        belowLayerId: 'ov-cams',
        minzoom: 13.5,
      );
  }

  /// A line through the points set by hand.
  Future<void> drawRuler(List<List<double>> points) async {
    _ruler = points;
    await _mark('tr-ruler', points);
    await _put('tr-ruler-dots', [for (final p in points) _dot(p[0], p[1])]);
  }

  static Future<void> _addRulerDots(MapLibreMapController c) async {
    await c.addGeoJsonSource('tr-ruler-dots', _fc(const []));
    await c.addCircleLayer(
      'tr-ruler-dots',
      'tr-ruler-dots',
      const CircleLayerProperties(
        circleRadius: 6,
        circleColor: '#FFFFFF',
        circleStrokeWidth: 3,
        circleStrokeColor: '#2F6FE0',
      ),
    );
  }

  Future<void> _mark(String src, List<List<double>> line) => _put(src, [
        if (line.length > 1)
          {
            'type': 'Feature',
            'geometry': {
              'type': 'LineString',
              'coordinates': [for (final p in line) [p[1], p[0]]],
            },
            'properties': const <String, Object>{},
          },
      ]);

  static Future<void> _addWay(MapLibreMapController c, String src, String colour,
      String? below) async {
    await c.addGeoJsonSource(src, _fc(const []));
    for (final (id, tint, w) in [
      ('$src-edge', '#FFFFFF', 3.0),
      (src, colour, 0.0),
    ]) {
      await c.addLineLayer(
        src,
        id,
        LineLayerProperties(
          lineColor: tint,
          lineWidth: _byZoom([8, 4 + w, 14, 6 + w, 18, 12 + w]),
          lineCap: 'round',
          lineJoin: 'round',
        ),
        belowLayerId: below,
      );
    }
  }

  /// The name the map has for the street under [line].
  Future<String> streetUnder(List<List<double>> line) async {
    final c = _c;
    if (c == null || !_ready || line.length < 2) return '';
    try {
      if (!await MapGate.I.ready()) return '';
      final got = await c.querySourceFeatures(
          'openmaptiles', 'transportation_name', (p) => p['name'] != null);
      return await _streetOff(got, line);
    } catch (e) {
      DLog.w('traffic', 'street $e');
      return '';
    }
  }

  static Future<String> _streetOff(List<dynamic> all, List<List<double>> line) =>
      Isolate.run(() => nameUnder(all, line));

  static String nameUnder(List<dynamic> all, List<List<double>> line) {
    final own = RouteTrack(line);
    final at = [for (final k in const [0.25, 0.5, 0.75]) own.pointAt(own.length * k)];
    final sums = <String, List<double>>{};
    for (final f in all) {
      if (f is! Map) continue;
      final g = f['geometry'], name = (f['properties'] as Map?)?['name'];
      if (g is! Map || name is! String) continue;
      final parts = switch (g['type']) {
        'LineString' => [g['coordinates'] as List],
        'MultiLineString' => (g['coordinates'] as List).cast<List>(),
        _ => const <List>[],
      };
      for (final p in parts) {
        if (p.length < 2) continue;
        final t = RouteTrack([
          for (final q in p)
            [((q as List)[1] as num).toDouble(), (q[0] as num).toDouble()],
        ]);
        final best = sums[name] ??= List.filled(at.length, 99);
        for (final (i, a) in at.indexed) {
          final off = t.match(a[0], a[1], maxOffset: 60)?.offset;
          if (off != null && off < best[i]) best[i] = off;
        }
      }
    }
    var name = '', least = 20.0;
    for (final MapEntry(:key, :value) in sums.entries) {
      final mean = value.reduce((a, b) => a + b) / value.length;
      if (mean < least) (name, least) = (key, mean);
    }
    return name;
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
  static const _heatFrom = 8.0;
  static const _wildLayers = ['wild-area', 'wild-edge', 'wild-badge'];

  Future<void> _wildView(MapLibreMapController c, int gen) async {
    await for (final got in WildfireService.I.all()) {
      if (gen != _gen || !_ready) return;
      // A redrawn style or a new view starts from the full set at once.
      if (got.length < _wild.length && _shown['wild'] != null) continue;
      await _drawWild(c, got, gen);
    }
  }

  Future<void> _drawWild(
      MapLibreMapController c, List<Wildfire> got, int gen) async {
    final key = '${got.length}|${got.fold(0, (h, w) => h ^ identityHashCode(w))}';
    if (key == _shown['wild']) return;
    await _calm();
    if (gen != _gen || !_ready) return;
    try {
      await c.setGeoJsonSource(
        'wild',
        _fc([
          for (final w in got)
            if (w.rings.isNotEmpty)
              {
                'type': 'Feature',
                'geometry': {
                  'type': 'MultiPolygon',
                  'coordinates': [for (final r in w.rings) [r]],
                },
                'properties': const <String, dynamic>{},
              },
        ]),
      );
      await c.setGeoJsonSource(
        'wild-at',
        _fc([
          for (final w in got)
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [w.lon, w.lat],
              },
              'properties': {'ha': w.ha, 'z': w.from},
            },
        ]),
      );
      _wild = got;
      _shown['wild'] = key;
      DLog.w('fire', 'wildfires=${got.length}');
    } catch (e) {
      DLog.w('fire', 'wild layer failed $e');
    }
  }

  static Future<void> _addWild(MapLibreMapController c) async {
    await c.addImage('wild-spot', await _flame(), shrink: 0.45);
    await c.addGeoJsonSource('wild', _fc(const []));
    await c.addGeoJsonSource('wild-at', _fc(const []));
    await c.addFillLayer(
      'wild',
      'wild-area',
      const FillLayerProperties(
          fillColor: '#E8542F', fillOpacity: 0.28, fillAntialias: false),
      belowLayerId: _over,
      minzoom: 6,
    );
    await c.addLineLayer(
      'wild',
      'wild-edge',
      const LineLayerProperties(
          lineColor: '#E8542F', lineWidth: 1.6, lineJoin: 'round'),
      belowLayerId: _over,
      minzoom: 6,
    );
    await c.addSymbolLayer(
      'wild-at',
      'wild-badge',
      SymbolLayerProperties(
        iconImage: 'wild-spot',
        iconSize: [
          'interpolate', ['linear'], ['get', 'ha'],
          10, kChipIconSize * 0.8,
          5000, kChipIconSize * 1.25,
        ],
        iconAllowOverlap: true,
        iconIgnorePlacement: true,
        symbolSortKey: ['get', 'ha'],
      ),
      filter: ['>=', ['zoom'], ['get', 'z']],
    );
  }

  static Future<void> _addFire(MapLibreMapController c) async {
    await c.addGeoJsonSource('fire', _fc(const []));
    await c.addCircleLayer(
      'fire',
      'fire-dot',
      CircleLayerProperties(
        circleRadius: _byZoom([8, 2.5, 13, 5]),
        circleColor: '#F2A65A',
        circleOpacity: 0.55,
        circleStrokeWidth: 0.8,
        circleStrokeColor: '#FFFFFF',
        circleStrokeOpacity: 0.35,
      ),
      belowLayerId: _over,
      minzoom: _heatFrom,
      filter: ['>=', ['zoom'], ['get', 'z']],
    );
  }

  /// The wildfire whose badge is near a tap or whose ground was tapped.
  Wildfire? wildfireAt(double lat, double lon, double reach) {
    if (!_fire || _hidden || !_built.contains('wild')) return null;
    final z = _c?.cameraPosition?.zoom ?? 20;
    return _nearest([for (final w in _wild) if (w.from <= z) w], lat, lon,
            reach, (w) => (w.lat, w.lon)) ??
        (z >= 6 && z < 13
            ? _wild.where((w) => w.covers(lat, lon)).firstOrNull
            : null);
  }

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
      DLog.w('fire', 'spots=${spots.length}/${got.length}');
    } catch (e) {
      DLog.w('fire', 'layer failed $e');
    }
  }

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
    final zoom = _c?.cameraPosition?.zoom ?? 20, z = zoom.floor();
    if (zoom < _heatFrom) return null;
    return _nearest([for (final f in _fires) if (f.from <= z) f], lat, lon,
        reach, (f) => (f.lat, f.lon));
  }
}
