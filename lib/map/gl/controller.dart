import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:vmap/vmap.dart';

import '../../core/dlog.dart';
import 'types.dart';

/// Draws the app's layers with the map engine.
///
/// A style is put together between [open] and [commit] and handed over as
/// one document. A layer added later makes the whole map load again, so
/// every layer is there from the start, empty or [hide]den.
class MapLibreMapController {
  MapLibreMapController(this.map, this.engine);

  /// The one on the screen.
  static MapLibreMapController? live;

  final VmapController map;
  final VmapEngine engine;

  Map<String, Object?> _doc = const {};
  final Map<String, Object?> _sources = {};
  final List<Map<String, Object?>> _layers = [];
  Set<String> _hidden = {};
  Map<String, VmapImage> _images = {};
  Map<String, Object?> _data = {};

  /// What the style before drew, and what came before its source did.
  Map<String, Object?> _last = {};
  final Map<String, Map<String, dynamic>> _early = {};
  final Map<(String, String), VmapStyleEdit> _edits = {};
  final Map<String, Set<String>> _muted = {};
  bool _open = false, _gone = false;
  Timer? _drawing, _editing, _rebuild;

  static double get dpr => ui.PlatformDispatcher.instance.views.first.devicePixelRatio;

  // ── Style ─────────────────────────────────────────────────────────────

  /// Starts a new style from a document; the old one stays until [commit].
  void open(String document) {
    _rebuild?.cancel();
    _editing?.cancel();
    _open = true;
    _doc = (jsonDecode(document) as Map).cast();
    _sources
      ..clear()
      ..addAll((_doc['sources']! as Map).cast());
    _layers
      ..clear()
      ..addAll([for (final l in _doc['layers']! as List) (l as Map).cast()]);
    _hidden = {};
    _images = {};
    _last = _data;
    _data = {};
    _early.clear();
    _edits.clear();
    _muted.clear();
    for (final MapEntry(:key, :value) in _sources.entries.toList()) {
      if (value case {'type': 'geojson'}) _sources[key] = {'type': 'geojson', 'live': true};
    }
    for (final l in _layers) {
      if (l['layout'] case final Map layout when layout.remove('visibility') == 'none') {
        _hidden.add(l['id']! as String);
      }
    }
  }

  /// Shows what was put together.
  void commit() {
    if (_gone) return;
    _open = false;
    _editing?.cancel();
    _edits.clear();
    engine
      ..setImages(Map.of(_images))
      ..hidden = _hidden.toSet()
      ..muted = Map.of(_muted)
      ..edits = const [];
    for (final MapEntry(:key, :value) in _data.entries) {
      engine.setData(key, value);
    }
    engine.style = VmapStyle.json({
      ..._doc,
      'sources': Map.of(_sources),
      'layers': [for (final l in _layers) Map.of(l)],
    });
  }

  void _changed(String what) {
    if (_open || _gone) return;
    DLog.w('map', 'late change $what');
    _rebuild?.cancel();
    _rebuild = Timer(const Duration(milliseconds: 30), commit);
  }

  Future<void> addSource(String id, VectorSourceProperties source) async {
    _sources[id] = source.toJson();
    _changed(id);
  }

  /// Fetches the tiles of a source again.
  void renew(String id) {
    if (!_open && !_gone) engine.renew(id);
  }

  Future<void> removeSource(String id) async {
    if (_sources.remove(id) != null) _changed(id);
  }

  /// With [keep] a new style goes on with what the one before showed.
  Future<void> addGeoJsonSource(String id, Map<String, dynamic> data, {bool keep = false}) async {
    _sources[id] = {'type': 'geojson', 'live': true};
    _changed(id);
    final before = keep ? _last[id] : null;
    await setGeoJsonSource(id, _early.remove(id) ?? (before as Map<String, dynamic>?) ?? data);
  }

  /// Puts [data] in a source that is there already.
  Future<void> setGeoJsonSource(String id, Map<String, dynamic> data) async {
    if (!_sources.containsKey(id)) {
      if (!_open) throw StateError('No source $id');
      _early[id] = data;
      return;
    }
    final features = data['features'];
    final some = features is List &&
        features.any((f) => switch ((f as Map)['geometry']) {
              {'coordinates': final List c} => c.isNotEmpty,
              _ => false,
            });
    _data[id] = some ? data : null;
    if (_open || _gone) return;
    // What the data points at has to be there first.
    if (some) _handPictures();
    engine.setData(id, some ? data : null);
  }

