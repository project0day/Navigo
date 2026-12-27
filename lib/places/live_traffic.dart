/// Worldwide live traffic, by way of a relay that holds the key. Works only in
/// builds that were given its address.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/dlog.dart';
import '../core/geo_math.dart';
import '../core/mvt.dart';
import '../core/strings.dart';
import '../route/route_track.dart';
import 'traffic.dart';

/// Everything the service knows about one incident.
class RoadDetails {
  const RoadDetails({
    this.roads = const [],
    this.street = '',
    this.from = '',
    this.to = '',
    this.notes = const [],
    this.meters = 0,
    this.late = 0,
    this.reports = 0,
    this.since,
    this.until,
    this.course,
    this.line = const [],
  });
  final List<String> roads, notes;

  /// The part of the road it covers, lat and lon.
  final List<List<double>> line;

  /// The street it is on, and the crossings before and after it.
  final String street, from, to;
  final double meters;

  /// Minutes lost.
  final int late;
  final int reports;
  final DateTime? since, until;

  /// Where the cars on it are going, in degrees.
  final double? course;
}

class LiveTraffic {
  LiveTraffic._();
  static final LiveTraffic I = LiveTraffic._();

  static const host = String.fromEnvironment('TRAFFIC_URL');
  static const on = host != '';
  static const ua = {'User-Agent': 'nav/1.0'};
  static const _fresh = Duration(minutes: 4);

  /// Speed against that of an empty road, drawn by the map itself.
  static const flowTiles = '$host/flow/{z}/{x}/{y}.pbf';
  static const flowLayer = 'Traffic flow';

  final Map<String, (DateTime, List<RoadEvent>)> _have = {};

  /// After a refusal the free sources take over for a while.
  DateTime _pause = DateTime(2000);

  bool _refused(int code, String what) {
    if (code == 200) return false;
    DLog.w('traffic', 'live $what $code');
    if (code == 403 || code == 429) {
      _pause = DateTime.now().add(const Duration(minutes: 10));
    }
    return true;
  }

  bool get ready => on && DateTime.now().isAfter(_pause);

  static String get _lang => switch (S.current.languageCode) {
        'ru' => 'ru-RU',
        'fr' => 'fr-FR',
        'es' => 'es-ES',
        'de' => 'de-DE',
        _ => 'en-GB',
      };

  /// Accidents, closures and works on the [tiles], null when nobody answers.
  Future<List<RoadEvent>?> events(int z, List<(int, int)> tiles) async {
    if (!ready) return null;
    final got = await Future.wait([for (final (x, y) in tiles) _tile(z, x, y)]);
    if (got.every((l) => l == null)) return null;
    return [for (final l in got) ...?l];
  }

  Future<List<RoadEvent>?> _tile(int z, int x, int y) async {
    final id = '$_lang/$z/$x/$y', h = _have[id];
    if (h != null && DateTime.now().difference(h.$1) < _fresh) return h.$2;
    try {
      final r = await http
          .get(
              Uri.parse('$host/events/$z/$x/$y.pbf?language=$_lang'),
              headers: ua)
          .timeout(const Duration(seconds: 10));
      if (_refused(r.statusCode, 'events')) return null;
      final l = readEvents(r.bodyBytes, z, x, y);
      if (_have.length > 80) _have.clear();
      _have[id] = (DateTime.now(), l);
      return l;
    } catch (e) {
      DLog.w('traffic', 'live events ${e.runtimeType}');
      return null;
    }
  }

  /// Asked for only when somebody wants to read it.
  Future<RoadDetails?> about(RoadEvent e) async {
    if (!ready || !e.live) return null;
    try {
      final r = await http
          .get(
              Uri.parse('$host/near/${e.lat.toStringAsFixed(3)},'
                  '${e.lon.toStringAsFixed(3)}?language=$_lang'),
              headers: ua)
          .timeout(const Duration(seconds: 4));
      if (_refused(r.statusCode, 'details')) return null;
      return readDetails(utf8.decode(r.bodyBytes), e);
    } catch (x) {
      DLog.w('traffic', 'live details ${x.runtimeType}');
      return null;
    }
  }

