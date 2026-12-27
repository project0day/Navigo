/// A dark place with parking within reach, found from the map of city lights.
library;

import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../core/dlog.dart';
import '../core/geo_math.dart';
import '../core/night.dart';
import '../route/overpass.dart';
import 'space.dart';

class DarkSpot {
  const DarkSpot(this.name, this.lat, this.lon, this.glow);
  final String name;
  final double lat, lon, glow;
}

class LightMap {
  LightMap(this.x0, this.y0, this.size, this.tiles);

  /// First square of level 8 and squares per side.
  final int x0, y0, size;
  final Map<(int, int), ui.Image> tiles;
  final Map<(int, int), Uint8List> _raw = {};

  static const side = 4;

  static Future<LightMap?> around(double lat, double lon) async {
    final (fx, fy) = lightCell(lat, lon);
    final m = LightMap(
        (fx - side / 2).round(), (fy - side / 2).round(), side, {});
    await Future.wait([
      for (var y = m.y0; y < m.y0 + side; y++)
        for (var x = m.x0; x < m.x0 + side; x++) m._load(x, y),
    ]);
    // Without the squares around the place there is nothing to compare.
    if (m._raw.length < side * side - 3) {
      m.dispose();
      return null;
    }
    return m;
  }

  Future<void> _load(int x, int y) async {
    if (y < 0 || y > 255) return;
    final b = await Space.I.lights(x % 256, y);
    if (b == null) return;
    try {
      final codec = await ui.instantiateImageCodec(b);
      final img = (await codec.getNextFrame()).image;
      codec.dispose();
      final raw = await img.toByteData();
      if (raw == null || img.width != 256) return img.dispose();
      tiles[(x, y)] = img;
      _raw[(x, y)] = raw.buffer.asUint8List();
    } catch (e) {
      DLog.w('sky', 'light $x/$y ${e.runtimeType}');
    }
  }

  void dispose() {
    for (final i in tiles.values) {
      i.dispose();
    }
    tiles.clear();
  }

  static LightField _field(
      int x0, int y0, int size, Map<(int, int), Uint8List> raw) {
    final f = LightField(x0, y0, size, size);
    raw.forEach((k, v) => f.put(k.$1, k.$2, v));
    return f;
  }

  /// Glow over the place and dark spots around it.
  Future<(double, List<(double, double, double)>)> search(
      double lat, double lon) {
    final x = x0, y = y0, s = size, raw = _raw;
    return Isolate.run(() {
      final f = _field(x, y, s, raw);
      return (f.glow(lat, lon), f.darkest(lat, lon));
    });
  }

  Future<List<double>> glowAt(List<(double, double)> points) {
    final x = x0, y = y0, s = size, raw = _raw;
    return Isolate.run(() {
      final f = _field(x, y, s, raw);
      return [for (final p in points) f.glow(p.$1, p.$2)];
    });
  }
}

/// Parking by a viewpoint, a picnic site or in the woods near the dark spots.
Future<DarkSpot?> darkParking(LightMap map,
    List<(double, double, double)> spots, double lat, double lon) async {
  if (spots.isEmpty) return null;
  final near = [
    for (final s in spots)
      for (final w in [
        'nwr["tourism"~"^(viewpoint|picnic_site)\$"]',
        'nwr["amenity"="parking"]["access"!~"^(private|customers|no|permit)\$"]'
            '["parking"!~"^(underground|multi-storey|street_side|lane)\$"]',
      ])
        '$w(around:6500,${s.$1.toStringAsFixed(4)},${s.$2.toStringAsFixed(4)});',
  ].join();
  final raw = await Overpass().query('[out:json][timeout:25];($near);out tags center 400;',
      minGap: Duration.zero);
  if (raw is! Map || raw['elements'] is! List) return null;
  final found = <(String, double, double, bool)>[];
  for (final e in raw['elements'] as List) {
    if (e is! Map) continue;
    final at = e['center'] ?? e;
    final a = at['lat'], o = at['lon'];
    if (a is! num || o is! num) continue;
    final t = e['tags'] as Map? ?? const {};
    found.add((
      '${t['name'] ?? ''}',
      a.toDouble(),
      o.toDouble(),
      t['amenity'] != 'parking',
    ));
  }
  if (found.isEmpty) return null;
  final glow = await map.glowAt([for (final f in found) (f.$2, f.$3)]);
  double? best;
  DarkSpot? out;
  for (final (i, f) in found.indexed) {
    final km = distanceM(lat, lon, f.$2, f.$3) / 1000;
    final cost = math.log(glow[i] + 0.025) / math.ln2 +
        km / 40 -
        (f.$4 ? 0.35 : 0) -
        (f.$1.isEmpty ? 0 : 0.15);
    if (best == null || cost < best) {
      best = cost;
      out = DarkSpot(f.$1, f.$2, f.$3, glow[i]);
    }
  }
  return out;
}