  Future<void> addImageSource(String id, Uint8List? bytes, LatLngQuad? at) async {
    _sources[id] = {
      'type': 'image',
      'url': 'live:$id',
      'coordinates': const [[0, 1], [1, 1], [1, 0], [0, 0]],
    };
    _changed(id);
    await updateImageSource(id, bytes, at);
  }

  Future<void> updateImageSource(String id, Uint8List? bytes, LatLngQuad? at) async =>
      engine.setPicture(
          id,
          bytes,
          at == null
              ? null
              : [at.topLeft, at.topRight, at.bottomRight, at.bottomLeft]);

  void _add(
    String type,
    String source,
    String id,
    LayerProperties p, {
    String? below,
    String? sourceLayer,
    double? minzoom,
    double? maxzoom,
    dynamic filter,
  }) {
    final layer = <String, Object?>{
      'id': id,
      'type': type,
      'source': source,
      'source-layer': ?sourceLayer,
      'minzoom': ?minzoom,
      'maxzoom': ?maxzoom,
      'filter': ?filter,
      'layout': p.layout,
      'paint': p.paint,
    };
    _layers.removeWhere((l) => l['id'] == id);
    final at = below == null ? -1 : _layers.indexWhere((l) => l['id'] == below);
    at < 0 ? _layers.add(layer) : _layers.insert(at, layer);
    _changed(id);
  }

  Future<void> addSymbolLayer(String source, String id, SymbolLayerProperties p,
          {String? belowLayerId, String? sourceLayer, double? minzoom, double? maxzoom,
          dynamic filter, bool enableInteraction = false}) async =>
      _add('symbol', source, id, p,
          below: belowLayerId, sourceLayer: sourceLayer, minzoom: minzoom, maxzoom: maxzoom, filter: filter);

  Future<void> addLineLayer(String source, String id, LineLayerProperties p,
          {String? belowLayerId, String? sourceLayer, double? minzoom, double? maxzoom,
          dynamic filter, bool enableInteraction = false}) async =>
      _add('line', source, id, p,
          below: belowLayerId, sourceLayer: sourceLayer, minzoom: minzoom, maxzoom: maxzoom, filter: filter);

  Future<void> addCircleLayer(String source, String id, CircleLayerProperties p,
          {String? belowLayerId, String? sourceLayer, double? minzoom, double? maxzoom,
          dynamic filter, bool enableInteraction = false}) async =>
      _add('circle', source, id, p,
          below: belowLayerId, sourceLayer: sourceLayer, minzoom: minzoom, maxzoom: maxzoom, filter: filter);

  Future<void> addFillLayer(String source, String id, FillLayerProperties p,
          {String? belowLayerId, String? sourceLayer, double? minzoom, double? maxzoom,
          dynamic filter, bool enableInteraction = false}) async =>
      _add('fill', source, id, p,
          below: belowLayerId, sourceLayer: sourceLayer, minzoom: minzoom, maxzoom: maxzoom, filter: filter);

  Future<void> addRasterLayer(String source, String id, RasterLayerProperties p,
          {String? belowLayerId, double? minzoom, double? maxzoom}) async =>
      _add('raster', source, id, p, below: belowLayerId, minzoom: minzoom, maxzoom: maxzoom);

  Future<void> removeLayer(String id) async {
    final n = _layers.length;
    _layers.removeWhere((l) => l['id'] == id);
    if (_layers.length != n) _changed(id);
  }

  Future<List<String>> getLayerIds() async => [for (final l in _layers) l['id']! as String];

  Future<void> setLayerVisibility(String id, bool on) async {
    if (!(on ? _hidden.remove(id) : _hidden.add(id))) return;
    if (!_open && !_gone) engine.hidden = _hidden.toSet();
  }

  /// New paint for a layer. Its layout stays as it was added.
  Future<void> setLayerProperties(String id, LayerProperties p) async {
    final at = _layers.indexWhere((l) => l['id'] == id);
    if (at < 0) return;
    final paint = p.paint;
    _layers[at] = {
      ..._layers[at],
      'paint': {...?_layers[at]['paint'] as Map?, ...paint},
    };
    if (_open || _gone) return;
    for (final MapEntry(:key, :value) in paint.entries) {
      _edits[(id, key)] = VmapStyleEdit.paint(id, key, value);
    }
    _editing ??= Timer(const Duration(milliseconds: 20), () {
      _editing = null;
      if (!_gone && !_open) engine.edits = _edits.values.toList();
    });
  }

  /// Keeps a layer from writing [names].
  void mute(String layer, Iterable<String> names) {
    names.isEmpty ? _muted.remove(layer) : _muted[layer] = names.toSet();
    if (!_open && !_gone) engine.muted = Map.of(_muted);
  }

