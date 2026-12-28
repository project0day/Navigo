import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';

import '../offline/pack.dart';
import '../route/overpass.dart';
import 'transit_net.dart';

enum BitKind { zebra, light, stop }

/// A thing on the street, on a road of class [road].
class StreetBit {
  const StreetBit(this.kind, this.lat, this.lon, this.turn, this.road);
  final BitKind kind;
  final double lat, lon;

  /// Bearing of the road in degrees.
  final int turn;
  final String road;

  List<Object> toJson() =>
      [kind.index, (lat * 1e6).round(), (lon * 1e6).round(), turn, road];

  static StreetBit read(List<dynamic> j) => StreetBit(
      BitKind.values[j[0] as int],
      (j[1] as num) / 1e6,
      (j[2] as num) / 1e6,
      j[3] as int,
      j[4] as String);
}

/// Small things on the street from OpenStreetMap, kept for a month.
class StreetBits {
  StreetBits._();
  static final StreetBits I = StreetBits._();

  static const zoom = 15;
  static const _fresh = Duration(days: 30);

  final Overpass _api = Overpass();
  final Map<String, List<StreetBit>> _mem = {};
  final Map<String, DateTime> _failed = {};
  Directory? _dir;

  static const _classes = {
    'motorway': 'motorway',
    'trunk': 'trunk',
    'primary': 'primary',
    'secondary': 'secondary',
    'tertiary': 'tertiary',
    'unclassified': 'minor',
    'residential': 'minor',
    'living_street': 'minor',
    'service': 'service',
  };
  static final _rank = _classes.values.toSet().toList();

  /// Metres from the middle of a road, as drawn, to its kerb and a bit more.
  static const _kerb = {
    'motorway': 4.7,
    'trunk': 4.5,
    'primary': 4.3,
    'secondary': 4.0,
    'tertiary': 3.7,
    'minor': 3.3,
    'service': 2.3,
  };

  List<StreetBit>? peek(int x, int y) => _mem['${x}_$y'];

  static String _query((double, double, double, double) b) {
    final box =
        [b.$1, b.$2, b.$3, b.$4].map((v) => v.toStringAsFixed(5)).join(',');
    return '[out:json][timeout:20];'
        'node["highway"~"^(crossing|traffic_signals|stop)\$"]($box)->.n;'
        '.n out body qt;'
        'way(bn.n)["highway"~"^(${_classes.keys.join('|')})(_link)?\$"];'
        'out body geom qt;';
  }

  static List<StreetBit> parse(List<dynamic> elements) {
    // The most important road through every point, with its bearing there.
    final roads = <int, (int, double)>{};
    for (final w in elements) {
      if (w is! Map || w['type'] != 'way') continue;
      final cls = _classes[
          '${(w['tags'] as Map?)?['highway']}'.replaceFirst('_link', '')];
      final ids = w['nodes'], pts = w['geometry'];
      if (cls == null || ids is! List || pts is! List) continue;
      final rank = _rank.indexOf(cls);
      for (var i = 0; i < ids.length && i < pts.length; i++) {
        final id = (ids[i] as num).toInt();
        if ((roads[id]?.$1 ?? 99) <= rank) continue;
        final a = pts[math.max(0, i - 1)];
        final b = pts[math.min(pts.length - 1, i + 1)];
        if (a is! Map || b is! Map) continue;
        final la = (a['lat'] as num).toDouble(), lb = (b['lat'] as num).toDouble();
        final dx = ((b['lon'] as num) - (a['lon'] as num)) *
            math.cos(la * math.pi / 180);
        final dy = lb - la;
        if (dx == 0 && dy == 0) continue;
        roads[id] = (rank, math.atan2(dx, dy) * 180 / math.pi);
      }
    }
    final zebras = <StreetBit>[], lights = <StreetBit>[], maybe = <StreetBit>[];
    final others = <StreetBit>[];
    for (final n in elements) {
      if (n is! Map || n['type'] != 'node') continue;
      final lat = (n['lat'] as num).toDouble(), lon = (n['lon'] as num).toDouble();
      final road = roads[(n['id'] as num).toInt()];
      if (road == null) continue;
      final t = (n['tags'] as Map?) ?? const {};
      final (rank, turn) = road;
      StreetBit bit(BitKind k, double side) {
        // Lights stand at the kerb.
        final a = (turn + 90) * math.pi / 180;
        return StreetBit(
            k,
            lat + side * math.cos(a) / 111320,
            lon +
                side *
                    math.sin(a) /
                    (111320 * math.cos(lat * math.pi / 180)),
            (turn.round() + 360) % 180,
            _rank[rank]);
      }

      final side = _kerb[_rank[rank]]!;
      if (t['highway'] == 'stop') {
        others.add(bit(BitKind.stop, t['direction'] == 'backward' ? -side : side));
        continue;
      }
      if (t['highway'] == 'traffic_signals') {
        lights.add(bit(BitKind.light, side));
        if (!t.containsKey('crossing')) continue;
      }
      final painted = '${t['crossing:markings'] ?? ''}';
      final kind = '${t['crossing'] ?? ''}';
      if (kind == 'no' || kind == 'unmarked' || painted == 'no') continue;
      zebras.add(bit(BitKind.zebra, 0));
      if (kind == 'traffic_signals' || t['crossing:signals'] == 'yes') {
        maybe.add(bit(BitKind.light, side));
      }
    }
    // One junction has a light on every arm: a few are enough.
    final kept = <StreetBit>[];
    void put(StreetBit l, double apart) {
      final kx = math.cos(l.lat * math.pi / 180);
      for (final o in kept) {
        final dy = (o.lat - l.lat) * 111320, dx = (o.lon - l.lon) * 111320 * kx;
        if (dx * dx + dy * dy < apart * apart) return;
      }
      kept.add(l);
    }

    for (final l in lights) {
      put(l, 14);
    }
    for (final l in maybe) {
      put(l, 16);
    }
    return [...zebras, ...kept, ...others];
  }

