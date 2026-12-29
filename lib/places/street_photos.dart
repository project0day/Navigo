/// Street-level pictures facing a place, from the open Panoramax network.
/// 360° panoramas are cut down to the 90° sector looking at the place.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;

import '../core/dlog.dart';
import '../core/geo_math.dart';
import 'street_coverage.dart';
import 'place_store.dart';

const _kTag = '#pmx=';
const _mlyToken = 'MLY|29706763045641446|ddad88bf21a5164e8c7b85f2104b93e1';
const _mlyFields = 'id,computed_geometry,geometry,compass_angle,'
    'computed_compass_angle,is_pano,thumb_2048_url,thumb_original_url,'
    'sequence,captured_at';
const _mlyLite = 'id,computed_geometry,geometry,compass_angle,'
    'computed_compass_angle,is_pano,sequence,captured_at';

class StreetPhotos {
  StreetPhotos._();
  static final StreetPhotos I = StreetPhotos._();

  static const _hosts = [
    'https://api.panoramax.xyz',
    'https://panoramax.ign.fr',
  ];

  final Map<String, List<String>> _cache = {};
  final Map<String, StreetItem> _items = {};
  final Map<String, Future<StreetItem?>> _pending = {};

  static bool isStreet(String url) => url.contains(_kTag);

  static bool usePmx = true, useMly = true;

  static void configure(String source) {
    usePmx = source != 'mly';
    useMly = source != 'pmx';
    I._cache.clear();
  }

  final Map<String, Future<void>> _windows = {};

  StreetItem? cached(String id) => _items[id];

  /// Loads the capture sequence around [it] in one request, so walking
  /// never waits for single pictures. Concurrent callers share the request.
  Future<void> warm(StreetItem it) {
    if (it.source != 'pmx' || it.rank == null) return Future.value();
    if (_known(it, true) >= 6 && _known(it, false) >= 6) return Future.value();
    final start = ((it.rank! - 40).clamp(0, 1 << 30) ~/ 20) * 20;
    final key = '${it.collection}@$start';
    return _windows[key] ??= _window(it, start, key);
  }

  int _known(StreetItem it, bool fwd) {
    var cur = it;
    for (var n = 0; n < 6; n++) {
      final l = fwd ? cur.next : cur.prev;
      if (l == null) return 6;
      final c = _items[l.id];
      if (c == null) return n;
      cur = c;
    }
    return 6;
  }

  Future<void> _window(StreetItem it, int start, String key) async {
    final sw = Stopwatch()..start();
    final hosts = {?it.host, ..._hosts.reversed};
    final body = await _first([
      for (final h in hosts)
        '$h/api/collections/${it.collection}/items?limit=100&startAfterRank=$start',
    ], accept: (j) => ((j['features'] as List?) ?? const [])
            .any((f) => f is Map && f['id'] == it.id),
        timeout: const Duration(seconds: 8));
    DLog.w('pmx', 'window ${it.collection.substring(0, 8)}@$start '
        '${body == null ? 'failed' : 'ok'} ${sw.elapsedMilliseconds}ms');
    if (body == null) {
      _windows.remove(key);
      return;
    }
    if (_items.length > 3000) _items.clear();
    for (final f in (body['features'] as List)) {
      if (f is! Map) continue;
      final s = StreetItem.fromJson(Map<String, dynamic>.from(f), it.host);
      if (s != null) _items.putIfAbsent(s.id, () => s);
    }
  }

  /// The picture to open at a point: a recent daylight pass from the coverage
  /// tile, or a Panoramax one when that is close by.
  Future<StreetItem?> findAt(
      CoverageTile? t, double lat, double lon, double radius) async {
    if (t == null) return nearest(lat, lon);
    final sw = Stopwatch()..start();
    final pmx = usePmx && t.pmxNear(lat, lon, radius)
        ? _pmxNearest(lat, lon)
        : Future<StreetItem?>.value();
    final all = t.near(lat, lon, radius, max: 16);
    final hits = await _open(all);
    StreetItem? best;
    PassHit? from;
    for (final h in hits.take(3)) {
      await _loadSeq(h.seq);
      best = _closest(h.seq, lat, lon, h.dist + 25);
      from = h;
      if (best != null) break;
    }
    final p = await pmx;
    final pick = p != null &&
            (best == null || distanceM(lat, lon, p.lat, p.lon) < 30)
        ? p
        : best;
    DLog.w('street', 'find passes=${hits.length}/${all.length} '
        '${best == null ? 'mly=none' : 'mly=${best.id} ${from!.when.toIso8601String().substring(0, 16)} d=${from.dist.round()}m'} '
        'pmx=${p?.id} -> ${pick?.id} ${sw.elapsedMilliseconds}ms');
    return pick;
  }

  final Set<String> _closed = {};

  /// Leaves out passes whose pictures the service lists but does not serve.
  Future<List<PassHit>> _open(List<PassHit> hits) async {
    final left = [for (final h in hits) if (!_closed.contains(h.seq)) h];
    final ask = [
      for (final h in left)
        if (h.image != 0 && !_seqDone.contains(h.seq)) h,
    ];
    if (ask.isEmpty) return left;
    try {
      final j = await _graph(
          '/', {'ids': {for (final h in ask) h.image}.join(','), 'fields': 'id'});
      if (j is! Map) return left;
      for (final h in ask) {
        if (!j.containsKey('${h.image}')) _closed.add(h.seq);
      }
      return [for (final h in left) if (!_closed.contains(h.seq)) h];
    } catch (_) {
      return left;
    }
  }

  StreetItem? _closest(String seq, double lat, double lon, double max) {
    StreetItem? best;
    var bestD = max;
    for (final it in _items.values) {
      if (it.collection != seq) continue;
      final d = distanceM(lat, lon, it.lat, it.lon);
      if (d < bestD) {
        best = it;
        bestD = d;
      }
    }
    return best;
  }

  static const pmxTiles = 'https://api.panoramax.xyz/api/map/{z}/{x}/{y}.mvt';

  static const mlyTiles =
      'https://tiles.mapillary.com/maps/vtp/mly1_public/2/{z}/{x}/{y}'
      '?access_token=$_mlyToken';

  final Set<String> _seqDone = {};

