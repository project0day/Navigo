import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';

import '../offline/pack.dart';
import '../route/overpass.dart';

enum NetKind { rail, bus }

/// Lines of public transport around a place, from OpenStreetMap route
/// relations. Tiles are kept on the phone for a month.
class TransitNet {
  TransitNet._();
  static final TransitNet I = TransitNet._();

  static const railZoom = 11, busZoom = 13;
  static const _fresh = Duration(days: 30);

  final Overpass _api = Overpass();
  final Map<String, NetTile> _mem = {};
  final Map<String, DateTime> _failed = {};
  Directory? _dir;

  static int zoomOf(NetKind k) => k == NetKind.rail ? railZoom : busZoom;

  static (int, int) tileOf(double lat, double lon, int z) {
    final n = 1 << z;
    final r = lat.clamp(-85.0, 85.0) * math.pi / 180;
    final y = (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2;
    return (
      ((lon + 180) / 360 * n).floor().clamp(0, n - 1),
      (y * n).floor().clamp(0, n - 1),
    );
  }

  static (double, double, double, double) boxOf(int x, int y, int z) {
    final n = 1 << z;
    double lat(int v) {
      final a = math.pi * (1 - 2 * v / n);
      return math.atan((math.exp(a) - math.exp(-a)) / 2) * 180 / math.pi;
    }

    return (lat(y + 1), x / n * 360 - 180, lat(y), (x + 1) / n * 360 - 180);
  }

  static String _key(NetKind k, int x, int y) => '${k.name}_${x}_$y';

  NetTile? peek(NetKind k, int x, int y) => _mem[_key(k, x, y)];

  Future<NetTile?> tile(NetKind k, int x, int y) async {
    final key = _key(k, x, y);
    final hit = _mem[key];
    if (hit != null && !hit.old) return hit;
    if (await RegionPacks.I.text(k.name, '${x}_$y') case final own?) {
      return _keep(
          key,
          own.isEmpty
              ? const NetTile({}, {}, [])
              : await Isolate.run(() => NetTile.decode(own)));
    }
    final file = await _file(key);
    var old = hit;
    if (old == null && file != null && await file.exists()) {
      try {
        final text = await file.readAsString();
        final late =
            DateTime.now().difference(await file.lastModified()) >= _fresh;
        old = await Isolate.run(() => NetTile.decode(text, late: late));
        // An old one serves at once and is renewed on the next call.
        return _keep(key, old!);
      } catch (_) {}
    }
    final f = _failed[key];
    if (f != null && DateTime.now().difference(f).inSeconds < 90) return old;
    final raw = await _api.query(
      _query(k, boxOf(x, y, zoomOf(k))),
      minGap: const Duration(milliseconds: 900),
    );
    if (raw is! Map || raw['elements'] is! List || raw['remark'] != null) {
      _failed[key] = DateTime.now();
      return old;
    }
    final (t, text) = await Isolate.run(() {
      final t = NetTile.parse(raw['elements'] as List);
      return (t, t.encode());
    });
    try {
      await file?.writeAsString(text);
    } catch (_) {}
    return _keep(key, t);
  }

  NetTile _keep(String key, NetTile t) {
    if (_mem.length > 48) _mem.remove(_mem.keys.first);
    return _mem[key] = t;
  }

  Future<File?> _file(String key) async {
    try {
      var d = _dir;
      if (d == null) {
        d = Directory('${(await getApplicationCacheDirectory()).path}/lines');
        await d.create(recursive: true);
        _dir = d;
        await for (final f in d.list()) {
          if (f is File &&
              DateTime.now().difference(await f.lastModified()) > _fresh * 2) {
            await f.delete();
          }
        }
      }
      return File('${d.path}/$key.json');
    } catch (_) {
      return null;
    }
  }

  static String _query(NetKind k, (double, double, double, double) b) {
    final box = [b.$1, b.$2, b.$3, b.$4].map((v) => v.toStringAsFixed(5)).join(',');
    final rels = k == NetKind.bus
        ? 'rel["route"~"^(bus|trolleybus)\$"]($box);'
        : 'rel["route"~"^(tram|subway|light_rail|monorail|funicular)\$"]($box);'
            'rel["route"="train"]["passenger"="suburban"]($box);'
            'rel["route"="train"]["service"="commuter"]($box);'
            'rel["route"="train"]["network"~"RER|S-Bahn"]($box);';
    final stops = k == NetKind.bus ? '' : 'node(r.r)($box);out qt;';
    return '[out:json][timeout:25];($rels)->.r;.r out body qt;'
        'way(r.r)($box);out ids geom qt;$stops';
  }

  /// Joins tiles into map features, off the main thread.
  static Future<NetShape> shape(NetKind k, List<NetTile> tiles) =>
      Isolate.run(() => NetBuilder(k, tiles).build());
}

class NetLine {
  const NetLine(this.mode, this.ref, this.colour, this.ways);
  final String mode, ref;
  final String? colour;
  final List<int> ways;
}

class NetStop {
  const NetStop(this.name, this.mode, this.lat, this.lon, [this.mark = '']);

