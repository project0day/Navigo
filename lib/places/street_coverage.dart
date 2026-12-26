/// Street photo coverage as one thin line per road.
///
/// A capture tile holds every pass of every year, scattered by GPS noise:
/// drawn raw, a busy street turns into a solid band. Here the passes only
/// mark which pieces of the road network have photos, and the roads
/// themselves are drawn. The passes stay in memory to pick one near a point.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// One capture pass near a point.
class PassHit {
  PassHit(
      this.seq, this.image, this.when, this.pano, this.dist, this.score);
  final String seq;

  /// Any one picture of the pass.
  final int image;
  final DateTime when;
  final bool pano;
  final double dist, score;
}

class CoverageJob {
  const CoverageJob(
      {required this.x,
      required this.y,
      required this.roads,
      this.mly,
      this.pmx,
      this.dir});

  /// Tile at [Coverage.z]; url templates; cache folder.
  final int x, y;
  final String roads;
  final String? mly, pmx, dir;
}

class CoverageTile {
  CoverageTile._(this.x, this.y, this.lines, this._pts, this._off, this._seq,
      this._when, this._pano, this._img, this.pmxPasses, this.stats,
      this.complete);

  final int x, y;

  /// Covered road pieces, lon/lat, ready for a MultiLineString.
  final List<List<List<double>>> lines;

  final Int16List _pts;
  final Int32List _off;
  final List<String> _seq;
  final Int64List _when;
  final Uint8List _pano;
  final Int64List _img;

  /// Passes from this index on are Panoramax ones.
  final int pmxPasses;
  final String stats;

  /// False when a source failed, so the tile is worth asking for again.
  final bool complete;

  double _metres() {
    final n = math.pi * (1 - 2 * (y + 0.5) / (1 << Coverage.z));
    final lat = math.atan((math.exp(n) - math.exp(-n)) / 2);
    return 40075016.7 * math.cos(lat) / (1 << Coverage.z) / 4096;
  }

