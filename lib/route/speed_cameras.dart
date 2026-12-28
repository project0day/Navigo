/// Speed and red-light cameras ahead on the route.
///
/// OpenStreetMap data, kept on the device in map cells so a known area works
/// without a network, and the official list of France.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../core/dlog.dart';
import '../core/geo_math.dart';
import '../offline/pack.dart';
import 'official_radars.dart';
import 'overpass.dart';
import 'route_track.dart';
import 'speed_limits.dart' show parseMaxspeed;

enum CamKind { speed, redLight, average }

class SpeedCam {
  const SpeedCam({
    required this.lat,
    required this.lon,
    this.maxspeed,
    this.kind = CamKind.speed,
    this.course,
    this.axis,
    this.rough = false,
  });
  final double lat, lon;

  /// The place is known to some hundred metres only.
  final bool rough;
  final int? maxspeed;
  final CamKind kind;

  /// Travel direction it watches, when mapped.
  final double? course;

  /// Where the lens points: along the road, either way.
  final double? axis;

  Map<String, dynamic> toJson() => {
        'a': lat,
        'o': lon,
        if (maxspeed != null) 'm': maxspeed,
        if (kind != CamKind.speed) 'k': kind.index,
        if (course != null) 'c': course!.round(),
        if (axis != null) 'x': axis!.round(),
      };

  factory SpeedCam.fromJson(Map<String, dynamic> j) => SpeedCam(
        lat: (j['a'] as num).toDouble(),
        lon: (j['o'] as num).toDouble(),
        maxspeed: (j['m'] as num?)?.toInt(),
        kind: CamKind.values[(j['k'] as num? ?? 0).toInt()],
        course: (j['c'] as num?)?.toDouble(),
        axis: (j['x'] as num?)?.toDouble(),
      );
}

/// A camera placed on the current route.
class RouteCam {
  RouteCam(this.cam, this.s);
  final SpeedCam cam;

  /// Metres from the start of the route.
  final double s;
  int stage = 0;
}

class CamAlert {
  const CamAlert({
    required this.cam,
    required this.distanceM,
    required this.limit,
    required this.leadM,
    required this.speeding,
  });
  final SpeedCam cam;
  final double distanceM;

  /// Limit to keep, from the camera itself or from the road.
  final int? limit;

  /// Distance at which the warning started, for the countdown.
  final double leadM;
  final bool speeding;

  bool get close => distanceM <= 150;
}

enum CamEvent { none, ahead, slowDown }

/// Cameras of [cams] that watch this route, in driving order.
List<RouteCam> camsOnRoute(RouteTrack track, List<SpeedCam> cams) {
  final hits = <RouteCam>[];
  for (final c in cams) {
    for (final m in track.passes(c.lat, c.lon, c.rough ? 60 : 32)) {
      final brg = track.bearingAt(m.s, back: 25, ahead: 25);
      if (c.course != null && bearingGap(c.course!, brg) > 75) continue;
      if (c.axis != null) {
        final gap = bearingGap(c.axis!, brg);
        if (math.min(gap, 180 - gap) > 55) continue;
      }
      hits.add(RouteCam(c, m.s));
    }
  }
  hits.sort((a, b) => a.s.compareTo(b.s));
  final out = <RouteCam>[];
  for (final h in hits) {
    // One gantry is often mapped as several nodes.
    if (out.isNotEmpty && h.s - out.last.s < 90) {
      if (out.last.cam.maxspeed == null && h.cam.maxspeed != null) {
        out.last = h;
      }
      continue;
    }
    out.add(h);
  }
  return out;
}

/// Watches the cameras of one route.
class CamWatch {
  CamWatch(this.cams);
  final List<RouteCam> cams;
  double _lead = 0;

  /// Those worth an icon on the map right now.
  List<RouteCam> near(double s) =>
      [for (final c in cams) if (c.s > s - 40 && c.s < s + 1500) c];