  /// The sign over the entrance: rer, s, u, m or none.
  final String name, mode, mark;
  final double lat, lon;
}

class NetTile {
  const NetTile(this.ways, this.lines, this.stops, {this.old = false});

  /// Good enough to show until a new one is here.
  final bool old;

  /// Flat lat, lon pairs.
  final Map<int, List<double>> ways;
  final Map<String, NetLine> lines;
  final List<NetStop> stops;

  static String? hex(Object? v) {
    if (v is! String) return null;
    var s = v.trim().toUpperCase().replaceFirst('#', '');
    if (s.length == 3) s = s.split('').map((c) => '$c$c').join();
    return RegExp(r'^[0-9A-F]{6}$').hasMatch(s) ? '#$s' : _named[s];
  }

  static const _named = {
    'RED': '#D93025', 'BLUE': '#1A73E8', 'GREEN': '#1E8E3E',
    'YELLOW': '#F2C300', 'ORANGE': '#F28C00', 'PURPLE': '#8E44AD',
    'BROWN': '#8E6538', 'BLACK': '#30343A', 'PINK': '#EC6AA0',
    'GRAY': '#7D858F', 'GREY': '#7D858F', 'CYAN': '#18A7C4',
    'MAGENTA': '#C2187A', 'VIOLET': '#7D4FC4',
  };

  static final _inName = RegExp(
      r'(?:tram(?:way)?|bus|ligne|line|linie|lianes|l[ií]nea|metro|métro)\s+'
      r'([A-Z]?\d{1,3}[a-z]?|[A-Z])(?=[\s:]|$)',
      caseSensitive: false);

  static const signs = ['rer', 's', 'u', 'm'];
  static final _rer = RegExp(r'\bRER\b');
  static final _sBahn = RegExp(r'\bS-?Bahn\b', caseSensitive: false);
  static final _uBahn = RegExp(r'\bU-?Bahn\b', caseSensitive: false);

  static String signOf(Map tags) {
    final ref = '${tags['ref'] ?? ''}'.trim();
    final about = [
      for (final k in const ['network', 'name', 'brand', 'line', 'operator'])
        tags[k] ?? '',
    ].join('|');
    switch (tags['route']) {
      case 'subway':
        return RegExp(r'^U ?\d').hasMatch(ref) || _uBahn.hasMatch(about)
            ? 'u'
            : 'm';
      case 'train' || 'light_rail':
        if (_rer.hasMatch(about)) return 'rer';
        if (_sBahn.hasMatch(about)) return 's';
        if (RegExp(r'^U ?\d').hasMatch(ref)) return 'u';
    }
    return '';
  }