  static Future<List<Map<String, dynamic>>> _mly(Map<String, String> q,
      {Duration timeout = const Duration(seconds: 10),
      String fields = _mlyFields}) async {
    final sw = Stopwatch()..start();
    try {
      final r = await http
          .get(Uri.https('graph.mapillary.com', '/images',
              {...q, 'access_token': _mlyToken, 'fields': fields}))
          .timeout(timeout);
      if (r.statusCode != 200) {
        DLog.w('mly', 'images ${q.keys.join('+')} http ${r.statusCode} '
            '${sw.elapsedMilliseconds}ms');
        return const [];
      }
      final j = jsonDecode(r.body);
      final data = j is Map ? j['data'] : null;
      return [
        if (data is List)
          for (final d in data)
            if (d is Map) Map<String, dynamic>.from(d),
      ];
    } catch (e) {
      DLog.w('mly', 'images ${q.keys.join('+')} ${e.runtimeType} '
          '${sw.elapsedMilliseconds}ms');
      return const [];
    }
  }

  static String _bbox(double lat, double lon, double d) =>
      '${lon - d},${lat - d},${lon + d},${lat + d}';

  Future<List<String>> _mlyNear(double lat, double lon, int max) async {
    final data = await _mly({'bbox': _bbox(lat, lon, 0.00045), 'limit': '80'});
    final cands = <(String, double, DateTime, double, double)>[];
    for (final m in data) {
      final it = StreetItem.fromMly(m);
      if (it == null || it.image.isEmpty) continue;
      final dist = distanceM(it.lat, it.lon, lat, lon);
      if (dist < 3 || dist > 45) continue;
      final b = bearingDeg(it.lat, it.lon, lat, lon);
      var x = -1.0;
      if (it.pano) {
        x = 0.5 + (b - it.azimuth) / 360;
        x -= x.floorToDouble();
      } else {
        var diff = (b - it.azimuth) % 360;
        if (diff > 180) diff = 360 - diff;
        if (diff.abs() > 35) continue;
      }
      cands.add((
        '${it.image}$_kTag${x.toStringAsFixed(4)}'
            '&c=${it.collection}&i=${it.id}&s=mly',
        dist,
        it.when ?? DateTime(2000),
        it.lat,
        it.lon,
      ));
    }
    cands.sort((a, b) {
      final byYear = b.$3.year.compareTo(a.$3.year);
      if (byYear != 0) return byYear;
      return (a.$2 - 15).abs().compareTo((b.$2 - 15).abs());
    });
    final out = <String>[];
    final spots = <(double, double)>[];
    for (final c in cands) {
      if (spots.any((s) => distanceM(s.$1, s.$2, c.$4, c.$5) < 6)) continue;
      spots.add((c.$4, c.$5));
      out.add(c.$1);
      if (out.length >= max) break;
    }
    return out;
  }

  Future<StreetItem?> _mlyNearest(double lat, double lon) async {
    final data = await _mly({'bbox': _bbox(lat, lon, 0.0004), 'limit': '60'});
    StreetItem? best;
    var bestD = double.infinity;
    for (final m in data) {
      final it = StreetItem.fromMly(m);
      if (it == null) continue;
      final d = distanceM(lat, lon, it.lat, it.lon) - (it.pano ? 5 : 0);
      if (d < bestD) {
        best = it;
        bestD = d;
      }
    }
    return best;
  }

  final Map<String, Future<void>> _seqBusy = {};

  Future<void> _loadSeq(String seq) {
    if (_seqDone.contains(seq)) return Future.value();
    return _seqBusy[seq] ??= _fetchSeq(seq).whenComplete(() {
      _seqBusy.remove(seq);
    });
  }

  static Future<Object?> _graph(String path, Map<String, String> q) async {
    final r = await http
        .get(Uri.https(
            'graph.mapillary.com', path, {...q, 'access_token': _mlyToken}))
        .timeout(const Duration(seconds: 8));
    return r.statusCode == 200 ? jsonDecode(r.body) : null;
  }

  /// A whole sequence by picture ids, in parallel batches: several times
  /// faster than the image search, which has to scan the area.
  static Future<List<Map<String, dynamic>>> _byIds(String seq) async {
    try {
      final j = await _graph('/image_ids', {'sequence_id': seq});
      final ids = [
        for (final m in ((j as Map?)?['data'] as List? ?? const []))
          if (m is Map) '${m['id']}',
      ];
      if (ids.isEmpty || ids.length > 1000) return const [];
      final got = await Future.wait([
        for (var i = 0; i < ids.length; i += 50)
          _graph('/', {
            'ids': ids.skip(i).take(50).join(','),
            'fields': _mlyFields,
          }),
      ]);
      if (got.any((g) => g == null)) return const [];
      return [
        for (final g in got)
          for (final m in (g as Map).values)
            if (m is Map) Map<String, dynamic>.from(m),
      ];
    } catch (e) {
      DLog.w('mly', 'ids $seq ${e.runtimeType}');
      return const [];
    }
  }

  Future<void> _fetchSeq(String seq) async {
    final sw = Stopwatch()..start();
    var data = await _byIds(seq);
    if (data.isEmpty) {
      data = await _mly({'sequence_ids': seq, 'limit': '2000'},
          timeout: const Duration(seconds: 10), fields: _mlyLite);
    }
    DLog.w('mly', 'seq $seq n=${data.length} ${sw.elapsedMilliseconds}ms');
    if (data.isEmpty) return;
    final raw = [for (final m in data) ?StreetItem.fromMly(m)]
      ..sort((a, b) =>
          (a.when ?? DateTime(2000)).compareTo(b.when ?? DateTime(2000)));
    ({String id, double lat, double lon})? link(int i, int j) {
      if (j < 0 || j >= raw.length) return null;
      final a = raw[i], b = raw[j];
      if (distanceM(a.lat, a.lon, b.lat, b.lon) > 40) return null;
      return (id: b.id, lat: b.lat, lon: b.lon);
    }

    if (_items.length > 3000) _items.clear();
    for (var i = 0; i < raw.length; i++) {
      final m = raw[i];
      final it = m.withLinks(link(i, i - 1), link(i, i + 1));
      final old = _items[m.id];
      if (old != null && old.image.isNotEmpty) {
        it.image = old.image;
        it.hdUrl ??= old.hdUrl;
      }
      var a = i, b = i;
      while (distanceM(raw[a].lat, raw[a].lon, raw[b].lat, raw[b].lon) < 8) {
        var moved = false;
        if (i - a < 10 && a > 0 && link(a, a - 1) != null) {
          a--;
          moved = true;
        }
        if (b - i < 10 && b < raw.length - 1 && link(b, b + 1) != null) {
          b++;
          moved = true;
        }
        if (!moved) break;
      }
      final pa = raw[a], pb = raw[b];
      if (distanceM(pa.lat, pa.lon, pb.lat, pb.lon) > 3) {
        it.seqDir = bearingDeg(pa.lat, pa.lon, pb.lat, pb.lon);
      }
      _items[m.id] = it;
    }
    _seqDone.add(seq);
  }

