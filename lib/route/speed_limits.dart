/// Speed limits along the whole route, loaded once.
///
/// Valhalla walks the line and names the limit of every road piece. Pieces
/// it has no number for are looked up in OpenStreetMap by way id, where
/// national defaults such as `RU:urban` are stored.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../core/dlog.dart';
import 'overpass.dart';
import 'pack_roads.dart';
import 'route_track.dart';

class _Piece {
  _Piece(this.from, this.to, this.way, this.limit, [this.tunnel = false]);
  final bool tunnel;
  final double from, to;
  final int way;
  int? limit;
}

class SpeedLimits {
  SpeedLimits(this._op, {http.Client? client})
      : _client = client ?? http.Client();

  static const _url = 'https://valhalla1.openstreetmap.de/trace_attributes';
  static const _chunkM = 120000.0;

  final Overpass _op;
  final http.Client _client;
  List<_Piece> _pieces = const [];

  /// Stretches under ground, from and to in metres of the route.
  List<(double, double)> tunnels = const [];
  int _gen = 0;

  void clear() {
    _gen++;
    _pieces = const [];
    tunnels = const [];
  }

  (double, double)? tunnelAt(double s) {
    for (final t in tunnels) {
      if (s >= t.$1 && s <= t.$2) return t;
    }
    return null;
  }

  /// Joins the pieces of one tunnel and leaves out short bridges.
  static List<(double, double)> joinTunnels(List<_Piece> pieces) {
    final out = <(double, double)>[];
    for (final p in pieces) {
      if (!p.tunnel) continue;
      if (out.isNotEmpty && p.from - out.last.$2 < 70) {
        out.last = (out.last.$1, p.to);
      } else {
        out.add((p.from, p.to));
      }
    }
    return [for (final t in out) if (t.$2 - t.$1 >= 110) t];
  }