  static NetTile parse(List<dynamic> elements) {
    final ways = <int, List<double>>{};
    final lines = <String, NetLine>{};
    final modeOf = <int, (String, String)>{};
    final stops = <NetStop>[];
    for (final e in elements) {
      if (e is! Map || e['type'] != 'relation') continue;
      final tags = (e['tags'] as Map?) ?? const {};
      final mode = switch (tags['route']) {
        'subway' => 'metro',
        'bus' || 'trolleybus' => 'bus',
        'light_rail' || 'train' || 'monorail' => 'train',
        _ => 'tram',
      };
      final name = '${tags['name'] ?? ''}';
      final ref = '${tags['ref'] ?? _inName.firstMatch(name)?.group(1) ?? ''}'
          .trim();
      final colour = hex(tags['colour']);
      if (tags['route'] == 'train' && colour == null) continue;
      final own = <int>[];
      final sign = signOf(tags);
      for (final m in (e['members'] as List?) ?? const []) {
        final id = (m['ref'] as num).toInt();
        final role = '${m['role'] ?? ''}';
        if (m['type'] == 'way' && !role.startsWith('platform')) own.add(id);
        if (m['type'] == 'node' && role.startsWith('stop')) {
          // Regional trains call at the stations of a city line as well.
          if (modeOf[id]?.$2 case final s? when s.isNotEmpty) continue;
          modeOf[id] = (mode, sign);
        }
      }
      final key = ref.isEmpty
          ? '$mode|${colour ?? e['id']}'
          : '$mode|$ref|${tags['network'] ?? tags['operator'] ?? ''}';
      final was = lines[key];
      lines[key] = NetLine(mode, ref, was?.colour ?? colour,
          {...?was?.ways, ...own}.toList());
    }
    for (final e in elements) {
      if (e is! Map) continue;
      if (e['type'] == 'way') {
        ways[(e['id'] as num).toInt()] = [
          for (final p in (e['geometry'] as List?) ?? const [])
            if (p is Map) ...[
              (p['lat'] as num).toDouble(),
              (p['lon'] as num).toDouble(),
            ],
        ];
      } else if (e['type'] == 'node') {
        final mode = modeOf[(e['id'] as num).toInt()];
        final name = (e['tags'] as Map?)?['name'];
        if (mode == null || name is! String || name.isEmpty) continue;
        stops.add(NetStop(name, mode.$1, (e['lat'] as num).toDouble(),
            (e['lon'] as num).toDouble(), mode.$2));
      }
    }
    return NetTile(ways, {
      for (final l in lines.entries)
        l.key: NetLine(l.value.mode, l.value.ref, l.value.colour,
            l.value.ways.where(ways.containsKey).toList()),
    }, stops);
  }

  /// [short] writes each point as the way from the one before.
  String encode({bool short = false}) => jsonEncode({
        if (short) 'd': 1,
        'v': 2,
        'w': {
          for (final w in ways.entries)
            '${w.key}': _steps([for (final v in w.value) (v * 1e6).round()], short),
        },
        'l': [
          for (final l in lines.entries)
            [l.key, l.value.mode, l.value.ref, l.value.colour, l.value.ways],
        ],
        's': [for (final s in stops) [s.name, s.mode, s.lat, s.lon, s.mark]],
      });

  static List<int> _steps(List<int> v, bool short) => !short
      ? v
      : [for (var i = 0; i < v.length; i++) i < 2 ? v[i] : v[i] - v[i - 2]];

  static List<double> _points(List<dynamic> v, bool short) {
    if (!short) return [for (final p in v) (p as num) / 1e6];
    final at = [0, 0];
    return [
      for (var i = 0; i < v.length; i++)
        (at[i & 1] += (v[i] as num).toInt()) / 1e6,
    ];
  }

  static NetTile decode(String text, {bool late = false}) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    final short = j['d'] == 1;
    return NetTile(
      {
        for (final w in (j['w'] as Map).entries)
          int.parse(w.key as String): _points(w.value as List, short),
      },
      {
        for (final l in j['l'] as List)
          l[0] as String: NetLine(l[1] as String, l[2] as String,
              l[3] as String?, (l[4] as List).cast<int>()),
      },
      [
        for (final s in j['s'] as List)
          NetStop(
              s[0] as String,
              s[1] as String,
              (s[2] as num).toDouble(),
              (s[3] as num).toDouble(),
              (s as List).length > 4
                  ? s[4] as String
                  : s[1] == 'metro'
                      ? 'm'
                      : ''),
      ],
      old: late || j['v'] != 2,
    );
  }
}

class NetShape {
  const NetShape(this.lines, this.stops, [this.named = const []]);

  /// Names of the stations that carry a sign, as the map data spells them.
  final List<String> named;
  final List<Map<String, dynamic>> lines, stops;
}

class _Piece {
  _Piece(this.x0, this.y0, this.x1, this.y1, this.way, this.lines);
  final double x0, y0, x1, y1;
  final int way;
  final Set<int> lines;

  double get mx => (x0 + x1) / 2;
  double get my => (y0 + y1) / 2;