  Future<void> _mlyThumbs(List<StreetItem> items) async {
    final need = items.where((i) => i.image.isEmpty).toList();
    if (need.isEmpty) return;
    final sw = Stopwatch()..start();
    try {
      final r = await http
          .get(Uri.https('graph.mapillary.com', '/', {
            'ids': need.map((i) => i.id.substring(2)).join(','),
            'fields': 'thumb_2048_url,thumb_original_url',
            'access_token': _mlyToken,
          }))
          .timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) {
        DLog.w('mly', 'thumbs http ${r.statusCode} ${sw.elapsedMilliseconds}ms');
        return;
      }
      final j = jsonDecode(r.body);
      if (j is! Map) return;
      for (final it in need) {
        final m = j[it.id.substring(2)];
        if (m is! Map) continue;
        it.image = (m['thumb_2048_url'] as String?) ?? '';
        if (it.pano) it.hdUrl = m['thumb_original_url'] as String?;
      }
    } catch (e) {
      DLog.w('mly', 'thumbs ${e.runtimeType} ${sw.elapsedMilliseconds}ms');
    }
  }

  Future<StreetItem?> _mlyOne(String id) async {
    final sw = Stopwatch()..start();
    try {
      final r = await http
          .get(Uri.https('graph.mapillary.com', '/$id',
              {'fields': _mlyFields, 'access_token': _mlyToken}))
          .timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) {
        DLog.w('mly', 'one $id http ${r.statusCode} ${sw.elapsedMilliseconds}ms');
        return null;
      }
      final j = jsonDecode(r.body);
      return j is Map ? StreetItem.fromMly(Map<String, dynamic>.from(j)) : null;
    } catch (e) {
      DLog.w('mly', 'one $id ${e.runtimeType} ${sw.elapsedMilliseconds}ms');
      return null;
    }
  }

  List<StreetItem> _chain(StreetItem it, int n) {
    final out = [it];
    for (final fwd in [true, false]) {
      var cur = it;
      for (var k = 0; k < n; k++) {
        final l = fwd ? cur.next : cur.prev;
        final c = l == null ? null : _items[l.id];
        if (c == null) break;
        out.add(c);
        cur = c;
      }
    }
    return out;
  }

  Future<StreetItem?> _mlyItem(String seq0, String id) async {
    final sw = Stopwatch()..start();
    final seq = _items[id]?.collection ?? seq0;
    for (var a = 0; a < 2 && !_seqDone.contains(seq); a++) {
      await _loadSeq(seq);
    }
    var it = _items[id];
    if (it == null) {
      final one = await _mlyOne(id.substring(2));
      if (one != null && one.collection != seq) {
        await _loadSeq(one.collection);
        it = _items[id];
      }
      it ??= one;
      if (it != null) _items[id] = it;
    }
    if (it == null) {
      DLog.w('mly', 'item $id seq=$seq not found ${sw.elapsedMilliseconds}ms');
      return null;
    }
    await _mlyThumbs(_chain(it, 4));
    if (it.image.isEmpty) await _mlyThumbs([it]);
    DLog.w('mly', 'item $id links=${it.prev != null}/${it.next != null} '
        'img=${it.image.isNotEmpty} ${sw.elapsedMilliseconds}ms');
    return it.image.isEmpty ? null : it;
  }

  /// Turns onto other captures around [it]: one link per free direction,
  /// so crossings can be walked like streets, not only along one capture.
  Future<bool> branch(StreetItem it) => _branching[it.id] ??=
      _branch(it).whenComplete(() {
        _branching.remove(it.id);
      });

  final Map<String, Future<bool>> _branching = {};

  Future<bool> _branch(StreetItem it) async {
    if (it.sided) return false;
    smooth(it);
    final sw = Stopwatch()..start();
    final got = await Future.wait([
      usePmx ? _pmxBox(it.lat, it.lon) : Future.value(const <StreetItem>[]),
      useMly ? _mlyAround(it.lat, it.lon) : Future.value(const <StreetItem>[]),
    ]);
    final cands = [...got[0], ...got[1]];
    if (cands.isEmpty) {
      DLog.w('sv', 'branch ${it.id}: nothing ${sw.elapsedMilliseconds}ms');
      return false;
    }
    it.sided = true;
    final own = it.forward;
    final groups = <String, List<StreetItem>>{};
    for (final c in cands) {
      if (c.id == it.id || c.collection == it.collection) continue;
      (groups[c.collection] ??= []).add(c);
    }
    final taken = <double>[
      for (final l in [it.next, it.prev]) ?(l == null ? null : it.dirOf(l)),
    ];
    final missing = <double>[
      if (own != null && it.next == null) own,
      if (own != null && it.prev == null) (own + 180) % 360,
    ];
    final scored = <(double, StreetItem, double)>[];
    for (final g in groups.values) {
      final axis = _axis(g);
      final crossing = axis != null &&
          own != null &&
          _gap(axis, own) > 50 &&
          _gap(axis + 180, own) > 50;
      for (final c in g) {
        final d = distanceM(it.lat, it.lon, c.lat, c.lon);
        if (d < 4 || d > 25) continue;
        final b = bearingDeg(it.lat, it.lon, c.lat, c.lon);
        final fills = missing.any((m) => _gap(m, b) < 35);
        final along = axis != null &&
            (_gap(axis, b) < 30 || _gap(axis + 180, b) < 30);
        if (!(fills || (crossing && along))) continue;
        final age = (DateTime.now().year - (c.when ?? DateTime(2010)).year)
            .clamp(0, 15);
        final score = (d - 10).abs() +
            (c.pano ? 0 : 8) +
            (c.source == it.source ? 0 : 4) +
            age * 0.4;
        scored.add((score, c, b));
      }
    }
    scored.sort((x, y) => x.$1.compareTo(y.$1));
    final side = <({String id, double lat, double lon})>[];
    for (final (_, c, b) in scored) {
      if (taken.any((t) => _gap(t, b) < 45)) continue;
      taken.add(b);
      _items.putIfAbsent(c.id, () => c);
      side.add((id: c.id, lat: c.lat, lon: c.lon));
      if (side.length >= 4) break;
    }
    it.side = side;
    DLog.w('sv', 'branch ${it.id}: ${cands.length} near, ${side.length} turns '
        '${sw.elapsedMilliseconds}ms');
    return side.isNotEmpty;
  }

  /// Direction of a capture line from its pictures around a point, taken
  /// end to end in capture order (single neighbours are inside GPS noise).
  static double? _axis(List<StreetItem> g) {
    if (g.length < 2) return g.first.forward;
    final s = [...g]..sort((a, b) {
        final r = (a.rank ?? 0).compareTo(b.rank ?? 0);
        if (r != 0) return r;
        return (a.when ?? DateTime(2000)).compareTo(b.when ?? DateTime(2000));
      });
    final p = s.first, q = s.last;
    if (distanceM(p.lat, p.lon, q.lat, q.lon) < 6) return g.first.forward;
    return bearingDeg(p.lat, p.lon, q.lat, q.lon);
  }

  static double _gap(double a, double b) {
    var d = (a - b) % 360;
    if (d < 0) d += 360;
    return d > 180 ? 360 - d : d;
  }

  Future<List<StreetItem>> _pmxBox(double lat, double lon) async {
    const dl = 0.00022, dn = 0.0003;
    final q = '/api/search?bbox=${lon - dn},${lat - dl},${lon + dn},${lat + dl}'
        '&limit=100';
    final body = await _first(['${_hosts.first}$q'],
            accept: (j) => j['features'] is List,
            timeout: const Duration(seconds: 6)) ??
        await _first(['${_hosts.last}$q'],
            accept: (j) => j['features'] is List,
            timeout: const Duration(seconds: 6));
    if (body == null) return const [];
    final out = <StreetItem>[];
    for (final f in (body['features'] as List)) {
      if (f is! Map) continue;
      String? via;
      for (final l in (f['links'] as List? ?? const [])) {
        if (l is Map && l['rel'] == 'via' && l['href'] is String) via = l['href'];
      }
      final it = StreetItem.fromJson(Map<String, dynamic>.from(f), via);
      if (it != null) out.add(it);
    }
    return out;
  }

  Future<List<StreetItem>> _mlyAround(double lat, double lon) async {
    var a = _areas
        .where((a) =>
            (a.lat - lat).abs() < _areaHalf - 0.00025 &&
            (a.lon - lon).abs() < _areaHalf - 0.00025)
        .firstOrNull;
    if (a == null) {
      a = (lat: lat, lon: lon, items: _loadArea(lat, lon));
      _areas.add(a);
      if (_areas.length > 6) _areas.removeAt(0);
    }
    final all = await a.items;
    if (all == null) {
      _areas.remove(a);
      return const [];
    }
    return [
      for (final it in all)
        if (distanceM(lat, lon, it.lat, it.lon) < 32) it,
    ];
  }

  /// The server needs seconds for a box of any size, so one answer covers
  /// the next few steps too.
  static const _areaHalf = 0.0006;
  final List<({double lat, double lon, Future<List<StreetItem>?> items})>
      _areas = [];

  Future<List<StreetItem>?> _loadArea(double lat, double lon) async {
    try {
      final data = await _mly(
          {'bbox': _bbox(lat, lon, _areaHalf), 'limit': '2000'},
          fields: _mlyLite,
          timeout: const Duration(seconds: 12));
      return data.isEmpty
          ? null
          : [for (final m in data) ?StreetItem.fromMly(m)];
    } catch (_) {
      return null;
    }
  }

  /// Smoothed travel direction from the cached neighbours, over about 8 m.
  void smooth(StreetItem it) {
    if (it.seqDir != null) return;
    var a = it, b = it;
    for (var k = 0; k < 10; k++) {
      if (distanceM(a.lat, a.lon, b.lat, b.lon) >= 8) break;
      final p = a.prev == null ? null : _items[a.prev!.id];
      final n = b.next == null ? null : _items[b.next!.id];
      if (p == null && n == null) break;
      if (p != null) a = p;
      if (n != null) b = n;
    }
    if (distanceM(a.lat, a.lon, b.lat, b.lon) > 3) {
      it.seqDir = bearingDeg(a.lat, a.lon, b.lat, b.lon);
    }
  }

  /// Pictures of the steps after the one toward [to], for prefetching.
  List<String> imagesAfter(StreetItem it, ({String id, double lat, double lon}) to,
      {int steps = 2}) {
    if (to.id != it.next?.id && to.id != it.prev?.id) return const [];
    final fwd = to.id == it.next?.id;
    final out = <String>[];
    var from = _items[reach(it, to).id];
    for (var k = 0; k < steps && from != null; k++) {
      final l = fwd ? from.next : from.prev;
      if (l == null) break;
      final dest = _items[reach(from, l).id];
      if (dest == null || dest.image.isEmpty) break;
      out.add(dest.image);
      from = dest;
    }
    return out;
  }

  /// The picture a step toward [to] lands on: pictures taken closer than
  /// [meters] are skipped, like a real stride.
  ({String id, double lat, double lon}) reach(
      StreetItem it, ({String id, double lat, double lon}) to,
      {double meters = 7}) {
    if (to.id != it.next?.id && to.id != it.prev?.id) return to;
    final fwd = to.id == it.next?.id;
    var cur = to;
    for (var k = 0; k < 8; k++) {
      if (distanceM(it.lat, it.lon, cur.lat, cur.lon) >= meters) break;
      final c = _items[cur.id];
      final n = c == null ? null : (fwd ? c.next : c.prev);
      if (n == null || n.id == it.id) break;
      cur = n;
    }
    return cur;
  }

  /// Full-size picture (Mapillary panoramas), at most [maxW] wide.
  static Future<ui.Image?> fullImage(String url, {int maxW = 6144}) async {
    try {
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return null;
      final buf = await ui.ImmutableBuffer.fromUint8List(r.bodyBytes);
      final desc = await ui.ImageDescriptor.encoded(buf);
      final w = desc.width > maxW ? maxW : desc.width;
      final codec = await desc.instantiateCodec(
          targetWidth: w, targetHeight: (desc.height * w / desc.width).round());
      return (await codec.getNextFrame()).image;
    } catch (_) {
      return null;
    }
  }

  /// Up to [max] picture URLs; panoramas carry a `#pmx=<x>` crop hint.
  /// [onPart] gets the pictures of a source as soon as it answers.
  Future<List<String>> near(double lat, double lon,
      {int max = 3, void Function(List<String> urls)? onPart}) async {
    final key = '${lat.toStringAsFixed(5)},${lon.toStringAsFixed(5)}';
    final hit = _cache[key];
    if (hit != null) {
      onPart?.call(hit);
      return hit;
    }
    final kept = 's|$key|$useMly|$usePmx';
    final stored = PlaceStore.get(kept, age: const Duration(days: 3));
    if (stored is List && stored.isNotEmpty) {
      final urls = stored.cast<String>();
      _cache[key] = urls;
      onPart?.call(urls);
      return urls;
    }
    final q = '/api/search?place_position=$lon,$lat'
        '&place_distance=3-35&place_fov_tolerance=35&limit=12';
    final mlyF = useMly
        ? _mlyNear(lat, lon, max)
        : Future.value(const <String>[]);
    final body = !usePmx
        ? null
        : await _first([for (final h in _hosts) '$h$q'],
            accept: (j) => ((j['features'] as List?) ?? const []).isNotEmpty);
    final out = body == null ? <String>[] : _pick(body, lat, lon, max);
    if (out.isNotEmpty) onPart?.call(List.of(out));
    if (out.length < max) {
      final more = (await mlyF.timeout(const Duration(seconds: 10),
              onTimeout: () => const []))
          .take(max - out.length)
          .toList();
      if (more.isNotEmpty) onPart?.call(more);
      out.addAll(more);
    }
    if (out.isEmpty) return const [];
    if (_cache.length > 64) _cache.clear();
    _cache[key] = out;
    PlaceStore.put(kept, out);
    return out;
  }

  /// A picture taken on the way to a point, looking the way one drives.
  Future<String?> toward(double lat, double lon, double heading) async {
    final key = 't|${lat.toStringAsFixed(5)},${lon.toStringAsFixed(5)}|'
        '${(heading / 20).round() % 18}|$useMly|$usePmx';
    final stored = PlaceStore.get(key, age: const Duration(days: 14));
    if (stored is String && stored.isNotEmpty) return stored;
    if (PlaceStore.get(key, age: const Duration(days: 2)) == '') return null;
    final r = heading * math.pi / 180;
    final cLat = lat - math.cos(r) * 30 / 111320;
    final cLon = lon - math.sin(r) * 30 / (111320 * math.cos(lat * math.pi / 180));
    final now = DateTime.now();
    String? best;
    var bestScore = double.infinity;
    void take(String Function(String x) url, double pLat, double pLon,
        double? az, bool pano, DateTime? when) {
      final d = distanceM(pLat, pLon, lat, lon);
      if (d < 8 || d > 75) return;
      final b = bearingDeg(pLat, pLon, lat, lon);
      if (_gap(b, heading) > 40) return;
      var x = -1.0;
      if (pano) {
        if (az == null) return;
        x = 0.5 + (b - az) / 360;
        x -= x.floorToDouble();
      } else if (az == null || _gap(az, b) > 30) {
        return;
      }
      final years = now.difference(when ?? DateTime(2012)).inDays / 365;
      final score = (d - 30).abs() + years * 6 + (pano ? 4 : 0);
      if (score >= bestScore) return;
      bestScore = score;
      best = url(x.toStringAsFixed(4));
    }

    final pmxF = !usePmx
        ? Future<Map<String, dynamic>?>.value()
        : _first([
            for (final h in _hosts)
              '$h/api/search?place_position=$lon,$lat'
                  '&place_distance=8-75&place_fov_tolerance=40&limit=30',
          ],
            accept: (j) => ((j['features'] as List?) ?? const []).isNotEmpty,
            timeout: const Duration(seconds: 8));
    final mly = useMly
        ? await _mly({'bbox': _bbox(cLat, cLon, 0.0005), 'limit': '100'},
            timeout: const Duration(seconds: 14))
        : const <Map<String, dynamic>>[];
    for (final m in mly) {
      final it = StreetItem.fromMly(m);
      if (it == null || it.image.isEmpty) continue;
      take((x) => '${it.image}$_kTag$x&c=${it.collection}&i=${it.id}&s=mly',
          it.lat, it.lon, it.azimuth, it.pano, it.when);
    }
    final body = await pmxF.catchError((Object _) => null);
    for (final f in (body?['features'] as List? ?? const [])) {
      if (f is! Map) continue;
      final coords = (f['geometry']?['coordinates'] as List?)?.cast<num>();
      final assets = f['assets'] as Map?;
      final props = (f['properties'] as Map?) ?? const {};
      final sd = (assets?['sd']?['href'] ?? assets?['thumb']?['href']) as String?;
      if (coords == null || coords.length < 2 || sd == null) continue;
      final fov =
          (props['pers:interior_orientation']?['field_of_view'] as num?) ?? 0;
      String? via;
      for (final l in (f['links'] as List? ?? const [])) {
        if (l is Map && l['rel'] == 'via' && l['href'] is String) via = l['href'];
      }
      take(
          (x) => '$sd$_kTag$x&c=${f['collection']}&i=${f['id']}'
              '${via == null ? '' : '&h=${Uri.encodeComponent(via)}'}',
          coords[1].toDouble(),
          coords[0].toDouble(),
          (props['view:azimuth'] as num?)?.toDouble(),
          fov >= 300,
          DateTime.tryParse('${props['datetime']}'));
    }
    // A silent server is not the same as no picture.
    if (best != null || mly.isNotEmpty || body != null) PlaceStore.put(key, best ?? '');
    return best;
  }

  /// The picture closest to a point, any direction.
  Future<StreetItem?> nearest(double lat, double lon) async {
    final sw = Stopwatch()..start();
    final mlyF = useMly ? _mlyNearest(lat, lon) : Future.value(null);
    final pmxF = usePmx ? _pmxNearest(lat, lon) : Future.value(null);
    final m = await mlyF;
    final p = await (m == null
        ? pmxF
        : pmxF.timeout(const Duration(milliseconds: 1200), onTimeout: () => null));
    DLog.w('street', 'nearest mly=${m?.id} pmx=${p?.id} ${sw.elapsedMilliseconds}ms');
    if (p != null && distanceM(lat, lon, p.lat, p.lon) < 30) return p;
    return m ?? p;
  }

  Future<StreetItem?> _pmxNearest(double lat, double lon) async {
    const d = 0.0005;
    final q = '/api/search?bbox=${lon - d},${lat - d},${lon + d},${lat + d}'
        '&limit=30';
    final body = await _first([for (final h in _hosts) '$h$q'],
        accept: (j) => ((j['features'] as List?) ?? const []).isNotEmpty,
        timeout: const Duration(seconds: 8));
    if (body == null) return null;
    StreetItem? best;
    var bestD = double.infinity;
    var bestT = DateTime(2000);
    for (final f in (body['features'] as List)) {
      if (f is! Map) continue;
      String? via;
      for (final l in (f['links'] as List? ?? const [])) {
        if (l is Map && l['rel'] == 'via' && l['href'] is String) via = l['href'];
      }
      final it = StreetItem.fromJson(Map<String, dynamic>.from(f), via);
      if (it == null) continue;
      _items[it.id] = it;
      final dist = distanceM(lat, lon, it.lat, it.lon);
      final t = it.when ?? DateTime(2000);
      final better = dist < bestD - 4 ||
          (dist < bestD + 4 && t.isAfter(bestT) && (it.pano || best?.pano != true));
      if (best == null || better) {
        best = it;
        bestD = dist;
        bestT = t;
      }
    }
    return best;
  }

  /// One picture with its neighbours along the capture sequence.
  Future<StreetItem?> item(String collection, String id, {String? host}) {
    final hit = _items[id];
    if (hit != null && hit.image.isNotEmpty) {
      if (hit.source == 'mly') unawaited(_mlyThumbs(_chain(hit, 4)));
      return Future.value(hit);
    }
    if (id.startsWith('m:')) {
      return _pending[id] ??=
          _mlyItem(collection, id).whenComplete(() {
        _pending.remove(id);
      });
    }
    return _pending[id] ??= _loadItem(collection, id, host)
        .whenComplete(() {
      _pending.remove(id);
    });
  }

  Future<StreetItem?> _loadItem(String collection, String id, String? host) async {
    final hosts = {?host, ..._hosts.reversed};
    final sw = Stopwatch()..start();
    for (var attempt = 0; attempt < 2; attempt++) {
      final body = await _first([
        for (final h in hosts) '$h/api/collections/$collection/items/$id',
      ], accept: (j) => j['assets'] != null,
          timeout: const Duration(seconds: 6));
      final it = body == null ? null : StreetItem.fromJson(body, host);
      if (it != null) {
        if (_items.length > 3000) _items.clear();
        return _items[id] = it;
      }
      DLog.w('pmx', 'item $id attempt $attempt failed ${sw.elapsedMilliseconds}ms');
    }
    return null;
  }

  /// HD equirectangular picture built from the tiles in two passes: the
  /// tiles around [facing] (degrees from the picture centre) first, then the
  /// rest. [onImage] receives each composite; [alive] stops the work early.
  static Future<bool> panoramaHd(
    StreetItem it,
    ui.Image low, {
    required double facing,
    required void Function(ui.Image img, bool full) onImage,
    required bool Function() alive,
    int maxW = 4096,
  }) async {
    final base = it.tileBase;
    if (base == null || it.tw == 0 || it.th == 0) return false;
    final s = (maxW / (it.tile * it.tw)).clamp(0.0, 1.0);
    final side = (it.tile * s).floorToDouble();
    final w = (side * it.tw).round(), h = (side * it.th).round();
    var x = 0.5 + facing / 360;
    x -= x.floorToDouble();
    final cx = (x * it.tw).floor();
    final first = <(int, int)>[];
    final rest = <(int, int)>[];
    final midRows = {it.th ~/ 2 - 1, it.th ~/ 2};
    for (var r = 0; r < it.th; r++) {
      for (var c = 0; c < it.tw; c++) {
        var dc = (c - cx).abs();
        if (dc > it.tw / 2) dc = it.tw - dc;
        (dc <= 1 && midRows.contains(r) ? first : rest).add((c, r));
      }
    }
    final tiles = <(int, int), ui.Image>{};
    Future<bool> fetch(List<(int, int)> cells) async {
      final got = await Future.wait([
        for (final (c, r) in cells)
          http
              .get(Uri.parse('$base${c}_$r.jpg'))
              .timeout(const Duration(seconds: 12))
              .then<ui.Image?>((res) async {
            if (res.statusCode != 200) return null;
            final codec = await ui.instantiateImageCodec(res.bodyBytes,
                targetWidth: side.round(), targetHeight: side.round());
            return (await codec.getNextFrame()).image;
          }).catchError((_) => null),
      ]);
      for (var i = 0; i < cells.length; i++) {
        final g = got[i];
        if (g != null) tiles[cells[i]] = g;
      }
      return got.every((g) => g != null);
    }

    Future<ui.Image> compose() async {
      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec);
      final paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;
      canvas.drawImageRect(
          low,
          ui.Rect.fromLTWH(0, 0, low.width.toDouble(), low.height.toDouble()),
          ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
          paint);
      tiles.forEach((k, t) {
        canvas.drawImage(t, ui.Offset(k.$1 * side, k.$2 * side), paint);
      });
      return rec.endRecording().toImage(w, h);
    }

    try {
      await fetch(first);
      if (!alive()) return false;
      if (tiles.isNotEmpty) onImage(await compose(), false);
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (!alive()) return false;
      final ok = await fetch(rest);
      if (!alive()) return false;
      onImage(await compose(), ok && tiles.length == it.tw * it.th);
      return true;
    } catch (_) {
      return false;
    } finally {
      for (final t in tiles.values) {
        t.dispose();
      }
    }
  }

  Future<Map<String, dynamic>?> _first(List<String> urls,
      {required bool Function(Map<String, dynamic>) accept,
      Duration timeout = const Duration(seconds: 6)}) async {
    var left = urls.length;
    final done = Completer<Map<String, dynamic>?>();
    final why = <String>[];
    final sw = Stopwatch()..start();
    for (final u in urls) {
      http.get(Uri.parse(u)).timeout(timeout).then((r) {
        if (r.statusCode != 200) {
          why.add('${Uri.parse(u).host}:${r.statusCode}');
          return null;
        }
        final j = jsonDecode(r.body);
        if (j is Map<String, dynamic> && accept(j)) return j;
        why.add('${Uri.parse(u).host}:empty');
        return null;
      }).catchError((Object e) {
        why.add('${Uri.parse(u).host}:${e.runtimeType}');
        return null;
      }).then((j) {
        left--;
        if (done.isCompleted) return;
        if (j != null) {
          done.complete(j);
        } else if (left == 0) {
          DLog.w('net', 'all failed ${sw.elapsedMilliseconds}ms ${why.join(' ')} '
              '${DLog.host(u)}');
          done.complete(null);
        }
      });
    }
    return done.future;
  }

  List<String> _pick(dynamic body, double lat, double lon, int max) {
    final feats = (body is Map ? body['features'] : null) as List? ?? const [];
    final cands = <(String, double, DateTime, double, double)>[];
    for (final f in feats) {
      if (f is! Map) continue;
      final coords = (f['geometry']?['coordinates'] as List?)?.cast<num>();
      final assets = f['assets'] as Map?;
      final props = (f['properties'] as Map?) ?? const {};
      final sd = (assets?['sd']?['href'] ?? assets?['thumb']?['href']) as String?;
      if (coords == null || coords.length < 2 || sd == null) continue;
      final pLon = coords[0].toDouble(), pLat = coords[1].toDouble();
      final fov =
          (props['pers:interior_orientation']?['field_of_view'] as num?) ?? 0;
      final az = (props['view:azimuth'] as num?)?.toDouble();
      final dt = DateTime.tryParse('${props['datetime']}') ?? DateTime(2000);
      var x = -1.0;
      if (fov >= 300) {
        if (az == null) continue;
        final b = bearingDeg(pLat, pLon, lat, lon);
        x = 0.5 + (b - az) / 360;
        x -= x.floorToDouble();
      }
      var tiles = '';
      final tpl = f['asset_templates']?['tiles']?['href'] as String?;
      final tm = (props['tiles:tile_matrix_sets']?['geovisio']?['tileMatrix']
              as List?)
          ?.firstOrNull;
      if (x >= 0 && tpl != null && tm is Map && tpl.contains('{TileCol}')) {
        final base = tpl.substring(0, tpl.indexOf('{TileCol}'));
        tiles = '&tw=${tm['matrixWidth']}&th=${tm['matrixHeight']}'
            '&tb=${Uri.encodeComponent(base)}';
      }
      String? via;
      for (final l in (f['links'] as List? ?? const [])) {
        if (l is Map && l['rel'] == 'via' && l['href'] is String) via = l['href'];
      }
      final known = StreetItem.fromJson(Map<String, dynamic>.from(f), via);
      if (known != null) _items[known.id] = known;
      final url = '$sd$_kTag${x.toStringAsFixed(4)}'
          '&c=${f['collection']}&i=${f['id']}$tiles'
          '${via == null ? '' : '&h=${Uri.encodeComponent(via)}'}';
      cands.add((url, distanceM(pLat, pLon, lat, lon), dt, pLat, pLon));
    }
    cands.sort((a, b) {
      final byYear = b.$3.year.compareTo(a.$3.year);
      if (byYear != 0) return byYear;
      return (a.$2 - 15).abs().compareTo((b.$2 - 15).abs());
    });
    final out = <String>[];
    final spots = <(double, double)>[];
    for (final c in cands) {
      if (spots.any((s) => distanceM(s.$1, s.$2, c.$4, c.$5) < 6)) continue;
      spots.add((c.$4, c.$5));
      out.add(c.$1);
      if (out.length >= max) break;
    }
    return out;
  }

  /// Network URL without the crop hint.
  static String fetchUrl(String url) {
    final i = url.indexOf(_kTag);
    return i < 0 ? url : url.substring(0, i);
  }

  /// Full-resolution sector built from the HD tiles, or null when the URL
  /// has no tile info (caller falls back to the sd picture).
  static Future<Uint8List?> renderTiles(String url) async {
    final i = url.indexOf(_kTag);
    if (i < 0) return null;
    final q = Uri.splitQueryString(url.substring(i + 1));
    final x = double.tryParse(q['pmx'] ?? '');
    final tw = int.tryParse(q['tw'] ?? ''), th = int.tryParse(q['th'] ?? '');
    final base = q['tb'];
    if (x == null || x < 0 || tw == null || th == null || base == null) {
      return null;
    }
    const span = 0.25, top = 0.30, height = 0.33;
    final c0 = ((x - span / 2) * tw).floor();
    final c1 = ((x + span / 2) * tw).ceil() - 1;
    final r0 = (top * th).floor();
    final r1 = ((top + height) * th).ceil() - 1;
    final jobs = <Future<(int, int, ui.Image?)>>[];
    for (var c = c0; c <= c1; c++) {
      for (var r = r0; r <= r1; r++) {
        final col = ((c % tw) + tw) % tw;
        jobs.add(() async {
          try {
            final res = await http
                .get(Uri.parse('$base${col}_$r.jpg'))
                .timeout(const Duration(seconds: 8));
            if (res.statusCode != 200) return (c, r, null);
            final codec = await ui.instantiateImageCodec(res.bodyBytes);
            return (c, r, (await codec.getNextFrame()).image);
          } catch (_) {
            return (c, r, null);
          }
        }());
      }
    }
    final tiles = await Future.wait(jobs);
    if (tiles.any((t) => t.$3 == null)) {
      for (final t in tiles) {
        t.$3?.dispose();
      }
      return null;
    }
    final tile = tiles.first.$3!.width.toDouble();
    final fullW = tile * tw, fullH = tile * th;
    final left = (x - span / 2) * fullW - c0 * tile;
    final topPx = top * fullH - r0 * tile;
    final cw = span * fullW, ch = height * fullH;
    final scale = cw > 1400 ? 1400 / cw : 1.0;
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    canvas.scale(scale);
    final paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;
    for (final (c, r, img) in tiles) {
      canvas.drawImage(
          img!, ui.Offset((c - c0) * tile - left, (r - r0) * tile - topPx), paint);
    }
    final out = await rec
        .endRecording()
        .toImage((cw * scale).round(), (ch * scale).round());
    final data = await out.toByteData(format: ui.ImageByteFormat.png);
    out.dispose();
    for (final t in tiles) {
      t.$3!.dispose();
    }
    return data?.buffer.asUint8List();
  }

  /// Applies the crop hint of [url] to downloaded [bytes] (PNG out).
  static Future<Uint8List?> transform(String url, Uint8List bytes) async {
    final i = url.indexOf(_kTag);
    if (i < 0) return bytes;
    final x = double.tryParse(url.substring(i + _kTag.length).split('&').first);
    if (x == null || x < 0) return bytes;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final img = (await codec.getNextFrame()).image;
      final w = img.width.toDouble(), h = img.height.toDouble();
      final cw = w * 0.25, top = h * 0.30, ch = h * 0.33;
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      final p = ui.Paint()..filterQuality = ui.FilterQuality.medium;
      var left = x * w - cw / 2;
      if (left < 0) left += w;
      final first = (w - left).clamp(0.0, cw);
      c.drawImageRect(img, ui.Rect.fromLTWH(left, top, first, ch),
          ui.Rect.fromLTWH(0, 0, first, ch), p);
      if (first < cw) {
        c.drawImageRect(img, ui.Rect.fromLTWH(0, top, cw - first, ch),
            ui.Rect.fromLTWH(first, 0, cw - first, ch), p);
      }
      final out = await rec.endRecording().toImage(cw.round(), ch.round());
      final data = await out.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      out.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }
}