  (CamAlert?, CamEvent) feed(double s, double speed, {int? roadLimit}) {
    RouteCam? next;
    for (final c in cams) {
      if (c.s > s - 5) {
        next = c;
        break;
      }
    }
    if (next == null) return (null, CamEvent.none);
    final d = math.max(0.0, next.s - s);
    final lead = (speed * 24).clamp(350.0, 1100.0);
    if (next.stage == 0 && d > lead) return (null, CamEvent.none);
    final limit = next.cam.maxspeed ?? roadLimit;
    final speeding = limit != null &&
        next.cam.kind != CamKind.redLight &&
        speed * 3.6 > limit + 3;
    var event = CamEvent.none;
    if (next.stage == 0) {
      next.stage = 1;
      _lead = math.max(d, 1);
      event = CamEvent.ahead;
    } else if (next.stage == 1 && speeding && d < math.max(150, speed * 9)) {
      next.stage = 2;
      event = CamEvent.slowDown;
    }
    return (
      CamAlert(
        cam: next.cam,
        distanceM: d,
        limit: limit,
        leadM: _lead,
        speeding: speeding,
      ),
      event,
    );
  }
}

class CameraStore {
  CameraStore(this._op);

  static const double _cell = 0.25;
  static const int _maxCells = 160;
  static const _fresh = Duration(days: 14);

  /// Set by the app before [load].
  static String? documentsDir;

  final Overpass _op;
  final Map<String, (DateTime, List<SpeedCam>)> _cells = {};

  File get _file => File(
      '${documentsDir ?? Directory.systemTemp.path}/navigo_cams2.json');

  Future<void> load() async {
    try {
      if (!_file.existsSync()) return;
      final j = jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
      for (final e in j.entries) {
        final v = e.value as Map<String, dynamic>;
        _cells[e.key] = (
          DateTime.fromMillisecondsSinceEpoch(v['t'] as int),
          [
            for (final c in v['c'] as List)
              SpeedCam.fromJson(c as Map<String, dynamic>),
          ],
        );
      }
    } catch (e) {
      DLog.w('cams', 'cache unreadable $e');
    }
  }

  static String _key(double lat, double lon) =>
      '${(lat / _cell).floor()},${(lon / _cell).floor()}';

  static Set<String> _keysOf(RouteTrack t) => {
        for (var s = 0.0; s < t.length + 2000; s += 2000)
          _key(t.pointAt(s)[0], t.pointAt(s)[1]),
      };

  /// Cameras known in the cells under the route.
  List<SpeedCam> around(RouteTrack t) {
    final keys = _keysOf(t);
    final known = [for (final k in keys) ...?_cells[k]?.$2];
    return [
      ...known,
      for (final k in keys)
        if (k.split(',').map((v) => int.parse(v) * _cell).toList()
            case [final s, final w])
          ...OfficialRadars.I.missing(
              known, (s, w, s + _cell - 1e-9, w + _cell - 1e-9)),
    ];
  }

  /// Downloads missing or old cells. False when some could not be loaded.
  Future<bool> ensure(RouteTrack t) async {
    final now = DateTime.now();
    final need = <String>[];
    for (final k in _keysOf(t)) {
      if (_cells[k] != null && now.difference(_cells[k]!.$1) <= _fresh) continue;
      if (await RegionPacks.I.text('cams', k) case final own?) {
        _cells[k] = (now, [
          if (own.isNotEmpty)
            for (final c in jsonDecode(own) as List)
              SpeedCam.fromJson(c as Map<String, dynamic>),
        ]);
      } else {
        need.add(k);
      }
    }
    if (need.isEmpty) return true;
    for (var i = 0; i < need.length; i += 12) {
      final part = need.sublist(i, math.min(i + 12, need.length));
      final json = await _op.query(_query(part),
          minGap: const Duration(seconds: 1));
      if (json == null) return false;
      final cams = parse(json as Map<String, dynamic>);
      for (final k in part) {
        _cells[k] = (
          now,
          [for (final c in cams) if (_key(c.lat, c.lon) == k) c],
        );
      }
      DLog.w('cams', 'loaded ${part.length} cells, ${cams.length} cameras');
    }
    await _save();
    return true;
  }

