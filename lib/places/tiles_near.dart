import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vmap/vmap.dart' show MvtTile, GeometrySink;

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/geo_math.dart';
import '../map/gl/gl.dart' show MapLibreMapController;
import 'place_text.dart';

/// What a kind of place is called in the tiles of the basemap.
const Map<String, List<String>> _subclass = {
  'fuel': ['fuel'],
  'parking': ['parking'],
  'toilets': ['toilets'],
  'supermarket': ['supermarket'],
  'cafe': ['cafe'],
  'restaurant': ['restaurant', 'fast_food'],
  'pharmacy': ['pharmacy'],
  'charging': ['charging_station'],
  'bank': ['bank', 'atm'],
  'hotel': ['hotel', 'hostel', 'motel', 'guest_house'],
  'hospital': ['hospital', 'clinic'],
  'bakery': ['bakery'],
  'bar': ['bar', 'pub'],
  'cinema': ['cinema'],
  'post': ['post_office'],
  'police': ['police'],
  'school': ['school'],
  'library': ['library'],
  'beauty': ['hairdresser', 'beauty'],
  'dentist': ['dentist'],
  'doctors': ['doctors', 'clinic'],
  'veterinary': ['veterinary'],
  'mall': ['mall', 'department_store'],
  'sport': ['fitness_centre', 'sports_centre'],
  'museum': ['museum', 'gallery'],
  'theatre': ['theatre'],
  'park': ['park'],
  'laundry': ['laundry'],
  'clothes': ['clothes'],
};

/// Places of one kind around a point, read from the map itself: no search
/// server is asked, and what was once on the screen needs no network.
class TilesNear {
  static const _zoom = 14;

  static bool knows(String key) => _subclass.containsKey(key);

  /// Null when the map could not be read.
  static Future<List<LuxPlace>?> find(String key, double lat, double lon,
      {int enough = 5, int max = 30}) async {
    final engine = MapLibreMapController.live?.engine;
    final kinds = _subclass[key];
    if (engine == null || kinds == null) return null;
    final n = 1 << _zoom;
    final (cx, cy) = _at(lat, lon);
    final found = <LuxPlace>[];
    var read = 0;
    // The block around the point, then one three tiles wider on each side.
    for (final (from, to) in const [(0, 1), (2, 4)]) {
      final parts = await Future.wait([
        for (var dx = -to; dx <= to; dx++)
          for (var dy = -to; dy <= to; dy++)
            if (math.max(dx.abs(), dy.abs()) >= from)
              if (cy + dy case final y when y >= 0 && y < n)
                _tile(engine.readTile, (cx + dx) % n, y),
      ]);
      final got = [for (final p in parts) ?p];
      read += got.length;
      final rows = got.isEmpty ? const <_Row>[] : await _parse(got, kinds);
      for (final (name, a, b) in rows) {
        found.add(LuxPlace(
          name: name.isEmpty ? pt(key) : name,
          subtitle: '',
          lat: a,
          lon: b,
          category: key,
          distanceKm: distanceM(lat, lon, a, b) / 1000,
        ));
      }
      if (found.length >= enough) break;
    }
    if (read == 0) return null;
    found.sort((a, b) => a.distanceKm!.compareTo(b.distanceKm!));
    // A place on the edge of two tiles is in both.
    final out = <LuxPlace>[];
    for (final p in found) {
      if (out.length == max) break;
      if (out.any((o) => o.name == p.name && distanceM(o.lat, o.lon, p.lat, p.lon) < 25)) continue;
      out.add(p);
    }
    DLog.w('search', 'near $key tiles=$read found=${out.length}');
    return out;
  }