  /// Accident, closed, roadworks: the title of the card says as much.
  static const _plainWords = {201, 401, 701};

  static final _onRoad = RegExp(r'^(.*?)\s*\(([^()]+)\)$');

  static RoadDetails? readDetails(String body, RoadEvent e) {
    Map? best;
    List<List<num>> shape = const [];
    var least = 400.0;
    for (final i in (jsonDecode(body) as Map)['incidents'] as List? ?? const []) {
      final p = (i as Map)['properties'] as Map, g = i['geometry'] as Map;
      final c = g['coordinates'] as List;
      final line = [
        for (final q in g['type'] == 'Point' ? [c] : c) (q as List).cast<num>(),
      ];
      var d = double.infinity;
      for (final q in line) {
        d = math.min(d,
            distanceM(e.lat, e.lon, q[1].toDouble(), q[0].toDouble()));
      }
      if (d > 150) continue;
      // Two things may share a place: the one with the same sign is meant.
      final same = (p['events'] as List? ?? const [])
          .any((v) => _kind((v as Map)['iconCategory']) == e.kind);
      if (!same) d += 200;
      final said = {
        for (final v in p['events'] as List? ?? const [])
          '${(v as Map)['description']}',
      };
      final seen = e.text.split('. ').toSet();
      d += 30 *
          (said.difference(seen).length +
              seen.where((s) => s.isNotEmpty && !s.startsWith('+'))
                  .toSet()
                  .difference(said)
                  .length);
      if (d < least) {
        least = d;
        best = p;
        shape = line;
      }
    }
    if (best == null) return null;
    String text(Object? v) => '${v ?? ''}'.trim();
    var from = text(best['from']), to = text(best['to']), street = '';
    final a = _onRoad.firstMatch(from), b = _onRoad.firstMatch(to);
    if (b != null && (from.isEmpty || a?[2] == b[2])) {
      street = b[2]!;
      to = b[1]!;
      from = a?[1] ?? '';
    }
    if (from == to) from = '';
    final p = shape.first, q = shape.last;
    return RoadDetails(
      roads: [for (final r in best['roadNumbers'] as List? ?? const []) '$r'],
      street: street,
      from: from,
      to: to,
      notes: {
        for (final v in best['events'] as List? ?? const [])
          if (!_plainWords.contains((v as Map)['code']) ||
              _kind(v['iconCategory']) != e.kind)
            text(v['description']),
      }.where((s) => s.isNotEmpty).toList(),
      meters: (best['length'] as num? ?? 0).toDouble(),
      late: ((best['delay'] as num? ?? 0) / 60).round(),
      reports: (best['numberOfReports'] as num? ?? 0).toInt(),
      since: DateTime.tryParse(text(best['startTime'])),
      until: DateTime.tryParse(text(best['endTime'])),
      line: [for (final q in shape) [q[1].toDouble(), q[0].toDouble()]],
      course: identical(p, q)
          ? null
          : bearingDeg(p[1].toDouble(), p[0].toDouble(), q[1].toDouble(),
              q[0].toDouble()),
    );
  }

  static const _big = {'Motorway', 'International road', 'Major road'};

  static RoadEventKind? _kind(Object? category) => switch (category) {
        1 => RoadEventKind.accident,
        7 || 9 => RoadEventKind.works,
        8 => RoadEventKind.closed,
        2 || 3 || 4 || 5 || 10 || 11 || 14 => RoadEventKind.hazard,
        _ => null,
      };

  static List<RoadEvent> readEvents(Uint8List tile, int z, int x, int y) {
    final out = <RoadEvent>[];
    for (final f in readPoints(tile, 'Traffic incident POI')) {
      final p = f.props;
      if (p['poi_type'] == 'end_poi') continue;
      RoadEventKind? kind;
      final notes = <String>{};
      for (final s in const ['', '_0', '_1', '_2', '_3']) {
        final k = _kind(p['icon_category$s']);
        if (k == null) continue;
        if (kind == null || k.index < kind.index) kind = k;
        if (p['description$s'] case final String t) notes.add(t);
      }
      if (kind == null) continue;
      final big = _big.contains(p['road_type']);
      final from = switch (kind) {
        RoadEventKind.accident || RoadEventKind.hazard => big ? 6 : 10,
        RoadEventKind.closed => big ? 9 : 13,
        _ => big ? 11 : 14,
      };
      if (z < from) continue;
      final late = ((p['delay'] as num? ?? 0) / 60).round();
      if (late > 0) notes.add('+$late ${S.of('min')}');
      final (lat, lon) = f.place(z, x, y);
      out.add(RoadEvent(kind, lat, lon, '', notes.join('. '), null, live: true));
    }
    return out;
  }