  static String _query(List<String> keys) {
    final nodes = StringBuffer(), rels = StringBuffer();
    for (final k in keys) {
      final p = k.split(',').map((e) => int.parse(e) * _cell).toList();
      final box = '(${p[0]},${p[1]},${p[0] + _cell},${p[1] + _cell})';
      nodes.write('node["highway"="speed_camera"]$box;');
      rels.write('relation["type"="enforcement"]$box;');
    }
    return '[out:json][timeout:25];($rels)->.r;($nodes node(r.r);)->.n;'
        '.r out body;.n out body qt;';
  }

  static List<SpeedCam> parse(Map<String, dynamic> json) {
    final nodes = <int, Map>{};
    final rels = <Map>[];
    for (final e in json['elements'] as List? ?? const []) {
      if (e is! Map) continue;
      if (e['type'] == 'node') nodes[(e['id'] as num).toInt()] = e;
      if (e['type'] == 'relation') rels.add(e);
    }
    final out = <SpeedCam>[];
    final covered = <int>{};
    for (final r in rels) {
      final tags = r['tags'] as Map? ?? const {};
      final kind = switch (tags['enforcement']) {
        'maxspeed' => CamKind.speed,
        'average_speed' => CamKind.average,
        'traffic_signals' => CamKind.redLight,
        _ => null,
      };
      if (kind == null) continue;
      Map? from, to;
      final devices = <int>[];
      for (final m in r['members'] as List? ?? const []) {
        if (m is! Map || m['type'] != 'node') continue;
        final id = (m['ref'] as num).toInt();
        switch (m['role']) {
          case 'device':
            devices.add(id);
          case 'from':
            from = nodes[id];
          case 'to':
            to = nodes[id];
        }
      }
      for (final id in devices) {
        final d = nodes[id];
        if (d == null) continue;
        final dt = d['tags'] as Map? ?? const {};
        final lat = (d['lat'] as num).toDouble();
        final lon = (d['lon'] as num).toDouble();
        final end = to ?? d;
        double? course;
        if (from != null &&
            distanceM((from['lat'] as num).toDouble(),
                    (from['lon'] as num).toDouble(), lat, lon) >
                15) {
          course = bearingDeg(
            (from['lat'] as num).toDouble(),
            (from['lon'] as num).toDouble(),
            (end['lat'] as num).toDouble(),
            (end['lon'] as num).toDouble(),
          );
        }
        covered.add(id);
        out.add(SpeedCam(
          lat: lat,
          lon: lon,
          kind: kind,
          maxspeed: parseMaxspeed(tags) ?? parseMaxspeed(dt),
          course: course,
        ));
      }
    }
    nodes.forEach((id, n) {
      final tags = n['tags'] as Map?;
      if (tags?['highway'] != 'speed_camera' || covered.contains(id)) return;
      final dir = tags!['camera:direction'] ?? tags['direction'];
      out.add(SpeedCam(
        lat: (n['lat'] as num).toDouble(),
        lon: (n['lon'] as num).toDouble(),
        maxspeed: parseMaxspeed(tags),
        axis: dir is String ? _bearing(dir) : null,
      ));
    });
    return out;
  }

  static double? _bearing(String v) {
    final n = double.tryParse(v);
    if (n != null) return n % 360;
    const names = [
      'N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', //
      'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW',
    ];
    final i = names.indexOf(v.toUpperCase());
    return i < 0 ? null : i * 22.5;
  }

  Future<void> _save() async {
    if (_cells.length > _maxCells) {
      final old = _cells.keys.toList()
        ..sort((a, b) => _cells[a]!.$1.compareTo(_cells[b]!.$1));
      old.take(_cells.length - _maxCells).forEach(_cells.remove);
    }
    try {
      await _file.writeAsString(jsonEncode({
        for (final e in _cells.entries)
          e.key: {
            't': e.value.$1.millisecondsSinceEpoch,
            'c': [for (final c in e.value.$2) c.toJson()],
          },
      }));
    } catch (e) {
      DLog.w('cams', 'cache not saved $e');
    }
  }
}
