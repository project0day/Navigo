import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';

import '../route/overpass.dart';
import 'transit_net.dart';

class Landmark {
  const Landmark(this.name, this.kind, this.lat, this.lon, this.ha);
  final String name;

  /// park, mall or store.
  final String kind;
  final double lat, lon, ha;

  List<Object> toJson() => [name, kind, lat, lon, ha];

  static Landmark read(List<dynamic> j) => Landmark(
      j[0] as String,
      j[1] as String,
      (j[2] as num).toDouble(),
      (j[3] as num).toDouble(),
      (j[4] as num).toDouble());

  /// Tile zoom from which the name is worth its place.
  int get from => switch (kind) {
        'park' => ha >= 150
            ? 10
            : ha >= 40
                ? 11
                : ha >= 8
                    ? 12
                    : 13,
        _ => ha >= 3 ? 12 : 13,
      };

  double get weight => kind == 'park' ? ha : ha * 12;
}

/// Names of large parks and shopping centres, which vector tiles carry only
/// at street level. Squares of zoom 11, kept on the phone for two months.
class Landmarks {
  Landmarks._();
  static final Landmarks I = Landmarks._();

  static const zoom = 11;
  static const _fresh = Duration(days: 60);

  final Overpass _api = Overpass();
  final Map<String, List<Landmark>> _mem = {};
  final Map<String, DateTime> _failed = {};
  Directory? _dir;

  static String _key(int x, int y) => 'land_${x}_$y';

  List<Landmark>? peek(int x, int y) => _mem[_key(x, y)];

  static String _query((double, double, double, double) b) {
    final box =
        [b.$1, b.$2, b.$3, b.$4].map((v) => v.toStringAsFixed(5)).join(',');
    return '[out:json][timeout:25];('
        'wr["leisure"~"^(park|garden)\$"]["name"]($box)(if:length()>800);'
        'wr["landuse"="recreation_ground"]["name"]($box)(if:length()>1500);'
        'wr["shop"~"^(mall|wholesale)\$"]["name"]($box)(if:length()>380);'
        'wr["shop"="supermarket"]["name"]($box)(if:length()>400);'
        'way["shop"~"^(doityourself|furniture)\$"]["name"]($box)(if:length()>450);'
        ');out geom qt;';
  }

  static List<Landmark> parse(List<dynamic> elements) {
    final best = <String, Landmark>{};
    for (final e in elements) {
      if (e is! Map) continue;
      final tags = e['tags'];
      final name = tags is Map ? tags['name'] : null;
      if (tags is! Map || name is! String || name.trim().isEmpty) continue;
      if (tags['access'] == 'private' || tags['garden:type'] == 'residential') {
        continue;
      }
      final rings = <List<dynamic>>[
        if (e['geometry'] case final List g) g,
        if (e['members'] case final List m)
          for (final w in m)
            if (w case {'role': 'outer' || '', 'geometry': final List g}) g,
      ];
      final shape = _measure(rings);
      if (shape == null) continue;
      final (lat, lon, ha, fill) = shape;
      final shop = tags['shop'];
      final kind = shop == null
          ? 'park'
          : shop == 'mall'
              ? 'mall'
              : 'store';
      if (kind == 'park' && ha < 2.5 || kind != 'park' && ha < 0.7) continue;
      // Winding strips have no middle to put a name on.
      if (kind == 'park' && fill < 0.16) continue;
      final l = Landmark(name.split(';').first.trim(), kind, lat, lon, ha);
      final key = '${l.name}|${(lat * 60).round()}|${(lon * 40).round()}';
      if ((best[key]?.ha ?? 0) < ha) best[key] = l;
    }
    return best.values.toList()..sort((a, b) => b.weight.compareTo(a.weight));
  }