  /// Passes within [radius] metres, best first: near, recent, by daylight.
  List<PassHit> near(double lat, double lon, double radius, {int max = 4}) {
    final n = 1 << Coverage.z;
    final r = lat * math.pi / 180;
    final px = ((lon + 180) / 360 * n - x) * 4096;
    final py = ((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n -
            y) *
        4096;
    final m = _metres(), lim = radius / m;
    final now = DateTime.now();
    final out = <PassHit>[];
    for (var i = 0; i < pmxPasses; i++) {
      final d = _dist(i, px, py, lim);
      if (d > lim) continue;
      final t = DateTime.fromMillisecondsSinceEpoch(_when[i], isUtc: true);
      final age = (now.difference(t).inDays / 365).clamp(0, 12);
      final sun = (t.hour + t.minute / 60 + lon / 15) % 24;
      final dark = sun < 8 || sun > 17.5;
      final metres = d * m;
      out.add(PassHit(_seq[i], _img[i], t, _pano[i] == 1, metres,
          metres + age * 2 + (dark ? 18 : 0) - (_pano[i] == 1 ? 12 : 0)));
    }
    out.sort((a, b) => a.score.compareTo(b.score));
    return out.length > max ? out.sublist(0, max) : out;
  }

  bool pmxNear(double lat, double lon, double radius) {
    final n = 1 << Coverage.z;
    final r = lat * math.pi / 180;
    final px = ((lon + 180) / 360 * n - x) * 4096;
    final py = ((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n -
            y) *
        4096;
    final lim = radius / _metres();
    for (var i = pmxPasses; i < _off.length - 1; i++) {
      if (_dist(i, px, py, lim) <= lim) return true;
    }
    return false;
  }

  double _dist(int i, double px, double py, double lim) {
    var best = double.infinity;
    final a = _off[i], b = _off[i + 1];
    for (var k = a; k < b; k += 2) {
      final x1 = _pts[k].toDouble(), y1 = _pts[k + 1].toDouble();
      if (k + 2 >= b) {
        if (b - a == 2) {
          best = math.sqrt((px - x1) * (px - x1) + (py - y1) * (py - y1));
        }
        break;
      }
      final x2 = _pts[k + 2].toDouble(), y2 = _pts[k + 3].toDouble();
      if (math.min(x1, x2) - lim > px ||
          math.max(x1, x2) + lim < px ||
          math.min(y1, y2) - lim > py ||
          math.max(y1, y2) + lim < py) {
        continue;
      }
      final dx = x2 - x1, dy = y2 - y1, l2 = dx * dx + dy * dy;
      final t =
          l2 == 0 ? 0.0 : (((px - x1) * dx + (py - y1) * dy) / l2).clamp(0.0, 1.0);
      final ex = px - x1 - t * dx, ey = py - y1 - t * dy;
      final d = math.sqrt(ex * ex + ey * ey);
      if (d < best) best = d;
    }
    return best;
  }
}

class Coverage {
  static const z = 13;

  static (int, int) tileOf(double lat, double lon) {
    final n = 1 << z;
    final r = lat * math.pi / 180;
    return (
      ((lon + 180) / 360 * n).floor(),
      ((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n).floor(),
    );
  }

  static Future<CoverageTile> load(CoverageJob job) =>
      Isolate.run(() => _run(job));

  static Future<CoverageTile> _run(CoverageJob job) async {
    final sw = Stopwatch()..start();
    final client = http.Client();
    var ok = true;
    Future<Uint8List?> get(String? tpl, String tag, int z, int x, int y) async {
      if (tpl == null) return null;
      final f = job.dir == null ? null : File('${job.dir}/$tag-$z-$x-$y.gz');
      try {
        if (f != null && await f.exists()) {
          final age = DateTime.now().difference(await f.lastModified());
          if (age.inDays < 14) {
            return Uint8List.fromList(gzip.decode(await f.readAsBytes()));
          }
        }
      } catch (_) {}
      try {
        final r = await client
            .get(Uri.parse(tpl
                .replaceFirst('{z}', '$z')
                .replaceFirst('{x}', '$x')
                .replaceFirst('{y}', '$y')))
            .timeout(const Duration(seconds: 20));
        if (r.statusCode == 204 || r.statusCode == 404) return Uint8List(0);
        if (r.statusCode != 200) {
          ok = false;
          return null;
        }
        if (f != null) {
          try {
            await f.parent.create(recursive: true);
            final t = File('${f.path}.${sw.elapsedMicroseconds}');
            await t.writeAsBytes(gzip.encode(r.bodyBytes));
            await t.rename(f.path);
          } catch (_) {}
        }
        return r.bodyBytes;
      } catch (_) {
        ok = false;
        return null;
      }
    }

    try {
      final subs = [
        for (var i = 0; i < 4; i++) (job.x * 2 + (i & 1), job.y * 2 + (i >> 1)),
      ];
      final got = await Future.wait([
        get(job.mly, 'mly', z, job.x, job.y),
        for (final s in subs) get(job.roads, 'road', z + 1, s.$1, s.$2),
        for (final s in subs) get(job.pmx, 'pmx', z + 1, s.$1, s.$2),
      ]);
      final net = sw.elapsedMilliseconds;
      final t = build(job.x, job.y, got[0], got.sublist(1, 5), got.sublist(5),
          complete: ok);
      return CoverageTile._(t.x, t.y, t.lines, t._pts, t._off, t._seq, t._when,
          t._pano, t._img, t.pmxPasses,
          '${t.stats} net=${net}ms cpu=${sw.elapsedMilliseconds - net}ms', ok);
    } finally {
      client.close();
    }
  }

  static const _rank = {
    'motorway': 0, 'trunk': 0, 'primary': 0, 'secondary': 0, 'tertiary': 0,
    'minor': 1, 'busway': 1, 'service': 2, 'track': 2, 'path': 3,
  };

  /// Tile [x],[y] from raw vector tiles: the capture tile itself and its four
  /// children for roads and Panoramax, ordered left-right, top-bottom.
  static CoverageTile build(int x, int y, Uint8List? mly, List<Uint8List?> roads,
      List<Uint8List?> pmx,
      {bool complete = true}) {
    final n = 1 << z;
    final lat0 = math.pi * (1 - 2 * (y + 0.5) / n);
    final latR = math.atan((math.exp(lat0) - math.exp(-lat0)) / 2);
    final unit = 40075016.7 * math.cos(latR) / n / 4096;

    final pts = <int>[], off = <int>[0];
    final seq = <String>[], when = <int>[], pano = <int>[], img = <int>[];
    void keep(List<int> p) {
      for (final v in p) {
        pts.add(v.clamp(-32000, 32000));
      }
      off.add(pts.length);
    }

    if (mly != null) {
      _layer(mly, 'sequence', (props, parts) {
        final id = props['id'];
        if (id is! String) return;
        for (final p in parts) {
          seq.add(id);
          when.add((props['captured_at'] as int?) ?? 0);
          pano.add(props['is_pano'] == true || props['is_pano'] == 1 ? 1 : 0);
          img.add((props['image_id'] as int?) ?? 0);
          keep(p);
        }
      });
    }
    final split = seq.length;
    for (var q = 0; q < pmx.length; q++) {
      final b = pmx[q];
      if (b == null) continue;
      _layer(b, 'sequences', (props, parts) {
        for (final p in parts) {
          seq.add('');
          when.add(0);
          pano.add(0);
          img.add(0);
          keep(_shrink(p, q));
        }
      });
    }

    // Which 8 m cells were driven through, and in which of 8 directions.
    const cell = 8.0, pad = 4;
    final step = cell / unit;
    final w = (4096 / step).ceil() + pad * 2;
    final raw = Uint8List(w * w);
    int at(double v) => (v / step).floor() + pad;
    int bin(double dx, double dy) =>
        ((math.atan2(dy, dx) / math.pi * 8).round() + 16) % 8;
    for (var i = 0; i < seq.length; i++) {
      for (var k = off[i]; k + 3 < off[i + 1]; k += 2) {
        final x1 = pts[k], y1 = pts[k + 1];
        final dx = (pts[k + 2] - x1).toDouble(), dy = (pts[k + 3] - y1).toDouble();
        final len = math.sqrt(dx * dx + dy * dy);
        // A long gap is a GPS jump, not a street.
        if (len == 0 || len * unit > 120) continue;
        final bit = 1 << bin(dx, dy);
        final s = math.max(1, (len / step * 1.5).ceil());
        for (var j = 0; j <= s; j++) {
          final cx = at(x1 + dx * j / s), cy = at(y1 + dy * j / s);
          if (cx < 0 || cy < 0 || cx >= w || cy >= w) continue;
          raw[cy * w + cx] |= bit;
        }
      }
    }
    Uint8List grow(Uint8List src, int r) {
      final h = Uint8List(w * w), out = Uint8List(w * w);
      for (var yy = 0; yy < w; yy++) {
        for (var xx = 0; xx < w; xx++) {
          final v = src[yy * w + xx];
          if (v == 0) continue;
          for (var d = math.max(0, xx - r); d <= math.min(w - 1, xx + r); d++) {
            h[yy * w + d] |= v;
          }
        }
      }
      for (var yy = 0; yy < w; yy++) {
        for (var xx = 0; xx < w; xx++) {
          final v = h[yy * w + xx];
          if (v == 0) continue;
          for (var d = math.max(0, yy - r); d <= math.min(w - 1, yy + r); d++) {
            out[d * w + xx] |= v;
          }
        }
      }
      return out;
    }

    final mask = grow(raw, 2);

    final byRank = <int, List<List<int>>>{};
    for (var q = 0; q < roads.length; q++) {
      final b = roads[q];
      if (b == null) continue;
      _layer(b, 'transportation', (props, parts) {
        final r = _rank[props['class']];
        if (r == null || props['subclass'] == 'platform') return;
        if (props['subclass'] == 'steps' || props['indoor'] == 1) return;
        for (final p in parts) {
          (byRank[r] ??= []).add(_shrink(p, q));
        }
      });
    }

    final lines = <List<List<double>>>[];
    List<double> geo(double px, double py) {
      final m = math.pi * (1 - 2 * (y + py / 4096) / n);
      double r6(double v) => (v * 1e6).roundToDouble() / 1e6;
      return [
        r6((x + px / 4096) / n * 360 - 180),
        r6(math.atan((math.exp(m) - math.exp(-m)) / 2) * 180 / math.pi),
      ];
    }

    var taken = Uint8List(w * w);
    for (var rank = 0; rank < 4; rank++) {
      final drawn = Uint8List(w * w);
      for (final p in byRank[rank] ?? const <List<int>>[]) {
        // Resample along the road, then cut it into covered runs.
        final sx = <double>[], sy = <double>[];
        final hit = <bool>[], vert = <bool>[];
        final bits = <int>[];
        for (var k = 0; k + 3 < p.length; k += 2) {
          final x1 = p[k].toDouble(), y1 = p[k + 1].toDouble();
          final dx = p[k + 2] - x1, dy = p[k + 3] - y1;
          final len = math.sqrt(dx * dx + dy * dy);
          if (len == 0) continue;
          final b = bin(dx, dy);
          final want = (1 << b) | (1 << ((b + 1) % 8)) | (1 << ((b + 7) % 8));
          final s = math.max(1, (len / step).round());
          for (var j = sx.isEmpty ? 0 : 1; j <= s; j++) {
            final px = x1 + dx * j / s, py = y1 + dy * j / s;
            final cx = at(px), cy = at(py);
            final inside =
                px >= 0 && py >= 0 && px <= 4096 && py <= 4096;
            final i = inside ? cy * w + cx : -1;
            sx.add(px);
            sy.add(py);
            bits.add(1 << b);
            vert.add(j == 0 || j == s);
            hit.add(inside &&
                mask[i] & want != 0 &&
                // Side paths next to a drawn street would double its line.
                (rank < 2 || taken[i] & want == 0));
          }
        }
        // Bridge short holes, drop short scraps.
        for (var a = 0; a < hit.length;) {
          var b = a;
          while (b < hit.length && hit[b] == hit[a]) {
            b++;
          }
          if (!hit[a] && a > 0 && b < hit.length && b - a <= 5 && rank < 2) {
            hit.fillRange(a, b, true);
          }
          a = b;
        }
        for (var a = 0; a < hit.length;) {
          var b = a;
          while (b < hit.length && hit[b] == hit[a]) {
            b++;
          }
          final whole = a == 0 && b == hit.length;
          final min = rank < 2 ? 4 : 11;
          if (hit[a] && b - a >= 2 && (b - a >= min || (whole && rank < 2))) {
            final line = <List<double>>[];
            for (var i = a; i < b; i++) {
              if (i == a || i == b - 1 || vert[i]) line.add(geo(sx[i], sy[i]));
              final cx = at(sx[i]), cy = at(sy[i]);
              drawn[cy * w + cx] |= bits[i];
            }
            lines.add(line);
          }
          a = b;
        }
      }
      if (rank > 0) {
        final g = grow(drawn, 3);
        for (var i = 0; i < taken.length; i++) {
          taken[i] |= g[i];
        }
      } else {
        taken = grow(drawn, 3);
      }
    }

    return CoverageTile._(
        x,
        y,
        lines,
        Int16List.fromList(pts),
        Int32List.fromList(off),
        seq,
        Int64List.fromList(when),
        Uint8List.fromList(pano),
        Int64List.fromList(img),
        split,
        'passes=$split+${seq.length - split} lines=${lines.length}',
        complete);
  }

  /// Child tile [q] coordinates into the parent tile.
  static List<int> _shrink(List<int> p, int q) => [
        for (var i = 0; i < p.length; i++)
          ((i.isEven ? (q & 1) * 4096 : (q >> 1) * 4096) + p[i]) >> 1,
      ];

  static void _layer(Uint8List b, String want,
      void Function(Map<String, Object?> props, List<List<int>> parts) f) {
    final r = _Pb(b, 0, b.length);
    while (r.more) {
      final tag = r.varint();
      if (tag >> 3 != 3 || tag & 7 != 2) {
        r.skip(tag & 7);
        continue;
      }
      final len = r.varint();
      final end = r.i + len;
      final keys = <String>[], vals = <Object?>[], feats = <(int, int)>[];
      String? name;
      final l = _Pb(b, r.i, end);
      while (l.more) {
        final t = l.varint();
        switch (t) {
          case 0x0a:
            name = l.str();
          case 0x12:
            final n = l.varint();
            feats.add((l.i, l.i + n));
            l.i += n;
          case 0x1a:
            keys.add(l.str());
          case 0x22:
            final n = l.varint();
            vals.add(_value(b, l.i, l.i + n));
            l.i += n;
          default:
            l.skip(t & 7);
        }
        if (name != null && name != want) break;
      }
      r.i = end;
      if (name != want) continue;
      for (final (a, z) in feats) {
        final p = _Pb(b, a, z);
        final props = <String, Object?>{};
        var parts = const <List<int>>[];
        var type = 0;
        while (p.more) {
          final t = p.varint();
          switch (t) {
            case 0x12:
              final e = p.varint() + p.i;
              while (p.i < e) {
                final k = p.varint(), v = p.varint();
                if (k < keys.length && v < vals.length) props[keys[k]] = vals[v];
              }
            case 0x18:
              type = p.varint();
            case 0x22:
              final e = p.varint() + p.i;
              parts = _geom(p, e);
            default:
              p.skip(t & 7);
          }
        }
        if (type == 2) f(props, parts);
      }
    }
  }

  static List<List<int>> _geom(_Pb p, int end) {
    final out = <List<int>>[];
    var x = 0, y = 0;
    while (p.i < end) {
      final c = p.varint();
      final op = c & 7;
      if (op == 7) continue;
      for (var n = c >> 3; n > 0; n--) {
        x += p.zig();
        y += p.zig();
        if (op == 1) out.add([]);
        if (out.isNotEmpty) out.last..add(x)..add(y);
      }
    }
    return out;
  }

  static Object? _value(Uint8List b, int a, int z) {
    final p = _Pb(b, a, z);
    Object? v;
    while (p.more) {
      final t = p.varint();
      switch (t) {
        case 0x0a:
          v = p.str();
        case 0x20 || 0x28:
          v = p.varint();
        case 0x30:
          v = p.zig();
        case 0x38:
          v = p.varint() != 0;
        default:
          p.skip(t & 7);
      }
    }
    return v;
  }
}

class _Pb {
  _Pb(this.b, this.i, this.end);
  final Uint8List b;
  int i;
  final int end;

  bool get more => i < end;

  int varint() {
    var r = 0, s = 0;
    while (true) {
      final c = b[i++];
      r |= (c & 127) << s;
      if (c < 128) return r;
      s += 7;
    }
  }

  int zig() {
    final v = varint();
    return (v >> 1) ^ -(v & 1);
  }

  String str() {
    final n = varint();
    i += n;
    return utf8.decode(Uint8List.sublistView(b, i - n, i), allowMalformed: true);
  }

  void skip(int w) {
    switch (w) {
      case 0:
        varint();
      case 1:
        i += 8;
      case 2:
        final n = varint();
        i += n;
      case 5:
        i += 4;
      default:
        i = end;
    }
  }
}