  /// Limit in km/h at [s] metres of the route, null when unknown.
  int? at(double s) {
    final p = _pieces;
    var lo = 0, hi = p.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (s < p[mid].from) {
        hi = mid - 1;
      } else if (s >= p[mid].to) {
        lo = mid + 1;
      } else {
        return p[mid].limit;
      }
    }
    return null;
  }

  Future<void> load(RouteTrack track) async {
    clear();
    final gen = _gen;
    final out = <_Piece>[];
    final own = await PackRoads.pieces(track);
    if (gen != _gen) return;
    if (own != null) {
      _pieces = [
        for (final p in own)
          _Piece(p.from, p.to, p.way, parseMaxspeed(p.tags), p.tunnel),
      ];
      tunnels = joinTunnels(_pieces);
      return _report(track, 'pack');
    }
    var a = 0;
    while (a < track.line.length - 1) {
      var b = a + 1;
      while (b < track.line.length - 1 &&
          b - a < 6000 &&
          track.cumAt(b + 1) - track.cumAt(a) < _chunkM) {
        b++;
      }
      try {
        out.addAll(await _trace(track, a, b));
      } catch (e) {
        DLog.w('limits', 'trace failed $e');
      }
      if (gen != _gen) return;
      _pieces = List.of(out);
      tunnels = joinTunnels(out);
      a = b;
    }
    await _fillGaps(gen);
    if (gen != _gen) return;
    _report(track, 'server');
  }

  void _report(RouteTrack track, String from) {
    var known = 0.0;
    for (final p in _pieces) {
      if (p.limit != null) known += p.to - p.from;
    }
    DLog.w('limits',
        '$from ${_pieces.length} pieces, ${tunnels.length} tunnels, known ${(100 * known / math.max(1, track.length)).round()}%');
  }

  Future<List<_Piece>> _trace(RouteTrack track, int a, int b) async {
    final shape = [
      for (var i = a; i <= b; i++)
        {'lat': track.line[i][0], 'lon': track.line[i][1]},
    ];
    Object? last;
    for (final how in const ['edge_walk', 'map_snap']) {
      final res = await _client
          .post(
            Uri.parse(_url),
            headers: {
              'Content-Type': 'application/json',
              'User-Agent': 'nav/1.0',
            },
            body: jsonEncode({
              'shape': shape,
              'costing': 'auto',
              'shape_match': how,
              'filters': {
                'attributes': [
                  'edge.speed_limit',
                  'edge.length',
                  'edge.way_id',
                  'edge.tunnel',
                ],
                'action': 'include',
              },
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        last = 'HTTP ${res.statusCode}';
        continue;
      }
      return parseTrace(jsonDecode(res.body) as Map<String, dynamic>,
          track.cumAt(a), track.cumAt(b));
    }
    throw Exception(last);
  }

  static List<_Piece> parseTrace(
      Map<String, dynamic> body, double from, double to) {
    final edges = body['edges'] as List? ?? const [];
    var total = 0.0;
    for (final e in edges) {
      total += ((e as Map)['length'] as num? ?? 0).toDouble();
    }
    if (total <= 0) return const [];
    final k = (to - from) / total;
    final out = <_Piece>[];
    var s = from;
    for (final e in edges) {
      final m = e as Map;
      final end = s + (m['length'] as num? ?? 0).toDouble() * k;
      final v = (m['speed_limit'] as num?)?.toInt();
      out.add(_Piece(s, end, (m['way_id'] as num? ?? 0).toInt(),
          v == null || v < 5 || v > 160 ? null : v, m['tunnel'] == true));
      s = end;
    }
    return out;
  }

  Future<void> _fillGaps(int gen) async {
    final ids = <int>{
      for (final p in _pieces)
        if (p.limit == null && p.way > 0) p.way,
    }.toList();
    for (var i = 0; i < ids.length && gen == _gen; i += 400) {
      final part = ids.sublist(i, math.min(i + 400, ids.length));
      final json = await _op.query(
        '[out:json][timeout:20];way(id:${part.join(',')});out tags;',
        minGap: const Duration(seconds: 1),
      );
      if (json == null || gen != _gen) return;
      final found = <int, int>{};
      for (final e in json['elements'] as List? ?? const []) {
        if (e is! Map) continue;
        final v = parseMaxspeed(e['tags'] as Map?);
        if (v != null) found[(e['id'] as num).toInt()] = v;
      }
      for (final p in _pieces) {
        p.limit ??= found[p.way];
      }
    }
  }
}

const _zones = <String, int>{
  'urban': 50,
  'rural': 90,
  'trunk': 110,
  'motorway': 130,
  'living_street': 20,
  'walk': 10,
};

const _national = <String, int>{
  'FR:rural': 80,
  'RU:urban': 60,
  'RU:motorway': 110,
  'BY:urban': 60,
  'BY:motorway': 110,
  'KZ:urban': 60,
  'KZ:motorway': 140,
  'DE:rural': 100,
  'DE:living_street': 10,
  'AT:rural': 100,
  'ES:motorway': 120,
  'PT:motorway': 120,
  'BE:motorway': 120,
  'CH:rural': 80,
  'CH:motorway': 120,
  'NL:rural': 80,
  'PL:motorway': 140,
};

/// OSM speed tags in km/h, null when they hold no usable number.
int? parseMaxspeed(Map? tags) {
  if (tags == null) return null;
  for (final key in const [
    'maxspeed',
    'maxspeed:forward',
    'maxspeed:type',
    'source:maxspeed',
    'zone:maxspeed',
    'zone:traffic',
  ]) {
    final raw = tags[key];
    if (raw is! String) continue;
    final v = raw.trim();
    if (v.toLowerCase() == 'de:motorway') return null;
    final m = RegExp(r'^(\d+)').firstMatch(v);
    if (m != null) {
      final n = int.parse(m.group(1)!);
      if (n < 5 || n > 160) return null;
      return v.toLowerCase().contains('mph') ? (n * 1.609).round() : n;
    }
    final z = RegExp(r'^([A-Za-z]{2}):(.+)$').firstMatch(v);
    if (z == null) continue;
    final kind = z.group(2)!.toLowerCase();
    final digits = RegExp(r'(\d+)$').firstMatch(kind);
    if (digits != null) return int.parse(digits.group(1)!);
    final hit = _national['${z.group(1)!.toUpperCase()}:$kind'] ?? _zones[kind];
    if (hit != null) return hit;
  }
  return null;
}