  /// Fills in [tiles], those not kept yet with one request; false when
  /// some are still missing.
  Future<bool> load(List<(int, int)> tiles) async {
    final ask = <(int, int)>[];
    var all = true;
    for (final t in tiles) {
      final key = '${t.$1}_${t.$2}';
      if (_mem.containsKey(key)) continue;
      final old = await _stored(key);
      if (old != null) _keep(key, old.$1);
      if (old != null && old.$2) continue;
      if (old == null) all = false;
      final f = _failed[key];
      if (f == null || DateTime.now().difference(f).inSeconds >= 60) ask.add(t);
    }
    if (ask.isEmpty) return all;
    final a = TransitNet.boxOf(ask.map((t) => t.$1).reduce(math.min),
        ask.map((t) => t.$2).reduce(math.max), zoom);
    final b = TransitNet.boxOf(ask.map((t) => t.$1).reduce(math.max),
        ask.map((t) => t.$2).reduce(math.min), zoom);
    final raw = await _api.query(_query((a.$1, a.$2, b.$3, b.$4)),
        minGap: const Duration(milliseconds: 900));
    if (raw is! Map || raw['elements'] is! List || raw['remark'] != null) {
      for (final t in ask) {
        _failed['${t.$1}_${t.$2}'] = DateTime.now();
      }
      return all;
    }
    final parts = await Isolate.run(() => split(parse(raw['elements'] as List)));
    for (final t in ask) {
      final key = '${t.$1}_${t.$2}', l = parts[t] ?? const <StreetBit>[];
      try {
        await (await _file(key))?.writeAsString(jsonEncode(l));
      } catch (_) {}
      _keep(key, l);
    }
    return true;
  }

  static List<StreetBit> read(String text) => [
        if (text.isNotEmpty)
          for (final j in jsonDecode(text) as List)
            if ((j as List)[0] as int < BitKind.values.length) StreetBit.read(j),
      ];

  static Map<(int, int), List<StreetBit>> split(List<StreetBit> all) {
    final out = <(int, int), List<StreetBit>>{};
    for (final b in all) {
      (out[TransitNet.tileOf(b.lat, b.lon, zoom)] ??= []).add(b);
    }
    return out;
  }

  /// What the disk has and whether it is fresh.
  Future<(List<StreetBit>, bool)?> _stored(String key) async {
    if (await RegionPacks.I.text('bits', key) case final own?) {
      return (read(own), true);
    }
    try {
      final file = await _file(key);
      if (file == null || !await file.exists()) return null;
      return (
        read(await file.readAsString()),
        DateTime.now().difference(await file.lastModified()) < _fresh
      );
    } catch (_) {
      return null;
    }
  }

  /// Paths beside each other cross a road side by side: one zebra will do.
  /// Those on the other carriageway stay.
  static List<StreetBit> thin(List<StreetBit> all) {
    final zebras = <StreetBit>[];
    for (final b in all) {
      if (b.kind != BitKind.zebra) continue;
      final a = b.turn * math.pi / 180;
      final kx = math.cos(b.lat * math.pi / 180);
      final twin = zebras.any((o) {
        final d = (o.turn - b.turn).abs() % 180;
        if (math.min(d, 180 - d) > 40) return false;
        final dy = (o.lat - b.lat) * 111320, dx = (o.lon - b.lon) * 111320 * kx;
        final along = dx * math.sin(a) + dy * math.cos(a);
        final aside = dx * math.cos(a) - dy * math.sin(a);
        return along.abs() < 9 && aside.abs() < 3;
      });
      if (!twin) zebras.add(b);
    }
    return [...zebras, ...all.where((b) => b.kind != BitKind.zebra)];
  }

  List<StreetBit> _keep(String key, List<StreetBit> l) {
    if (_mem.length > 40) _mem.remove(_mem.keys.first);
    return _mem[key] = thin(l);
  }

  Future<File?> _file(String key) async {
    try {
      var d = _dir;
      if (d == null) {
        final home = (await getApplicationCacheDirectory()).path;
        d = await Directory('$home/bits2').create(recursive: true);
        final old = Directory('$home/bits');
        if (await old.exists()) await old.delete(recursive: true);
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
}