  /// Places of one kind near a line of points, read from the map tiles.
  /// Null when no tile could be read.
  static Future<List<LuxPlace>?> along(
      String key, List<(double, double)> pts, double wide) async {
    final engine = MapLibreMapController.live?.engine;
    final kinds = _subclass[key];
    if (engine == null || kinds == null || pts.isEmpty) return null;
    const n = 1 << _zoom;
    final want = <(int, int)>[];
    final seen = <(int, int)>{};
    for (final (lat, lon) in pts) {
      final (fx, fy) = _frac(lat, lon);
      final x = fx.floor(), y = fy.floor();
      // Metres across one tile here.
      final size = 40075016 * math.cos(lat * math.pi / 180) / n;
      final e = wide / size;
      for (final dx in [-1, 0, 1]) {
        for (final dy in [-1, 0, 1]) {
          if (dx == -1 && fx - x > e || dx == 1 && x + 1 - fx > e) continue;
          if (dy == -1 && fy - y > e || dy == 1 && y + 1 - fy > e) continue;
          final t = ((x + dx) % n, y + dy);
          if (t.$2 < 0 || t.$2 >= n || !seen.add(t)) continue;
          want.add(t);
        }
      }
    }
    final clock = Stopwatch()..start();
    final got = <(int, int, Uint8List)>[];
    var tried = 0;
    for (var i = 0; i < want.length; i += 6) {
      final part = await Future.wait([
        for (final (x, y) in want.skip(i).take(6)) _tile(engine.readTile, x, y),
      ]);
      tried += part.length;
      got.addAll([for (final p in part) ?p]);
    }
    if (got.isEmpty) return null;
    final rows = await _parse(got, kinds);
    final out = <LuxPlace>[];
    for (final (name, a, b) in rows) {
      if (out.any((o) => o.name == name && distanceM(o.lat, o.lon, a, b) < 25)) continue;
      out.add(LuxPlace(
        name: name.isEmpty ? pt(key) : name,
        subtitle: '',
        lat: a,
        lon: b,
        category: key,
      ));
    }
    DLog.w('along', 'tiles $key ${got.length}/$tried found=${out.length} '
        '${clock.elapsedMilliseconds}ms');
    return out;
  }

  static (double, double) _frac(double lat, double lon) {
    const n = 1 << _zoom;
    final r = lat * math.pi / 180;
    return (
      (lon + 180) / 360 * n,
      (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n,
    );
  }

  static final Set<(int, int)> _gathered = {};

  /// Has the map some 4 km around a point on the phone, for the search by name.
  /// True when there was something to fetch.
  static Future<bool> gather(double lat, double lon) async {
    final engine = MapLibreMapController.live?.engine;
    if (engine == null) return false;
    final (cx, cy) = _at(lat, lon);
    const n = 1 << _zoom;
    final want = [
      for (var dx = -2; dx <= 2; dx++)
        for (var dy = -2; dy <= 2; dy++)
          if (cy + dy >= 0 && cy + dy < n) ((cx + dx) % n, cy + dy),
    ]..removeWhere(_gathered.contains);
    if (want.isEmpty) return false;
    final got = await Future.wait([
      for (final (x, y) in want) _tile(engine.readTile, x, y),
    ]);
    for (final t in got) {
      if (t != null) _gathered.add((t.$1, t.$2));
    }
    return got.any((t) => t != null);
  }

  static (int, int) _at(double lat, double lon) {
    const n = 1 << _zoom;
    final r = lat * math.pi / 180;
    return (
      ((lon + 180) / 360 * n).floor(),
      ((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n).floor(),
    );
  }

  static Future<(int, int, Uint8List)?> _tile(
      Future<Uint8List?> Function(String, int, int, int) read, int x, int y) async {
    try {
      final b = await read('openmaptiles', _zoom, x, y).timeout(const Duration(seconds: 7));
      return b == null || b.isEmpty ? null : (x, y, b);
    } catch (_) {
      return null;
    }
  }

  static Future<List<_Row>> _parse(List<(int, int, Uint8List)> tiles, List<String> kinds) =>
      Isolate.run(() => [for (final t in tiles) ...rowsOf(t, kinds)]);

  static List<_Row> rowsOf((int, int, Uint8List) t, List<String> kinds) {
    final layer = MvtTile.decode(t.$3).layers['poi'];
    if (layer == null) return const [];
    final out = <_Row>[];
    const n = 1 << _zoom;
    for (final f in layer.features) {
      final tags = f.allTags(layer);
      if (!kinds.contains(tags['subclass'])) continue;
      final at = GeometrySink();
      f.readGeometry(at);
      if (at.coordCount < 2) continue;
      final x = (t.$1 + at.coords[0] / layer.extent) / n, y = (t.$2 + at.coords[1] / layer.extent) / n;
      final m = math.pi * (1 - 2 * y);
      out.add((
        '${tags['name'] ?? ''}',
        180 / math.pi * math.atan((math.exp(m) - math.exp(-m)) / 2),
        x * 360 - 180,
      ));
    }
    return out;
  }
}

typedef _Row = (String, double, double);