  // ── Pictures ──────────────────────────────────────────────────────────

  /// A picture for the layers. One that is always drawn small is given
  /// [shrink], the share of its size it is kept at: scaled down once with
  /// care it looks better than scaled down at every frame.
  Future<void> addImage(String name, Uint8List bytes, {double shrink = 1}) async {
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (w, h) => shrink == 1
          ? ui.TargetImageSize(width: w, height: h)
          : ui.TargetImageSize(width: math.max(1, (w * shrink).round())),
    );
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    addPicture(name, VmapImage(image, pixelRatio: dpr * shrink));
  }

  void addPicture(String name, VmapImage image) {
    if (_gone) return;
    _images[name] = image;
    if (_open) return;
    // All pictures are drawn into one sheet anew, so they go in together.
    _drawing ??= Timer(const Duration(milliseconds: 90), _handPictures);
  }

  /// Takes pictures away again that are not needed.
  void dropPictures(Iterable<String> names) {
    if (_gone) return;
    var some = false;
    for (final n in names) {
      some = _images.remove(n) != null || some;
    }
    if (some && !_open) {
      _drawing ??= Timer(const Duration(milliseconds: 90), _handPictures);
    }
  }

  void _handPictures() {
    if (_drawing == null) return;
    _drawing?.cancel();
    _drawing = null;
    if (!_gone && !_open) engine.setImages(Map.of(_images));
  }

  ui.Image? picture(String name) => _images[name]?.image;

  // ── Camera ────────────────────────────────────────────────────────────

  static CameraPosition positionOf(VmapCamera c) => CameraPosition(
      target: c.center, zoom: c.zoom, bearing: c.bearing, tilt: c.pitch);

  CameraPosition? get cameraPosition => positionOf(map.camera);

  Future<bool?> animateCamera(CameraUpdate to, {Duration? duration}) async {
    final p = to.position, now = map.camera;
    final goal = VmapCamera(
      center: p.target,
      zoom: p.zoom,
      bearing: to.level ? p.bearing : now.bearing,
      pitch: to.level ? p.tilt : now.pitch,
    );
    await map.flyTo(goal, duration: duration);
    return true;
  }

  ui.Size get size => _size;
  ui.Size _size = ui.Size.zero;
  void layout(ui.Size s) => _size = s;

  Future<LatLngBounds> getVisibleRegion() async {
    final at = [
      for (final (x, y) in const [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0), (0.5, 0.0)])
        // Where the screen shows the sky, the farthest ground stands in.
        for (var k = 0.0; k < 1; k += 0.1)
          ?map.toLatLng(ui.Offset(x * _size.width, (y + (1 - y) * k) * _size.height)),
    ];
    if (at.isEmpty) throw StateError('No view yet');
    return LatLngBounds(
      southwest: LatLng(at.map((p) => p.latitude).reduce(math.min),
          at.map((p) => p.longitude).reduce(math.min)),
      northeast: LatLng(at.map((p) => p.latitude).reduce(math.max),
          at.map((p) => p.longitude).reduce(math.max)),
    );
  }

  /// Physical pixels in, a place out.
  Future<LatLng> toLatLng(math.Point<num> px) async =>
      map.toLatLng(ui.Offset(px.x / dpr, px.y / dpr)) ?? (throw StateError('The sky'));

  Future<math.Point<num>> toScreenLocation(LatLng at) async {
    final p = map.toScreen(at) ?? (throw StateError('Out of view'));
    return math.Point(p.dx * dpr, p.dy * dpr);
  }

  // ── What is where ─────────────────────────────────────────────────────

  static Map<String, dynamic> _json(VmapFeature f) {
    final parts = [
      for (final r in f.geometry) [for (final p in r) [p.longitude, p.latitude]],
    ];
    return {
      'type': 'Feature',
      'properties': Map<String, dynamic>.of(f.properties),
      'geometry': switch (f.geometryType) {
        'Point' => {'type': 'Point', 'coordinates': parts.first.first},
        'LineString' => {'type': 'MultiLineString', 'coordinates': parts},
        _ => {'type': 'Polygon', 'coordinates': parts},
      },
    };
  }

  /// Every feature of a part of the tiles in view, drawn or not.
  Future<List<dynamic>> querySourceFeatures(
      String source, String part, bool Function(Map<String, Object?> props) take) async {
    final b = await getVisibleRegion();
    final got = await engine.rawFeatures(
        source, part, VmapBounds(b.southwest, b.northeast));
    return [
      for (final f in got)
        if (f.geometry.isNotEmpty && take(f.properties)) _json(f),
    ];
  }

  /// What the user sees under a finger: a chip or its name first, then what
  /// lies on the ground there.
  Future<List<dynamic>> queryRenderedFeatures(
      math.Point<double> px, List<String> layers, List<Object>? filter) async {
    final p = ui.Offset(px.x / dpr, px.y / dpr);
    if (_labelAt(p, layers.toSet()) case (final at, final layer, final text)) {
      final got = await map.featuresAt(at, radius: 3, layers: [layer]);
      bool named(VmapFeature f) => text.isEmpty || f.properties.values.contains(text);
      final own = got.where(named);
      if (own.isNotEmpty || got.isNotEmpty) {
        return [_json(own.firstOrNull ?? got.first)];
      }
    }
    final ground = [
      for (final l in _layers)
        if (l['type'] != 'symbol' && layers.contains(l['id'])) l['id']! as String,
    ];
    final at = map.toLatLng(p);
    if (ground.isEmpty || at == null) return const [];
    return [
      for (final f in await map.featuresAt(at, radius: 1, layers: ground)) _json(f),
    ];
  }

  Future<List<dynamic>> queryRenderedFeaturesInRect(
      ui.Rect px, List<String> layers, String? filter) async {
    final r = ui.Rect.fromLTRB(px.left / dpr, px.top / dpr, px.right / dpr, px.bottom / dpr)
        .intersect(ui.Offset.zero & _size);
    final a = map.toLatLng(r.bottomLeft), b = map.toLatLng(r.topRight);
    final c = map.toLatLng(r.topLeft), d = map.toLatLng(r.bottomRight);
    if (r.isEmpty || a == null || b == null || c == null || d == null) return const [];
    final lat = [for (final p in [a, b, c, d]) p.latitude];
    final lon = [for (final p in [a, b, c, d]) p.longitude];
    final got = await map.featuresIn(
      VmapBounds(
        LatLng(lat.reduce(math.min), lon.reduce(math.min)),
        LatLng(lat.reduce(math.max), lon.reduce(math.max)),
      ),
      layers: layers,
    );
    final mid = r.center;
    double far(VmapFeature f) =>
        f.geometry.isEmpty || f.geometry.first.isEmpty
            ? 1e9
            : ((map.toScreen(f.geometry.first.first) ?? const ui.Offset(1e6, 1e6)) - mid).distance;
    if (r.width < 80) got.sort((x, y) => far(x).compareTo(far(y)));
    return [for (final f in got) if (f.geometry.isNotEmpty) _json(f)];
  }

  /// The label drawn at [p]: its place, layer and text.
  (LatLng, String, String)? _labelAt(ui.Offset p, Set<String> layers) {
    (LatLng, String, String)? best;
    var least = double.infinity;
    for (final l in engine.debugLabels()) {
      if (!layers.contains(l['layer']) || (l['opacity']! as double) < 0.4) continue;
      final icon = l['icon_shown'] == true, text = l['text_shown'] == true ? '${l['text']}' : '';
      if (!icon && text.isEmpty) continue;
      final at = _place(l['x']! as double, l['y']! as double);
      final o = map.toScreen(at);
      if (o == null || (o - p).distance > 170) continue;
      final hasIcon = l['icon'] != null;
      var box = ui.Rect.fromCenter(center: o, width: hasIcon ? 30 : 8, height: hasIcon ? 30 : 8);
      if (text.isNotEmpty) {
        const line = 100.0;
        final width = text.length * 6.6;
        final w = math.min(width, line), h = (width / line).ceil() * 14.0;
        final under = '${l['layer']}'.startsWith('sg-');
        box = box.expandToInclude(under
            ? ui.Rect.fromLTWH(o.dx - w / 2, o.dy, w, 30 + h)
            : hasIcon
                ? ui.Rect.fromLTWH(o.dx, o.dy - h / 2, w + 16, h)
                : ui.Rect.fromCenter(center: o, width: w * 1.2, height: h + 6));
      }
      if (!box.inflate(3).contains(p)) continue;
      final d = (o - p).distance;
      if (d < least) {
        least = d;
        best = (at, '${l['layer']}', '${l['text'] ?? ''}');
      }
    }
    return best;
  }

  static LatLng _place(double x, double y) => LatLng(
      math.atan(_sinh(math.pi * (1 - 2 * y))) * 180 / math.pi, (x - x.floor()) * 360 - 180);
  static double _sinh(double v) => (math.exp(v) - math.exp(-v)) / 2;

  void dispose() {
    _gone = true;
    _drawing?.cancel();
    _editing?.cancel();
    _rebuild?.cancel();
    if (identical(live, this)) live = null;
  }
}