  double get turn => math.atan2(y1 - y0, x1 - x0);

  /// The point lies next to this piece, not past its ends.
  bool beside(double x, double y) {
    final dx = x1 - x0, dy = y1 - y0, l = math.sqrt(dx * dx + dy * dy);
    final t = ((x - x0) * dx + (y - y0) * dy) / l;
    return t >= -2 && t <= l + 2;
  }

  (double, double) nearest(double x, double y) {
    final dx = x1 - x0, dy = y1 - y0, l = dx * dx + dy * dy;
    final t = l == 0 ? 0.0 : (((x - x0) * dx + (y - y0) * dy) / l).clamp(0.0, 1.0);
    return (x0 + dx * t, y0 + dy * t);
  }
}

class _Run {
  _Run(this.pts, this.lines);
  List<(double, double)> pts;
  final Set<int> lines;
  String get sig => (lines.toList()..sort()).join(',');
}

/// Twin tracks become one line, and lines that share a street are laid side
/// by side.
class NetBuilder {
  NetBuilder(this.kind, List<NetTile> tiles) {
    final merged = <String, NetLine>{};
    for (final t in tiles) {
      _ways.addAll(t.ways);
      for (final l in t.lines.entries) {
        final was = merged[l.key];
        merged[l.key] = NetLine(l.value.mode, l.value.ref,
            was?.colour ?? l.value.colour, {...?was?.ways, ...l.value.ways}.toList());
      }
      _stops.addAll(t.stops);
    }
    _lines = merged.values.where((l) => l.ways.isNotEmpty).toList()
      ..sort(_order);
  }

  final NetKind kind;
  final Map<int, List<double>> _ways = {};
  final List<NetStop> _stops = [];
  late final List<NetLine> _lines;

  static const _cell = 40.0, _step = 30.0;
  /// How far apart, in metres, two tracks of one line and of different lines
  /// may be to count as one.
  double get _reach => kind == NetKind.rail ? 20 : 15;
  double get _apart => kind == NetKind.rail ? 9 : 15;

  double _lat0 = 0, _lon0 = 0, _kx = 1;
  static const _ky = 111320.0;

  final Map<(int, int), List<_Piece>> _grid = {};

  static int _order(NetLine a, NetLine b) {
    const rank = {'train': 0, 'metro': 1, 'tram': 2, 'bus': 3};
    final m = rank[a.mode]!.compareTo(rank[b.mode]!);
    if (m != 0) return m;
    final x = int.tryParse(a.ref), y = int.tryParse(b.ref);
    if (x != null && y != null) return x.compareTo(y);
    return a.ref.compareTo(b.ref);
  }

  NetShape build() {
    if (_ways.isEmpty) return NetShape(const [], _stopFeatures(), _named());
    final first = _ways.values.firstWhere((w) => w.length >= 2,
        orElse: () => const [0.0, 0.0]);
    _lat0 = first[0];
    _lon0 = first[1];
    _kx = _ky * math.cos(_lat0 * math.pi / 180);
    final runs = _prune(_chain(_runs()));
    _face(runs);
    return NetShape(
      [for (final r in runs) ..._features(r)],
      _stopFeatures(),
      _named(),
    );
  }

  List<_Run> _runs() {
    final on = <int, Set<int>>{};
    for (final (i, l) in _lines.indexed) {
      for (final w in l.ways) {
        (on[w] ??= {}).add(i);
      }
    }
    // In the order of travel: the first direction of a line is kept whole.
    final ids = {for (final l in _lines) ...l.ways}
        .where((w) => (_ways[w]?.length ?? 0) >= 4);
    final kept = <List<_Piece?>>[];
    for (final id in ids) {
      final row = <_Piece?>[];
      final fresh = <_Piece>[];
      for (final (x0, y0, x1, y1) in _cut(_ways[id]!)) {
        final twin = _near(x0, y0, x1, y1, id, on[id]!);
        if (twin != null) {
          twin.lines.addAll(on[id]!);
          row.add(null);
        } else {
          final p = _Piece(x0, y0, x1, y1, id, {...on[id]!});
          row.add(p);
          fresh.add(p);
        }
      }
      _drop(row);
      for (final p in fresh) {
        if (!row.contains(p)) continue;
        (_grid[((p.mx / _cell).floor(), (p.my / _cell).floor())] ??= []).add(p);
      }
      kept.add(row);
    }

    final out = <_Run>[];
    for (final row in kept) {
      _calm(row);
      _Run? run;
      void close(int way) {
        final r = run;
        run = null;
        if (r == null) return;
        r.pts = _joined(r.pts, way, r.lines);
        out.add(r);
      }

      for (final p in row) {
        if (p == null) {
          if (run != null) close(row.whereType<_Piece>().first.way);
          continue;
        }
        final r = run;
        if (r != null && _same(r.lines, p.lines)) {
          r.pts.add((p.x1, p.y1));
        } else {
          final from = r;
          if (from != null) {
            run = null;
            out.add(from);
          }
          run = _Run([(p.x0, p.y0), (p.x1, p.y1)], p.lines);
        }
      }
      if (run != null) close(row.whereType<_Piece>().first.way);
    }
    return out;
  }