/// Where a street picture sits in its capture sequence.
({String collection, String id, String? host})? streetRef(String url) {
  final i = url.indexOf(_kTag);
  if (i < 0) return null;
  final q = Uri.splitQueryString(url.substring(i + 1));
  final c = q['c'], id = q['i'];
  if (c == null || id == null || c == 'null') return null;
  return (collection: c, id: id, host: q['h']);
}

class StreetItem {
  StreetItem({
    required this.id,
    required this.collection,
    required this.lat,
    required this.lon,
    required this.image,
    required this.azimuth,
    required this.pano,
    required this.when,
    this.prev,
    this.next,
    this.host,
    this.tileBase,
    this.tw = 0,
    this.th = 0,
    this.tile = 0,
    this.source = 'pmx',
    this.hdUrl,
    this.rank,
  });

  final int? rank;

  final String source;
  String? hdUrl;

  StreetItem withLinks(({String id, double lat, double lon})? p,
          ({String id, double lat, double lon})? n) =>
      StreetItem(
        id: id,
        collection: collection,
        lat: lat,
        lon: lon,
        image: image,
        azimuth: azimuth,
        pano: pano,
        when: when,
        prev: p,
        next: n,
        host: host,
        tileBase: tileBase,
        tw: tw,
        th: th,
        tile: tile,
        source: source,
        hdUrl: hdUrl,
        rank: rank,
      );

