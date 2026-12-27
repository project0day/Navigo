import 'dart:isolate';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

class Fire {
  const Fire(this.lat, this.lon, this.count, this.power, this.seen,
      [this.from = 0]);
  final double lat, lon;

  /// Satellite pixels merged here, and their radiated power in MW.
  final int count;
  final double power;
  final DateTime seen;

  /// The zoom it shows from: far away only the strongest of a crowd does.
  final int from;
}

/// Hot spots of the last 24 hours seen by the VIIRS satellites, NASA FIRMS.
class FireService {
  FireService._();
  static final FireService I = FireService._();

  static const _base = 'https://firms.modaps.eosdis.nasa.gov/data/active_fire';
  static const _live = Duration(minutes: 30);

  static const _regions = <(String, double, double, double, double)>[
    ('Europe', 34, -25, 72, 45),
    ('Northern_and_Central_Africa', -1, -26, 37.5, 60),
    ('Southern_Africa', -36, 8, 0, 52),
    ('Russia_Asia', 35, 30, 82, 180),
    ('South_Asia', 5, 55, 36, 100),
    ('SouthEast_Asia', -11, 92, 30, 160),
    ('Australia_NewZealand', -50, 110, -9, 180),
    ('USA_contiguous_and_Hawaii', 17, -161, 50, -65),
    ('Canada', 41, -142, 84, -52),
    ('Alaska', 50, -180, 72, -129),
    ('Central_America', 7, -119, 33, -58),
    ('South_America', -57, -83, 14, -33),
  ];

  static List<String> regionsFor(double lat, double lon) => [
        for (final r in _regions)
          if (lat >= r.$2 && lat <= r.$4 && lon >= r.$3 && lon <= r.$5) r.$1,
      ].take(2).toList();

  final Map<String, (DateTime, List<Fire>)> _cache = {};
  final Map<String, Future<List<Fire>?>> _busy = {};

  /// Null when nothing could be loaded.
  Future<List<Fire>?> around(double lat, double lon) async {
    final got = await Future.wait([
      for (final r in regionsFor(lat, lon)) _busy[r] ??= _region(r),
    ]);
    if (got.isNotEmpty && got.every((g) => g == null)) return null;
    return [for (final g in got) ...?g];
  }

  Future<List<Fire>?> _region(String r) async {
    final hit = _cache[r];
    try {
      if (hit != null && DateTime.now().difference(hit.$1) < _live) {
        return hit.$2;
      }
      final files = await Future.wait([
        for (final (dir, id) in const [
          ('noaa-20-viirs-c2', 'J1'),
          ('noaa-21-viirs-c2', 'J2'),
        ])
          _csv('$_base/$dir/csv/${id}_VIIRS_C2_${r}_24h.csv'),
      ]);
      final ok = files.nonNulls.toList();
      if (ok.isEmpty) return hit?.$2;
      final list = await Isolate.run(() => parse(ok));
      if (_cache.length > 3) _cache.clear();
      _cache[r] = (DateTime.now(), list);
      return list;
    } catch (_) {
      return hit?.$2;
    } finally {
      _busy.remove(r);
    }
  }