  static bool _same(Set<int> a, Set<int> b) =>
      a.length == b.length && a.containsAll(b);

  /// Scraps between two matched stretches belong to the twin as well.
  static void _drop(List<_Piece?> row) {
    for (var i = 1; i < row.length - 1; i++) {
      if (row[i] == null || row[i - 1] != null) continue;
      var len = 0.0, k = i;
      while (k < row.length && row[k] != null) {
        final p = row[k++]!;
        len += math.sqrt(math.pow(p.x1 - p.x0, 2) + math.pow(p.y1 - p.y0, 2));
      }
      if (k < row.length && len < 25) row.fillRange(i, k, null);
      i = k;
    }
  }

  /// Short disagreements between equal neighbours are matching noise.
  static void _calm(List<_Piece?> row) {
    for (var i = 1; i < row.length - 1; i++) {
      final a = row[i - 1], b = row[i];
      if (a == null || b == null || _same(a.lines, b.lines)) continue;
      for (var k = i + 1; k <= i + 2 && k < row.length; k++) {
        final c = row[k];
        if (c == null) break;
        if (_same(a.lines, c.lines)) {
          for (var m = i; m < k; m++) {
            row[m]!.lines
              ..clear()
              ..addAll(a.lines);
          }
          break;
        }
      }
    }
  }