  static StreetItem? fromMly(Map<String, dynamic> m) {
    final g = ((m['computed_geometry'] ?? m['geometry']) as Map?)?['coordinates']
        as List?;
    final img = (m['thumb_2048_url'] as String?) ?? '';
    final seq = m['sequence'] as String?;
    if (g == null || g.length < 2 || seq == null) return null;
    final pano = m['is_pano'] == true;
    final t = m['captured_at'] as num?;
    return StreetItem(
      id: 'm:${m['id']}',
      collection: seq,
      lat: (g[1] as num).toDouble(),
      lon: (g[0] as num).toDouble(),
      image: img,
      azimuth: ((m['computed_compass_angle'] ?? m['compass_angle']) as num?)
              ?.toDouble() ??
          0,
      pano: pano,
      when: t == null ? null : DateTime.fromMillisecondsSinceEpoch(t.toInt()),
      source: 'mly',
      hdUrl: pano ? m['thumb_original_url'] as String? : null,
    );
  }

  final String? host, tileBase;
  final int tw, th;
  final double tile;

  /// Travel direction along the sequence, smoothed over several pictures
  /// (single neighbours sit 1–3 m apart, inside GPS noise).
  double? seqDir;

  List<({String id, double lat, double lon})> side = const [];
  bool sided = false;

