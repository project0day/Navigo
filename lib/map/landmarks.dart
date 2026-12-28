import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/dlog.dart';
import '../core/geo_math.dart' show distanceM;
import '../offline/pack.dart';
import '../core/app_state.dart' show LuxPlace;
import '../places/french_places.dart';
import '../places/geocoding.dart' show photonHeaders;
import '../places/place_sources.dart';
import '../route/overpass.dart';
import 'transit_net.dart';

class Landmark {
  const Landmark(this.name, this.kind, this.lat, this.lon, this.ha);
  final String name;

  /// park, mall, store or hospital.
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
        'hospital' => ha >= 5
            ? 11
            : ha >= 1
                ? 12
                : 13,
        'mall' => ha >= 2 ? 11 : 12,
        _ => ha >= 3 ? 12 : 13,
      };

  double get weight => switch (kind) {
        'park' => ha,
        'hospital' => 40 + ha * 14,
        'mall' => 30 + ha * 12,
        _ => ha * 12,
      };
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

  static String _key(int x, int y) => 'land2_${x}_$y';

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
        'wr["amenity"="hospital"]["name"]($box);'
        ');out geom qt;';
  }

  /// The same from the search server: quick, but only boxes for outlines
  /// and the fifty nearest of a kind.
  Future<(List<Landmark>, bool)?> _quick(int x, int y, {bool only = false}) async {
    final (s, w, n, e) = TransitNet.boxOf(x, y, zoom);
    final la = (s + n) / 2, lo = (w + e) / 2;
    final km = distanceM(s, w, n, e) / 2000;
    final all = <String, Landmark>{};
    void add(Iterable<Landmark> l) {
      for (final m in l) {
        if (m.lat < s || m.lat >= n || m.lon < w || m.lon >= e) continue;
        all['${m.name}|${(m.lat * 60).round()}|${(m.lon * 40).round()}'] = m;
      }
    }

    // In France an open table has them, without bothering the search server.
    var listed = PlaceSources.inFrance(la, lo);
    if (listed) {
      final got = await Future.wait([
        for (final k in ['hospital', if (!only) 'mall'])
          FrenchPlaces.I.within(k, la, lo, (km * 1000).round()),
      ]);
      listed = got.every((l) => l != null);
      add([
        for (final l in got)
          for (final p in l ?? const <LuxPlace>[])
            if (p.category == 'hospital' || p.category == 'mall')
              Landmark(p.name, p.category!, p.lat, p.lon, 1.2),
      ]);
    }
    if (listed && only) return (_sorted(all), true);
    if (_rest?.isAfter(DateTime.now()) ?? false) {
      return all.isEmpty ? null : (_sorted(all), false);
    }
    final asks = [
      if (!listed) (la, lo, km, 'amenity:hospital'),
      if (!only) ...[
        if (!listed) (la, lo, km, 'shop:mall'),
        for (final a in [(s + la) / 2, (la + n) / 2])
          for (final o in [(w + lo) / 2, (lo + e) / 2])
            (a, o, km / 2, 'leisure:park'),
      ],
    ];
    try {
      for (final (i, (a, o, r, tag)) in asks.indexed) {
        if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 1200));
        final res = await http
            .get(
                Uri.https('photon.komoot.io', 'reverse', {
                  'lat': a.toStringAsFixed(4),
                  'lon': o.toStringAsFixed(4),
                  'radius': r.toStringAsFixed(1),
                  'limit': '50',
                  'osm_tag': tag,
                }),
                headers: photonHeaders)
            .timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
        add(parseQuick(jsonDecode(utf8.decode(res.bodyBytes))));
      }
      _strikes = 0;
    } catch (e) {
      DLog.w('marks', 'quick $e');
      // Names on the map must never cost the search its server.
      _rest = DateTime.now().add(Duration(minutes: 15 << math.min(_strikes++, 4)));
      return all.isEmpty ? null : (_sorted(all), false);
    }
    return (_sorted(all), true);
  }

  DateTime? _rest;
  int _strikes = 0;

  static List<Landmark> _sorted(Map<String, Landmark> all) =>
      all.values.toList()..sort((a, b) => b.weight.compareTo(a.weight));

  static List<Landmark> parseQuick(Object? json) {
    final out = <Landmark>[];
    if (json is! Map || json['features'] is! List) return out;
    for (final f in json['features'] as List) {
      if (f case {
        'geometry': {'coordinates': [final num lon, final num lat]},
        'properties': final Map p,
      }) {
        final name = p['name'];
        if (name is! String || name.trim().isEmpty) continue;
        final kind = switch (p['osm_value']) {
          'hospital' => 'hospital',
          'mall' => 'mall',
          'park' => 'park',
          _ => '',
        };
        var ha = 0.0;
        if (p['extent'] case [final num w, final num n, final num e, final num s]) {
          // An outline fills about half of its box.
          ha = (n - s).abs() * 111.32 * (e - w).abs() * 111.32 *
              math.cos(lat * math.pi / 180) * 100 * 0.55;
        }
        if (kind.isEmpty || kind == 'park' && ha < 2.5) continue;
        out.add(Landmark(name.trim(), kind, lat.toDouble(), lon.toDouble(), ha));
      }
    }
    return out;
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
      final kind = tags['amenity'] == 'hospital'
          ? 'hospital'
          : shop == null
          ? 'park'
          : shop == 'mall'
              ? 'mall'
              : 'store';
      if (kind == 'park' && ha < 2.5 ||
          kind != 'park' && kind != 'hospital' && ha < 0.7) {
        continue;
      }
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
    if (await RegionPacks.I.text('land', '${x}_$y') case final own?) {
      // Packs were cut before hospitals were asked for.
      final aid = await _file('aid_$key');
      var sick = await _read(aid);
      if (sick == null) {
        final got = await _quick(x, y, only: true);
        sick = got?.$1;
        if (got != null && got.$2) unawaited(_write(aid, got.$1));
      }
      return _keep(key, [
        ...?sick,
        if (own.isNotEmpty)
          for (final j in jsonDecode(own) as List) Landmark.read(j as List),
      ]);
    }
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
    final fast = await _file('fast_$key');
    var quick = await _read(fast);
    if (quick == null) {
      final got = await _quick(x, y);
      quick = got?.$1;
      if (got != null && got.$2) unawaited(_write(fast, got.$1));
    }
    if (quick != null && quick.isNotEmpty) {
      unawaited(_full(x, y, key, file));
      return _keep(key, quick);
    }
    return await _full(x, y, key, file) ?? old;
  }

  Future<List<Landmark>?> _read(File? f) async {
    try {
      if (f == null || !await f.exists()) return null;
      if (DateTime.now().difference(await f.lastModified()) > _fresh) return null;
      return [
        for (final j in jsonDecode(await f.readAsString()) as List)
          Landmark.read(j as List),
      ];
    } catch (_) {
      return null;
    }
  }

  static Future<void> _write(File? f, List<Landmark> l) async {
    try {
      await f?.writeAsString(jsonEncode(l));
    } catch (_) {}
  }

  /// Real outlines, when a server of theirs answers; for the next start if
  /// the quick ones are up already.
  Future<List<Landmark>?> _full(int x, int y, String key, File? file) async {
    final raw = await _api.query(_query(TransitNet.boxOf(x, y, zoom)),
        minGap: const Duration(milliseconds: 900));
    if (raw is! Map || raw['elements'] is! List || raw['remark'] != null) {
      _failed[key] = DateTime.now();
      return null;
    }
    final list = await Isolate.run(() => parse(raw['elements'] as List));
    await _write(file, list);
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