  static Future<String?> _csv(String url) async {
    try {
      final r =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 25));
      return r.statusCode == 200 && r.body.startsWith('latitude')
          ? r.body
          : null;
    } catch (_) {
      return null;
    }
  }

  /// Pixels closer than about 1.5 km are one fire. Low-confidence pixels and
  /// lone faint ones, mostly chimneys, are left out.
  static List<Fire> parse(List<String> files) {
    final spots = <(double, double, double, DateTime)>[];
    for (final f in files) {
      final rows = f.split('\n');
      final head = rows.first.trim().split(',');
      int col(String n) => head.indexOf(n);
      final la = col('latitude'), lo = col('longitude'), fr = col('frp');
      final da = col('acq_date'), ti = col('acq_time'), co = col('confidence');
      if ([la, lo, fr, da, ti, co].contains(-1)) continue;
      for (final row in rows.skip(1)) {
        final c = row.trim().split(',');
        if (c.length < head.length || c[co] == 'low') continue;
        final lat = double.tryParse(c[la]), lon = double.tryParse(c[lo]);
        final hm = c[ti].padLeft(4, '0');
        final at = DateTime.tryParse(
            '${c[da]}T${hm.substring(0, 2)}:${hm.substring(2)}:00Z');
        if (lat == null || lon == null || at == null) continue;
        spots.add((lat, lon, double.tryParse(c[fr]) ?? 0, at));
      }
    }
    spots.sort((a, b) => b.$3.compareTo(a.$3));
    const cell = 0.02;
    final grid = <(int, int), List<int>>{};
    final out = <Fire>[];
    for (final s in spots) {
      final gx = (s.$2 / cell).floor(), gy = (s.$1 / cell).floor();
      final k = math.cos(s.$1 * math.pi / 180);
      int? home;
      for (var i = gx - 2; i <= gx + 2 && home == null; i++) {
        for (var j = gy - 1; j <= gy + 1 && home == null; j++) {
          for (final h in grid[(i, j)] ?? const <int>[]) {
            final dy = (out[h].lat - s.$1) * 111.32;
            final dx = (out[h].lon - s.$2) * 111.32 * k;
            if (dx * dx + dy * dy < 1.5 * 1.5) {
              home = h;
              break;
            }
          }
        }
      }
      if (home == null) {
        (grid[(gx, gy)] ??= []).add(out.length);
        out.add(Fire(s.$1, s.$2, 1, s.$3, s.$4));
      } else {
        final f = out[home];
        out[home] = Fire(f.lat, f.lon, f.count + 1, f.power + s.$3,
            s.$4.isAfter(f.seen) ? s.$4 : f.seen);
      }
    }
    return thin([for (final f in out) if (f.count > 1 || f.power >= 1.5) f]);
  }

  static const _apart = 46.0, _all = 11;

  /// Gives every fire the zoom where it is the strongest within a badge.
  static List<Fire> thin(List<Fire> all) {
    var rest = [...all]..sort((a, b) => b.power.compareTo(a.power));
    final out = <Fire>[];
    final kept = <(double, double)>[];
    for (var z = 0; z <= _all && rest.isNotEmpty; z++) {
      final world = 512.0 * (1 << z);
      final grid = <(int, int), List<(double, double)>>{};
      bool put(double x, double y) {
        final px = x * world, py = y * world;
        final gx = px ~/ _apart, gy = py ~/ _apart;
        for (var i = gx - 1; i <= gx + 1; i++) {
          for (var j = gy - 1; j <= gy + 1; j++) {
            for (final o in grid[(i, j)] ?? const <(double, double)>[]) {
              final dx = o.$1 - px, dy = o.$2 - py;
              if (dx * dx + dy * dy < _apart * _apart) return false;
            }
          }
        }
        (grid[(gx, gy)] ??= []).add((px, py));
        return true;
      }

      for (final k in kept) {
        put(k.$1, k.$2);
      }
      final later = <Fire>[];
      for (final f in rest) {
        final x = (f.lon + 180) / 360;
        final s = math.sin(f.lat.clamp(-85, 85) * math.pi / 180);
        final y = 0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi);
        if (z < _all && !put(x, y)) {
          later.add(f);
          continue;
        }
        kept.add((x, y));
        out.add(Fire(f.lat, f.lon, f.count, f.power, f.seen, z));
      }
      rest = later;
    }
    return out;
  }

  /// What a view at [zoom] needs, with some room to move and zoom in.
  static List<Fire> near(List<Fire> all, double lat, double lon, double zoom) {
    final far = room(zoom);
    return [
      for (final f in all)
        if (f.from <= zoom.floor() + 1 &&
            (f.lat - lat).abs() < far &&
            (f.lon - lon).abs() < far)
          f,
    ];
  }

  static double room(double zoom) =>
      math.max(1.5, 1000 / math.pow(2, zoom.floor()));
}