  List<({String id, double lat, double lon})> get links =>
      [?next, ?prev, ...side];

  double? get forward {
    if (seqDir != null) return seqDir;
    final p = prev, n = next;
    if (p != null && n != null && distanceM(p.lat, p.lon, n.lat, n.lon) > 2) {
      return bearingDeg(p.lat, p.lon, n.lat, n.lon);
    }
    if (n != null) return bearingDeg(lat, lon, n.lat, n.lon);
    if (p != null) return bearingDeg(p.lat, p.lon, lat, lon);
    return null;
  }

  /// Direction of a neighbour, along the smoothed sequence line.
  double dirOf(({String id, double lat, double lon}) n) {
    if (n.id != next?.id && n.id != prev?.id) {
      return bearingDeg(lat, lon, n.lat, n.lon);
    }
    final f = forward ?? bearingDeg(lat, lon, n.lat, n.lon);
    return n.id == next?.id ? f : (f + 180) % 360;
  }

  ({String id, double lat, double lon})? toward(double bearing,
      {double within = 70}) {
    ({String id, double lat, double lon})? best;
    var bestD = within;
    for (final n in links) {
      var d = (dirOf(n) - bearing) % 360;
      if (d > 180) d = 360 - d;
      if (d < 0) d = -d;
      if (d <= bestD) {
        bestD = d;
        best = n;
      }
    }
    return best;
  }