  /// The way ahead as it is now. [seconds] is the plan without traffic for
  /// what is left of the [track] after [from] metres.
  Future<RouteTraffic?> along(RouteTrack track, double seconds,
      {double from = 0}) async {
    final left = track.length - from;
    if (!ready || left < 300 || seconds < 30) return null;
    final step = math.max(40.0, left / 1200);
    final pts = [
      for (var s = from; s < track.length; s += step) track.pointAt(s),
      track.line.last,
    ];
    String at(List<double> p) =>
        '${p[0].toStringAsFixed(6)},${p[1].toStringAsFixed(6)}';
    try {
      final r = await http
          .post(
            Uri.parse('$host/route/${at(pts.first)}:${at(pts.last)}'),
            headers: {...ua, 'Content-Type': 'application/json'},
            body: jsonEncode({
              'supportingPoints': [
                for (final p in pts) {'latitude': p[0], 'longitude': p[1]},
              ],
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (_refused(r.statusCode, 'route')) return null;
      final body = r.body, line = track.line;
      return await _readOff(body, line, seconds, from);
    } catch (e) {
      DLog.w('traffic', 'live route ${e.runtimeType}');
      return null;
    }
  }

  /// Seconds the whole [track] takes when leaving at [when].
  Future<double?> forecast(RouteTrack track, DateTime when) async {
    if (!on || track.length < 300) return null;
    final step = math.max(80.0, track.length / 250);
    final pts = [
      for (var s = 0.0; s < track.length; s += step) track.pointAt(s),
      track.line.last,
    ];
    String at(List<double> p) =>
        '${p[0].toStringAsFixed(6)},${p[1].toStringAsFixed(6)}';
    final t = '${when.toUtc().toIso8601String().substring(0, 19)}Z';
    for (var go = 0; go < 3; go++) {
      try {
        final r = await http
            .post(
              Uri.parse('$host/route/${at(pts.first)}:${at(pts.last)}?at=$t'),
              headers: {...ua, 'Content-Type': 'application/json'},
              body: jsonEncode({
                'supportingPoints': [
                  for (final p in pts) {'latitude': p[0], 'longitude': p[1]},
                ],
              }),
            )
            .timeout(const Duration(seconds: 12));
        if (r.statusCode == 200) {
          final sum = (((jsonDecode(r.body) as Map)['routes'] as List).first
              as Map)['summary'] as Map;
          return (sum['travelTimeInSeconds'] as num).toDouble();
        }
        if (r.statusCode != 429) {
          DLog.w('traffic', 'forecast ${r.statusCode}');
          return null;
        }
      } catch (e) {
        DLog.w('traffic', 'forecast ${e.runtimeType}');
      }
      await Future<void>.delayed(Duration(milliseconds: 1300 * (go + 1)));
    }
    return null;
  }

  /// The fastest way now through [points], the first being the car: its line
  /// and the seconds it takes.
  Future<({List<List<double>> line, double seconds})?> find(
      List<(double, double)> points,
      {double? heading, List<String> avoid = const []}) async {
    if (!ready || points.length < 2 || points.length > 12) return null;
    final at = [
      for (final (lat, lon) in points)
        '${lat.toStringAsFixed(6)},${lon.toStringAsFixed(6)}',
    ].join(':');
    final ask = [
      if (heading != null) 'heading=${heading.round() % 360}',
      for (final a in avoid) 'avoid=$a',
    ].join('&');
    try {
      final r = await http
          .get(Uri.parse('$host/find/$at?$ask'), headers: ua)
          .timeout(const Duration(seconds: 12));
      if (_refused(r.statusCode, 'find')) return null;
      final body = r.body;
      return await Isolate.run(() => readWay(body));
    } catch (e) {
      DLog.w('traffic', 'live find ${e.runtimeType}');
      return null;
    }
  }

  static ({List<List<double>> line, double seconds})? readWay(String body) {
    final all = (jsonDecode(body) as Map)['routes'] as List?;
    if (all == null || all.isEmpty) return null;
    final r = all.first as Map;
    final line = <List<double>>[];
    for (final l in r['legs'] as List) {
      for (final p in (l as Map)['points'] as List) {
        final q = [
          ((p as Map)['latitude'] as num).toDouble(),
          (p['longitude'] as num).toDouble(),
        ];
        if (line.isEmpty || line.last[0] != q[0] || line.last[1] != q[1]) {
          line.add(q);
        }
      }
    }
    if (line.length < 2) return null;
    return (
      line: line,
      seconds: ((r['summary'] as Map)['travelTimeInSeconds'] as num).toDouble(),
    );
  }

  static Future<RouteTraffic?> _readOff(
          String body, List<List<double>> line, double seconds, double from) =>
      Isolate.run(() => readRoute(body, RouteTrack(line), seconds, from: from));

  static RouteTraffic? readRoute(String body, RouteTrack track, double seconds,
      {double from = 0}) {
    final r = ((jsonDecode(body) as Map)['routes'] as List).first as Map;
    final sum = r['summary'] as Map;
    final meters = (sum['lengthInMeters'] as num).toDouble();
    final left = track.length - from;
    // Another road than ours says nothing about ours.
    if ((meters - left).abs() > 150 + left * 0.08) return null;
    final pts = [
      for (final l in r['legs'] as List)
        for (final p in (l as Map)['points'] as List)
          [
            ((p as Map)['latitude'] as num).toDouble(),
            (p['longitude'] as num).toDouble(),
          ],
    ];
    if (pts.length < 2) return null;
    final theirs = RouteTrack(pts);
    final grid = RouteGrid(track);
    double metre(int i) {
      final p = pts[i.clamp(0, pts.length - 1)];
      final guess = from + theirs.cumAt(i) / theirs.length * left;
      final s = grid.at(p[0], p[1], 40);
      return s != null && (s - guess).abs() < 300 + left * 0.03 ? s : guess;
    }

    final jams = <(double, double, int)>[];
    final events = <(double, RoadEvent)>[];
    for (final s in r['sections'] as List? ?? const []) {
      if (s is! Map || s['sectionType'] != 'TRAFFIC') continue;
      final i = (s['startPointIndex'] as num).toInt();
      final a = metre(i), b = metre((s['endPointIndex'] as num).toInt());
      final causes = (s['tec'] as Map?)?['causes'] as List? ?? const [];
      final kind = causes.any((c) => c is Map && c['mainCauseCode'] == 2)
          ? RoadEventKind.accident
          : switch (s['simpleCategory']) {
              'ROAD_CLOSURE' => RoadEventKind.closed,
              'ROAD_WORK' => RoadEventKind.works,
              _ => null,
            };
      if (kind != null) {
        final p = pts[i.clamp(0, pts.length - 1)];
        events.add((a, RoadEvent(kind, p[0], p[1], '', '', null, live: true)));
      }
      final late = (s['delayInSeconds'] as num? ?? 0).toInt();
      if (b - a < 40 || late <= 0) continue;
      final speed = (s['effectiveSpeedInKmh'] as num? ?? 99).toInt();
      final size = (s['magnitudeOfDelay'] as num? ?? 1).toInt();
      jams.add((a, b, math.max(size.clamp(1, 3), speed < 8 ? 2 : 1)));
    }
    jams.sort((a, b) => a.$1.compareTo(b.$1));
    events.sort((a, b) => a.$1.compareTo(b.$1));
    final now = (sum['travelTimeInSeconds'] as num).toDouble();
    return RouteTraffic(
      jams,
      events,
      ((sum['trafficDelayInSeconds'] as num? ?? 0) / 60).round(),
      pace: (now / seconds).clamp(0.5, 6.0),
    );
  }
}