  /// Middle, area in hectares and the share of the bounding box it fills.
  static (double, double, double, double)? _measure(List<List<dynamic>> rings) {
    var s = 90.0, n = -90.0, w = 180.0, e = -180.0;
    final pts = <List<(double, double)>>[];
    for (final r in rings) {
      final p = <(double, double)>[];
      for (final q in r) {
        if (q is! Map) continue;
        final a = (q['lat'] as num).toDouble(), o = (q['lon'] as num).toDouble();
        p.add((a, o));
        s = math.min(s, a);
        n = math.max(n, a);
        w = math.min(w, o);
        e = math.max(e, o);
      }
      if (p.length > 1) pts.add(p);
    }
    if (pts.isEmpty || n <= s) return null;
    final ky = 111320.0, kx = 111320 * math.cos((s + n) / 2 * math.pi / 180);
    var area = 0.0, cx = 0.0, cy = 0.0;
    for (final ring in _closed(pts)) {
      for (var i = 0; i < ring.length; i++) {
        final a = ring[i], b = ring[(i + 1) % ring.length];
        final ax = (a.$2 - w) * kx, ay = (a.$1 - s) * ky;
        final bx = (b.$2 - w) * kx, by = (b.$1 - s) * ky;
        final k = ax * by - bx * ay;
        area += k / 2;
        cx += (ax + bx) * k / 6;
        cy += (ay + by) * k / 6;
      }
    }
    if (area.abs() < 1000) return null;
    return (
      s + cy / area / ky,
      w + cx / area / kx,
      area.abs() / 10000,
      area.abs() / ((n - s) * ky * (e - w) * kx),
    );
  }

  /// Joins the pieces of an outline into rings that all turn the same way.
  static List<List<(double, double)>> _closed(List<List<(double, double)>> parts) {
    final left = [...parts], out = <List<(double, double)>>[];
    while (left.isNotEmpty) {
      final r = [...left.removeLast()];
      var grown = true;
      while (grown && r.first != r.last) {
        grown = false;
        for (final p in left) {
          if (p.first == r.last) {
            r.addAll(p.skip(1));
          } else if (p.last == r.last) {
            r.addAll(p.reversed.skip(1));
          } else {
            continue;
          }
          left.remove(p);
          grown = true;
          break;
        }
      }
      if (r.first != r.last) continue;
      var a = 0.0;
      for (var i = 0; i + 1 < r.length; i++) {
        a += (r[i].$2 - r[0].$2) * (r[i + 1].$1 - r[0].$1) -
            (r[i + 1].$2 - r[0].$2) * (r[i].$1 - r[0].$1);
      }
      out.add(a < 0 ? r.reversed.toList() : r);
    }
    return out;
  }

  Future<List<Landmark>?> tile(int x, int y) async {
    final key = _key(x, y);
    if (_mem[key] case final hit?) return hit;
    final file = await _file(key);
    List<Landmark>? old;
    try {
      if (file != null && await file.exists()) {
        old = [
          for (final j in jsonDecode(await file.readAsString()) as List)
            Landmark.read(j as List),
        ];
        if (DateTime.now().difference(await file.lastModified()) < _fresh) {
          return _keep(key, old);
        }
      }
    } catch (_) {}
    final f = _failed[key];
    if (f != null && DateTime.now().difference(f).inSeconds < 120) return old;
    final raw = await _api.query(_query(TransitNet.boxOf(x, y, zoom)),
        minGap: const Duration(milliseconds: 900));
    if (raw is! Map || raw['elements'] is! List || raw['remark'] != null) {
      _failed[key] = DateTime.now();
      return old;
    }
    final list = await Isolate.run(() => parse(raw['elements'] as List));
    try {
      await file?.writeAsString(jsonEncode(list));
    } catch (_) {}
    return _keep(key, list);
  }

  List<Landmark> _keep(String key, List<Landmark> l) {
    if (_mem.length > 40) _mem.remove(_mem.keys.first);
    return _mem[key] = l;
  }

  Future<File?> _file(String key) async {
    try {
      _dir ??= await Directory(
              '${(await getApplicationCacheDirectory()).path}/landmarks')
          .create(recursive: true);
      return File('${_dir!.path}/$key.json');
    } catch (_) {
      return null;
    }
  }
}