  final String id, collection;
  String image;
  final double lat, lon, azimuth;
  final bool pano;
  final DateTime? when;
  ({String id, double lat, double lon})? prev, next;

  static StreetItem? fromJson(Map<String, dynamic> j, [String? host]) {
    final c = (j['geometry']?['coordinates'] as List?)?.cast<num>();
    final a = j['assets'] as Map?;
    final img = (a?['sd']?['href'] ?? a?['thumb']?['href']) as String?;
    if (c == null || c.length < 2 || img == null) return null;
    final p = (j['properties'] as Map?) ?? const {};
    final tpl = j['asset_templates']?['tiles']?['href'] as String?;
    final tm = (p['tiles:tile_matrix_sets']?['geovisio']?['tileMatrix'] as List?)
        ?.firstOrNull as Map?;
    ({String id, double lat, double lon})? link(String rel) {
      for (final l in (j['links'] as List? ?? const [])) {
        if (l is! Map || l['rel'] != rel) continue;
        final g = (l['geometry']?['coordinates'] as List?)?.cast<num>();
        final id = l['id'] as String?;
        if (g == null || g.length < 2 || id == null) continue;
        final la = g[1].toDouble(), lo = g[0].toDouble();
        if (distanceM(c[1].toDouble(), c[0].toDouble(), la, lo) > 40) return null;
        return (id: id, lat: la, lon: lo);
      }
      return null;
    }

    return StreetItem(
      id: '${j['id']}',
      collection: '${j['collection']}',
      lat: c[1].toDouble(),
      lon: c[0].toDouble(),
      image: img,
      azimuth: (p['view:azimuth'] as num?)?.toDouble() ?? 0,
      pano: ((p['pers:interior_orientation']?['field_of_view'] as num?) ?? 0) >= 300,
      when: DateTime.tryParse('${p['datetime']}'),
      prev: link('prev'),
      next: link('next'),
      host: host,
      tileBase: tpl != null && tpl.contains('{TileCol}')
          ? tpl.substring(0, tpl.indexOf('{TileCol}'))
          : null,
      tw: (tm?['matrixWidth'] as num?)?.toInt() ?? 0,
      th: (tm?['matrixHeight'] as num?)?.toInt() ?? 0,
      tile: (tm?['tileWidth'] as num?)?.toDouble() ?? 0,
      rank: (p['geovisio:rank_in_collection'] as num?)?.toInt(),
    );
  }
}