  Iterable<(double, double, double, double)> _cut(List<double> w) sync* {
    for (var i = 0; i + 3 < w.length; i += 2) {
      final x0 = (w[i + 1] - _lon0) * _kx, y0 = (w[i] - _lat0) * _ky;
      final x1 = (w[i + 3] - _lon0) * _kx, y1 = (w[i + 2] - _lat0) * _ky;
      final d = math.sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0));
      if (d < 0.05) continue;
      final n = math.max(1, (d / _step).ceil());
      for (var k = 0; k < n; k++) {
        yield (
          x0 + (x1 - x0) * k / n,
          y0 + (y1 - y0) * k / n,
          x0 + (x1 - x0) * (k + 1) / n,
          y0 + (y1 - y0) * (k + 1) / n,
        );
      }
    }
  }

  Iterable<_Piece> _around(double x, double y) sync* {
    final cx = (x / _cell).floor(), cy = (y / _cell).floor();
    for (var i = cx - 1; i <= cx + 1; i++) {
      for (var j = cy - 1; j <= cy + 1; j++) {
        yield* _grid[(i, j)] ?? const [];
      }
    }
  }

  _Piece? _near(double x0, double y0, double x1, double y1, int way,
      Set<int> lines) {
    final x = (x0 + x1) / 2, y = (y0 + y1) / 2;
    final a = math.atan2(y1 - y0, x1 - x0);
    _Piece? best;
    var bd = _reach;
    for (final p in _around(x, y)) {
      if (p.way == way) continue;
      if (!p.beside(x, y)) continue;
      final (nx, ny) = p.nearest(x, y);
      final d = math.sqrt((nx - x) * (nx - x) + (ny - y) * (ny - y));
      if (d >= bd || d > _apart && !p.lines.any(lines.contains)) continue;
      final turn = (math.atan2(p.y1 - p.y0, p.x1 - p.x0) - a).abs() % math.pi;
      if (math.min(turn, math.pi - turn) > 0.45) continue;
      bd = d;
      best = p;
    }
    return best;
  }

  /// Ends that stop beside a dropped twin are led onto the line kept.
  List<(double, double)> _joined(
      List<(double, double)> pts, int way, Set<int> lines) {
    (double, double)? link((double, double) e) {
      (double, double)? best;
      var bd = _reach + 6;
      for (final p in _around(e.$1, e.$2)) {
        if (p.way == way || !p.lines.any(lines.contains)) continue;
        final n = p.nearest(e.$1, e.$2);
        final d = math.sqrt(math.pow(n.$1 - e.$1, 2) + math.pow(n.$2 - e.$2, 2));
        if (d < 0.5) return null;
        if (d < bd) {
          bd = d;
          best = n;
        }
      }
      return best;
    }

    final a = link(pts.first), b = link(pts.last);
    return [?a, ...pts, ?b];
  }

  static (int, int) _at((double, double) p) =>
      ((p.$1 / 1.5).round(), (p.$2 / 1.5).round());

  /// Runs of the same lines that meet end to end become one.
  List<_Run> _chain(List<_Run> runs) {
    final ends = <(int, int), List<int>>{};
    for (final (i, r) in runs.indexed) {
      (ends[_at(r.pts.first)] ??= []).add(i);
      (ends[_at(r.pts.last)] ??= []).add(i);
    }
    final used = List.filled(runs.length, false);
    final sigs = [for (final r in runs) r.sig];
    final out = <_Run>[];
    for (var i = 0; i < runs.length; i++) {
      if (used[i]) continue;
      used[i] = true;
      var pts = runs[i].pts;
      for (var side = 0; side < 2; side++) {
        while (true) {
          final tip = _at(pts.last);
          final mates = [
            for (final k in ends[tip] ?? const <int>[])
              if (sigs[k] == sigs[i] && !used[k]) k,
          ];
          if (mates.length != 1) break;
          final k = mates.single;
          used[k] = true;
          final q = runs[k].pts;
          pts = [...pts, ...(_at(q.first) == tip ? q : q.reversed).skip(1)];
        }
        pts = pts.reversed.toList();
      }
      out.add(_Run(_thin(pts), runs[i].lines));
    }
    return out;
  }

  /// Sidings and crossovers at stations: short ends that lead nowhere.
  List<_Run> _prune(List<_Run> runs) {
    if (kind == NetKind.bus) return runs;
    var list = runs;
    for (var pass = 0; pass < 2; pass++) {
      final ends = <(int, int), int>{};
      for (final r in list) {
        for (final p in [r.pts.first, r.pts.last]) {
          ends.update(_at(p), (n) => n + 1, ifAbsent: () => 1);
        }
      }
      bool stub(_Run r) {
        var len = 0.0;
        for (var i = 1; i < r.pts.length; i++) {
          len += math.sqrt(math.pow(r.pts[i].$1 - r.pts[i - 1].$1, 2) +
              math.pow(r.pts[i].$2 - r.pts[i - 1].$2, 2));
          if (len > 160) return false;
        }
        bool free((double, double) e) =>
            ends[_at(e)] == 1 && !list.any((o) => o != r && _touches(o, e));
        return free(r.pts.first) || free(r.pts.last);
      }

      final kept = [for (final r in list) if (!stub(r)) r];
      if (kept.length == list.length || kept.isEmpty) break;
      list = _chain(kept);
    }
    return list;
  }

  static bool _touches(_Run r, (double, double) e) {
    for (var i = 1; i < r.pts.length; i++) {
      final a = r.pts[i - 1], b = r.pts[i];
      final n = _Piece(a.$1, a.$2, b.$1, b.$2, 0, const {}).nearest(e.$1, e.$2);
      if ((n.$1 - e.$1).abs() < 2 && (n.$2 - e.$2).abs() < 2) return true;
    }
    return false;
  }

  static List<(double, double)> _thin(List<(double, double)> p) {
    if (p.length < 3) return p;
    final keep = List.filled(p.length, false);
    keep[0] = keep[p.length - 1] = true;
    final todo = [(0, p.length - 1)];
    while (todo.isNotEmpty) {
      final (a, b) = todo.removeLast();
      final s = _Piece(p[a].$1, p[a].$2, p[b].$1, p[b].$2, 0, const {});
      var worst = 1.2, at = -1;
      for (var i = a + 1; i < b; i++) {
        final n = s.nearest(p[i].$1, p[i].$2);
        final d = math.sqrt(
            math.pow(n.$1 - p[i].$1, 2) + math.pow(n.$2 - p[i].$2, 2));
        if (d > worst) {
          worst = d;
          at = i;
        }
      }
      if (at < 0) continue;
      keep[at] = true;
      todo
        ..add((a, at))
        ..add((at, b));
    }
    return [for (var i = 0; i < p.length; i++) if (keep[i]) p[i]];
  }

  /// Neighbouring runs point the same way, so side-by-side lines keep their
  /// sides.
  void _face(List<_Run> runs) {
    final ends = <(int, int), List<int>>{};
    for (final (i, r) in runs.indexed) {
      (ends[_at(r.pts.first)] ??= []).add(i);
      (ends[_at(r.pts.last)] ??= []).add(i);
    }
    // Pieces of every run, to pass a direction over where tracks change.
    final near = <(int, int), List<(int, _Piece)>>{};
    for (final (i, r) in runs.indexed) {
      for (var k = 0; k + 1 < r.pts.length; k++) {
        final a = r.pts[k], b = r.pts[k + 1];
        final d = math.sqrt(math.pow(b.$1 - a.$1, 2) + math.pow(b.$2 - a.$2, 2));
        final p = _Piece(a.$1, a.$2, b.$1, b.$2, 0, const {});
        for (var s = 0.0; s <= d; s += _cell / 2) {
          final t = d == 0 ? 0.0 : s / d;
          (near[(
            ((a.$1 + (b.$1 - a.$1) * t) / _cell).floor(),
            ((a.$2 + (b.$2 - a.$2) * t) / _cell).floor(),
          )] ??= [])
              .add((i, p));
        }
      }
    }
    final done = List.filled(runs.length, false);
    final order = List.generate(runs.length, (i) => i)
      ..sort((a, b) => runs[b].lines.length.compareTo(runs[a].lines.length));
    for (final seed in order) {
      if (done[seed]) continue;
      done[seed] = true;
      final todo = [seed];
      while (todo.isNotEmpty) {
        final r = runs[todo.removeLast()];
        for (final last in [true, false]) {
          final tip = _at(last ? r.pts.last : r.pts.first);
          for (final k in ends[tip]!) {
            if (done[k]) continue;
            done[k] = true;
            final q = runs[k];
            final starts = _at(q.pts.first) == tip;
            if (starts != last) q.pts = q.pts.reversed.toList();
            todo.add(k);
          }
          final e = last ? r.pts.last : r.pts.first;
          final i = last ? r.pts.length - 2 : 1;
          final o = r.pts[i < 0 ? 0 : i];
          final head = last
              ? math.atan2(e.$2 - o.$2, e.$1 - o.$1)
              : math.atan2(o.$2 - e.$2, o.$1 - e.$1);
          final cx = (e.$1 / _cell).floor(), cy = (e.$2 / _cell).floor();
          for (var gx = cx - 1; gx <= cx + 1; gx++) {
            for (var gy = cy - 1; gy <= cy + 1; gy++) {
              for (final (k, p) in near[(gx, gy)] ?? const <(int, _Piece)>[]) {
                if (done[k]) continue;
                final n = p.nearest(e.$1, e.$2);
                final d = math.sqrt(math.pow(n.$1 - e.$1, 2) +
                    math.pow(n.$2 - e.$2, 2));
                final c = math.cos(p.turn - head);
                if (d > _reach + 6 || c.abs() < 0.85) continue;
                done[k] = true;
                if (c < 0) runs[k].pts = runs[k].pts.reversed.toList();
                todo.add(k);
              }
            }
          }
        }
      }
    }
  }

  static final _night = RegExp(r'^N\d');

  static const _plain = {
    'train': '#5B6B8C',
    'metro': '#3E6FB5',
    'tram': '#C2497A',
    'bus': '#2F7FA8',
  };

  Iterable<Map<String, dynamic>> _features(_Run r) sync* {
    final groups = <String, List<NetLine>>{};
    final sorted = [for (final i in r.lines.toList()..sort()) _lines[i]];
    for (final l in sorted) {
      final c = kind == NetKind.bus
          ? _plain['bus']!
          : l.colour ?? _plain[l.mode]!;
      (groups[c] ??= []).add(l);
    }
    final coords = [
      for (final p in r.pts)
        [
          double.parse((_lon0 + p.$1 / _kx).toStringAsFixed(6)),
          double.parse((_lat0 + p.$2 / _ky).toStringAsFixed(6)),
        ],
    ];
    final n = groups.length;
    final tight = n > 6 ? 6 / n : 1.0;
    for (final (i, g) in groups.entries.indexed) {
      var refs = {for (final l in g.value) if (l.ref.isNotEmpty) l.ref};
      if (kind == NetKind.bus) {
        // Night buses are named only where no day line runs.
        final day = refs.where((r) => !_night.hasMatch(r)).toSet();
        if (day.isNotEmpty) refs = day;
      }
      yield {
        'type': 'Feature',
        'geometry': {'type': 'LineString', 'coordinates': coords},
        'properties': {
          'c': g.key,
          'd': lift(g.key),
          't': luma(g.key) > 0.62 ? '#1B2230' : '#FFFFFF',
          'o': (i - (n - 1) / 2) * tight,
          'r': refs.length > 4
              ? '${refs.take(4).join(' · ')} …'
              : refs.join(' · '),
        },
      };
    }
  }

  static double luma(String hex) {
    final v = int.parse(hex.substring(1), radix: 16);
    return (0.299 * (v >> 16) + 0.587 * (v >> 8 & 255) + 0.114 * (v & 255)) /
        255;
  }

  /// The same hue, light enough for a dark map.
  static String lift(String hex) {
    final l = luma(hex);
    if (l >= 0.42) return hex;
    final v = int.parse(hex.substring(1), radix: 16);
    final k = (0.42 - l) / (1 - l);
    int up(int c) => (c + (255 - c) * k).round().clamp(0, 255);
    final out = up(v >> 16) << 16 | up(v >> 8 & 255) << 8 | up(v & 255);
    return '#${out.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  List<String> _named() =>
      {for (final s in _stops) if (s.mark.isNotEmpty) s.name}.toList()..sort();

  static final _prefix = RegExp(r'^(?:S\+U|U\+S|S|U)\s+(?=\S)');
  static final _soft = RegExp(r'[\s\-–—.,()/’\x27]+');

  /// Platforms of one name become one stop. Signs that meet there stand side
  /// by side.
  List<Map<String, dynamic>> _stopFeatures() {
    final byName = <String, List<_Spot>>{};
    for (final s in _stops) {
      final german = s.mark == 's' || s.mark == 'u';
      final name = german ? s.name.replaceFirst(_prefix, '') : s.name;
      final kind = s.mode == 'tram' ? 'tram' : 'rail';
      final spots =
          byName['$kind|${name.toLowerCase().replaceAll(_soft, ' ')}'] ??= [];
      final k = math.cos(s.lat * math.pi / 180);
      final at = spots.where((p) {
        final dy = (p.lat - s.lat) * _ky, dx = (p.lon - s.lon) * _ky * k;
        return dx * dx + dy * dy < 260 * 260;
      }).firstOrNull;
      if (at == null) {
        spots.add(_Spot(name, s.mode, s.lat, s.lon)..signs.add(s.mark));
      } else {
        at
          ..lat = (at.lat * at.n + s.lat) / (at.n + 1)
          ..lon = (at.lon * at.n + s.lon) / (at.n + 1)
          ..n += 1
          ..signs.add(s.mark);
      }
    }
    return [
      for (final p in byName.values.expand((l) => l))
        {
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [p.lon, p.lat],
          },
          'properties': {
            'name': p.name,
            'class': p.mode == 'tram'
                ? 'tram'
                : p.signs.contains('m') || p.signs.contains('u')
                    ? 'subway'
                    : 'station',
            if (p.signs.any((s) => s.isNotEmpty)) ...{
              'm': NetTile.signs.where(p.signs.contains).join('-'),
              'f': NetTile.signs.firstWhere(p.signs.contains),
            },
            // Changing stations win the room when there is little.
            'w': -p.signs.where((s) => s.isNotEmpty).length,
          },
        },
    ];
  }
}

class _Spot {
  _Spot(this.name, this.mode, this.lat, this.lon);
  final String name, mode;
  double lat, lon;
  int n = 1;
  final Set<String> signs = {};
}
