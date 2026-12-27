/// Live traffic from road authorities that publish it without a key: state
/// roads and several cities of France, motorways of Germany.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../core/dlog.dart';
import '../core/geo_math.dart';
import '../route/route_track.dart';
import 'live_traffic.dart';

/// Free, slow, jammed, standing still.
class RoadFlow {
  const RoadFlow(this.line, this.level, {this.fine = false, this.delay = 0});

  /// lat, lon pairs in the driving direction.
  final List<double> line;
  final int level;

  /// A city street, shown only from close up.
  final bool fine;

  /// Minutes lost, when the source says so.
  final int delay;
}

enum RoadEventKind { accident, jam, closed, hazard, works }

class RoadEvent {
  const RoadEvent(
      this.kind, this.lat, this.lon, this.road, this.text, this.until,
      {this.live = false});
  final RoadEventKind kind;
  final double lat, lon;
  final String road, text;
  final DateTime? until;

  /// From the worldwide service, not from a road office.
  final bool live;
}

class _City {
  const _City(this.id, this.s, this.w, this.n, this.e, this.url);
  final String id, url;
  final double s, w, n, e;

  bool meets(double s2, double w2, double n2, double e2) =>
      s2 < n && n2 > s && w2 < e && e2 > w;
}

class RouteTraffic {
  const RouteTraffic(this.jams, this.events, this.minutes, {this.pace});

  /// From and to in metres of the route, with the level.
  final List<(double, double, int)> jams;
  final List<(double, RoadEvent)> events;
  final int minutes;

  /// Time needed now against the plan without traffic, when known.
  final double? pace;

  static const none = RouteTraffic([], [], 0);
}

/// Trouble ahead of the car.
class RoadAhead {
  const RoadAhead(this.kind, this.distance, this.length, this.minutes, this.id);
  final RoadEventKind kind;

  /// Metres until it starts, zero inside of a jam.
  final double distance;

  /// What is left of a jam in metres, zero for a single spot.
  final double length;
  final int minutes;
  final String id;
}

/// The nearest thing worth a card [s] metres into the route.
RoadAhead? roadAhead(RouteTraffic t, double s, double speed) {
  final reach = speed > 22 ? 5000.0 : 2500.0;
  RoadAhead? best;
  void offer(RoadAhead r) {
    if (r.distance > (r.kind == RoadEventKind.works ? 1200 : reach)) return;
    if (best == null || r.distance < best!.distance) best = r;
  }

  for (final (at, e) in t.events) {
    if (at < s - 20) continue;
    offer(RoadAhead(e.kind, math.max(0, at - s), 0, 0,
        '${e.kind.name}${e.lat.toStringAsFixed(3)}${e.lon.toStringAsFixed(3)}'));
  }
  for (final (a, b, level) in t.jams) {
    if (level < 2 || b - a < 350 || b < s + 100) continue;
    final from = math.max(a, s), now = level > 2 ? 12 : 26;
    offer(RoadAhead(
        RoadEventKind.jam,
        math.max(0, a - s),
        b - from,
        ((b - from) / 1000 * 60 * (1 / now - 1 / 80)).round(),
        'jam${(b / 1500).round()}'));
  }
  return best;
}

class Traffic {
  Traffic._();
  static final Traffic I = Traffic._();

  static const _fresh = Duration(minutes: 4);
  static const _ua = {'User-Agent': 'nav/1.0'};
  static const _france = _City('fr', 41.3, -5.2, 51.1, 9.6, '');
  static const _germany = _City('de', 47.2, 5.8, 55.1, 15.1, '');

  static const _cities = [
    _City('bordeaux', 44.72, -0.80, 45.0, -0.42,
        'https://opendata.bordeaux-metropole.fr/api/explore/v2.1/catalog/datasets/ci_trafi_l/exports/geojson?select=etat,geo_shape'),
    _City('rennes', 47.95, -1.90, 48.25, -1.45,
        'https://data.rennesmetropole.fr/api/explore/v2.1/catalog/datasets/etat-du-trafic-en-temps-reel/exports/geojson?select=trafficstatus,geo_shape'),
    _City('nantes', 47.10, -1.75, 47.35, -1.40,
        'https://data.nantesmetropole.fr/api/explore/v2.1/catalog/datasets/244400404_fluidite-axes-routiers-nantes-metropole/exports/geojson?select=couleur_tp,geo_shape'),
    _City('strasbourg', 48.48, 7.60, 48.68, 7.85,
        'https://data.strasbourg.eu/api/explore/v2.1/catalog/datasets/sirac_flux_trafic/exports/geojson?select=etat,name,geo_shape'),
  ];

  static const _bison =
      'https://tipi.bison-fute.gouv.fr/bison-fute-ouvert/publicationsDIR';

  final Map<String, (DateTime, Object)> _have = {};
  final Map<String, Future<Object?>> _running = {};
  Future<Map<String, List<double>>>? _shapes;

  static bool covers(double lat, double lon) =>
      _france.meets(lat, lon, lat, lon) || _germany.meets(lat, lon, lat, lon);

  /// Keeps the last answer when a source is silent, but not for long.
  Future<T?> _get<T extends Object>(
      String id, String url, FutureOr<T> Function(String body) read) async {
    final h = _have[id];
    if (h != null && DateTime.now().difference(h.$1) < _fresh) return h.$2 as T;
    final got = await (_running[id] ??= () async {
      try {
        final r = await http
            .get(Uri.parse(url), headers: _ua)
            .timeout(const Duration(seconds: 15));
        if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
        final v = await read(utf8.decode(r.bodyBytes, allowMalformed: true));
        if (_have.length > 60) _have.clear();
        _have[id] = (DateTime.now(), v);
        return v;
      } catch (e) {
        DLog.w('traffic', '$id $e');
        return null;
      } finally {
        unawaited(_running.remove(id));
      }
    }());
    if (got != null) return got as T;
    return h != null && DateTime.now().difference(h.$1).inMinutes < 15
        ? h.$2 as T
        : null;
  }

  static Map<String, List<double>> readShapes(String body) => {
        for (final e in (jsonDecode(body) as Map).entries)
          e.key as String: unpack(e.value as String),
      };

  /// Google polyline with five decimals.
  static List<double> unpack(String s) {
    final out = <double>[];
    var i = 0, a = 0, o = 0;
    int next() {
      var v = 0, sh = 0, c = 0;
      do {
        c = s.codeUnitAt(i++) - 63;
        v |= (c & 31) << sh;
        sh += 5;
      } while (c >= 32);
      return v.isOdd ? ~(v >> 1) : v >> 1;
    }

    while (i < s.length) {
      a += next();
      o += next();
      out
        ..add(a / 1e5)
        ..add(o / 1e5);
    }
    return out;
  }

  static final _site = RegExp(r'<siteMeasurements>.*?</siteMeasurements>', dotAll: true);
  static final _siteId = RegExp(r'MeasurementSiteRecord" id="([^"]+)"');
  static final _speed = RegExp(r'<speed>([\d.]+)</speed>');
  static final _rate = RegExp(r'<vehicleFlowRate>(\d+)<');

  static List<RoadFlow> readStations(
      String xml, Map<String, List<double>> shapes) {
    final out = <RoadFlow>[];
    for (final m in _site.allMatches(xml)) {
      final b = m[0]!;
      final line = shapes[_siteId.firstMatch(b)?[1]];
      if (line == null) continue;
      final v = double.tryParse(_speed.firstMatch(b)?[1] ?? '');
      final q = int.tryParse(_rate.firstMatch(b)?[1] ?? '') ?? 0;
      // An empty road and a broken sensor both answer with nothing.
      if (v == null || v < 3 || q == 0) continue;
      out.add(RoadFlow(line, v < 25 ? 3 : v < 45 ? 2 : v < 62 ? 1 : 0));
    }
    return out;
  }

  static List<RoadFlow> readCity(String body, String id) {
    final out = <RoadFlow>[];
    for (final f in (jsonDecode(body) as Map)['features'] as List) {
      final p = f['properties'] as Map, g = f['geometry'];
      final level = switch ((p['etat'], p['trafficstatus'], p['couleur_tp'])) {
        ('FLUIDE', _, _) || (_, 'freeFlow', _) || (_, _, '3') => 0,
        ('DENSE', _, _) || (_, 'heavy', _) || (_, _, '4') => 1,
        ('EMBOUTEILLE', _, _) || (_, 'congested', _) || (_, _, '5') => 2,
        (_, _, '6') => 3,
        (final num e, _, _) when e >= 1 && e <= 3 => e.toInt() - 1,
        _ => null,
      };
      if (level == null || g is! Map) continue;
      if ('${p['name'] ?? ''}'.toLowerCase().startsWith('cycl')) continue;
      final c = g['coordinates'] as List;
      for (final l in g['type'] == 'LineString' ? [c] : c) {
        out.add(RoadFlow(_flat(l as List), level, fine: true));
      }
    }
    return out;
  }

  static List<double> _flat(List<dynamic> l) => [
        for (final q in l) ...[
          ((q as List)[1] as num).toDouble(),
          (q[0] as num).toDouble(),
        ],
      ];

  static final _record =
      RegExp(r'<ns2:situationRecord .*?</ns2:situationRecord>', dotAll: true);

  static List<RoadEvent> readFrance(String xml, DateTime now) {
    final out = <RoadEvent>[];
    String? one(String b, String re) => RegExp(re, dotAll: true).firstMatch(b)?[1];
    for (final m in _record.allMatches(xml)) {
      final b = m[0]!;
      final kind = switch (one(b, r'xsi:type="ns2:(\w+)"')) {
        'Accident' => RoadEventKind.accident,
        'AbnormalTraffic' => RoadEventKind.jam,
        'VehicleObstruction' ||
        'GeneralObstruction' ||
        'EnvironmentalObstruction' ||
        'AnimalPresenceObstruction' ||
        'InfrastructureDamageObstruction' ||
        'WeatherRelatedRoadConditions' =>
          RoadEventKind.hazard,
        'MaintenanceWorks' || 'ConstructionWorks' => RoadEventKind.works,
        'RoadOrCarriagewayOrLaneManagement'
            when RegExp('>(roadClosed|carriagewayClosures|closedPermanentlyForTheWinter)<')
                .hasMatch(b) =>
          RoadEventKind.closed,
        _ => null,
      };
      if (kind == null) continue;
      final from = DateTime.tryParse(one(b, r'overallStartTime>([^<]+)<') ?? '');
      final to = DateTime.tryParse(one(b, r'overallEndTime>([^<]+)<') ?? '');
      if (from != null && from.isAfter(now)) continue;
      if (to != null && to.isBefore(now)) continue;
      final lat = double.tryParse(one(b, r'latitude>([-\d.]+)<') ?? '');
      final lon = double.tryParse(one(b, r'longitude>([-\d.]+)<') ?? '');
      if (lat == null || lon == null) continue;
      final notes = <String>[];
      for (final c in RegExp(
              r'<ns2:generalPublicComment>.*?</ns2:generalPublicComment>',
              dotAll: true)
          .allMatches(b)) {
        if (!c[0]!.contains('>description<')) continue;
        final t = one(c[0]!, r'<ns2:value[^>]*>([^<]+)<')?.trim();
        if (t != null) notes.add(tidy(_plain(t)));
      }
      final way = RegExp(r'<ns2:value lang="fr">(De [^<]+ vers [^<]+)<').firstMatch(b);
      if (way != null) notes.add(_plain(way[1]!));
      final road = RegExp(r'<ns2:value[^>]*>([ADNRM]\s?\d{1,4}[A-Z]?)<').firstMatch(b);
      out.add(RoadEvent(kind, lat, lon, road?[1] ?? '', notes.where((n) => n.isNotEmpty).toSet().join('. '), to));
    }
    return out;
  }

  static final _office = RegExp(
      r'^(.*\b[A-Z]{1,3}-\d{2,4}\b.*|.*annule et re.*|la mesure est .*|sur 0 m.*)$',
      caseSensitive: false);

  /// Leaves out the lines the road office writes for itself.
  static String tidy(String s) => [
        for (final l in s.split('\n'))
          if (l.trim().isNotEmpty && !_office.hasMatch(l.trim()))
            l.trim().replaceAll(RegExp(r'\s+'), ' '),
      ].join('. ');

  static String _plain(String s) => s
      .replaceAll('&apos;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');

  static (List<RoadFlow>, List<RoadEvent>) readGermany(
      String body, String road, bool closures) {
    final flows = <RoadFlow>[], events = <RoadEvent>[];
    final list = (jsonDecode(body) as Map)[closures ? 'closure' : 'warning'];
    for (final w in list as List? ?? const []) {
      if (w is! Map || w['future'] == true) continue;
      final g = w['geometry'], c = w['coordinate'];
      final lat = double.tryParse('${c?['lat']}'), lon = double.tryParse('${c?['long']}');
      if (lat == null || lon == null) continue;
      final delay = int.tryParse('${w['delayTimeValue'] ?? ''}') ?? 0;
      final kind = w['abnormalTrafficType'];
      final level = kind == null
          ? 0
          : kind == 'SLOW_TRAFFIC'
              ? 1
              : kind == 'STATIONARY_TRAFFIC'
                  ? 3
                  : 2;
      if (!closures && level > 0 && g is Map && g['type'] == 'LineString') {
        flows.add(RoadFlow(_flat(g['coordinates'] as List), level, delay: delay));
        continue;
      }
      final blocked = '${w['isBlocked']}' == 'true';
      if (closures && !blocked) continue;
      final text = [
        '${w['title'] ?? ''}'.split('|').last.trim(),
        '${w['subtitle'] ?? ''}'.trim(),
      ].where((s) => s.isNotEmpty).join('. ');
      events.add(RoadEvent(
          blocked ? RoadEventKind.closed : RoadEventKind.hazard,
          lat, lon, road, text, null));
    }
    return (flows, events);
  }

  Future<List<RoadFlow>> _stations() async {
    final shapes = await (_shapes ??= rootBundle
        .loadString('assets/traffic/fr.json')
        .then((s) => _shapesOff(s)));
    return await _get('fr', '$_bison/QTV-DIR/qtvDir.xml',
            (b) => _stationsOff(b, shapes)) ??
        const [];
  }

  // Static, so that nothing but the text travels to the isolate.
  static Future<Map<String, List<double>>> _shapesOff(String s) =>
      Isolate.run(() => readShapes(s));
  static Future<List<RoadFlow>> _stationsOff(
          String b, Map<String, List<double>> shapes) =>
      Isolate.run(() => readStations(b, shapes));
  static Future<List<RoadFlow>> _cityOff(String b, String id) =>
      Isolate.run(() => readCity(b, id));
  static Future<List<RoadEvent>> _franceOff(String b) {
    final now = DateTime.now();
    return Isolate.run(() => readFrance(b, now));
  }

  static Future<(List<RoadFlow>, List<RoadEvent>)> _germanyOff(
          String b, String road, bool c) =>
      Isolate.run(() => readGermany(b, road, c));

  static final _autobahn = RegExp(r'^A\s?(\d{1,3})$');

  /// Everything known inside the box. [roads] are the road numbers in sight.
  Future<(List<RoadFlow>, List<RoadEvent>)> inside(
      double s, double w, double n, double e, Iterable<String> roads,
      {bool city = true}) async {
    final flows = <RoadFlow>[], events = <RoadEvent>[];
    final german = _germany.meets(s, w, n, e)
        ? {
            for (final r in roads)
              if (_autobahn.firstMatch(r.trim()) case final m?) 'A${m[1]}',
          }.take(10)
        : const <String>[];
    await Future.wait([
      if (_france.meets(s, w, n, e)) ...[
        _stations().then(flows.addAll),
        for (final p in const ['RRN', 'DIRIF'])
          _get('ev$p', '$_bison/Evenementiel-DIR/grt/$p/content.xml', _franceOff)
              .then((l) => events.addAll(l ?? const [])),
      ],
      if (city)
        for (final c in _cities)
          if (c.meets(s, w, n, e))
            _get(c.id, c.url, (b) => _cityOff(b, c.id))
                .then((l) => flows.addAll(l ?? const [])),
      for (final r in german)
        for (final (what, closed) in const [('warning', false), ('closure', true)])
          _get('$r$what', 'https://verkehr.autobahn.de/o/autobahn/$r/services/$what',
              (b) => _germanyOff(b, r, closed)).then((v) {
            if (v == null) return;
            flows.addAll(v.$1);
            events.addAll(v.$2);
          }),
    ]);
    return (flows, events);
  }

  /// What waits on the [track] from [s] on.
  Future<RouteTraffic> along(RouteTrack track, Iterable<String> roads,
      {double from = 0, double seconds = 0}) async {
    final live = await LiveTraffic.I.along(track, seconds, from: from);
    if (live != null) return live;
    final l = track.line;
    if (l.length < 2) return RouteTraffic.none;
    var s = 90.0, n = -90.0, w = 180.0, e = -180.0;
    for (final p in l) {
      s = math.min(s, p[0]);
      n = math.max(n, p[0]);
      w = math.min(w, p[1]);
      e = math.max(e, p[1]);
    }
    if (!_france.meets(s, w, n, e) && !_germany.meets(s, w, n, e)) {
      return RouteTraffic.none;
    }
    const pad = 0.003;
    final (flows, events) =
        await inside(s - pad, w - pad, n + pad, e + pad, roads);
    return _matchOff(track, flows, events, (s - pad, w - pad, n + pad, e + pad));
  }

  static Future<RouteTraffic> _matchOff(
      RouteTrack t, List<RoadFlow> f, List<RoadEvent> e,
      (double, double, double, double) box) {
    final (s, w, n, o) = box;
    final flows = [
      for (final x in f)
        if (x.level > 0 &&
            x.line[0] > s && x.line[0] < n && x.line[1] > w && x.line[1] < o)
          x,
    ];
    final events = [
      for (final x in e)
        if (x.lat > s && x.lat < n && x.lon > w && x.lon < o) x,
    ];
    if (flows.isEmpty && events.isEmpty) return Future.value(RouteTraffic.none);
    final line = t.line;
    return Isolate.run(() => match(RouteTrack(line), flows, events));
  }

  static RouteTraffic match(
      RouteTrack track, List<RoadFlow> flows, List<RoadEvent> events) {
    final grid = RouteGrid(track);
    final jams = <(double, double, int)>[];
    var lost = 0.0;
    for (final f in flows) {
      final n = f.line.length ~/ 2;
      final near = <double>[];
      var seen = 0;
      final every = math.max(1, n ~/ 24);
      for (var i = 0; i < n; i += every) {
        seen++;
        final s = grid.at(f.line[i * 2], f.line[i * 2 + 1], 28);
        if (s != null) near.add(s);
      }
      if (near.length < 2 || near.length < seen * 0.6) continue;
      final a = near.first, b = near.last;
      // City sources do not promise the drawing order of their lines.
      if (!f.fine && b < a) continue;
      final lo = math.min(a, b), hi = math.max(a, b);
      final len = track.length <= 0 ? 0.0 : hi - lo;
      if (len < 60 || len > 40000) continue;
      jams.add((lo, hi, f.level));
      final free = f.fine ? 38 : 100, now = [38, f.fine ? 24 : 60, f.fine ? 12 : 32, 12];
      lost += f.delay > 0
          ? f.delay
          : len / 1000 * 60 * (1 / now[f.level] - 1 / free);
    }
    jams.sort((a, b) => a.$1.compareTo(b.$1));
    final merged = <(double, double, int)>[];
    for (final j in jams) {
      final p = merged.lastOrNull;
      if (p != null && p.$3 == j.$3 && j.$1 - p.$2 < 120) {
        merged.last = (p.$1, math.max(p.$2, j.$2), p.$3);
      } else {
        merged.add(j);
      }
    }
    final met = <(double, RoadEvent)>[];
    for (final e in events) {
      if (e.kind == RoadEventKind.jam) continue;
      final s = grid.at(e.lat, e.lon, 45);
      if (s == null) continue;
      if (met.any((m) => m.$2.kind == e.kind && (m.$1 - s).abs() < 300)) continue;
      met.add((s, e));
    }
    met.sort((a, b) => a.$1.compareTo(b.$1));
    return RouteTraffic(merged, met, lost.round());
  }
}

/// Finds the metre of the route next to a point without walking it all.
class RouteGrid {
  RouteGrid(this.track) {
    for (var s = 0.0; s < track.length; s += 25) {
      final p = track.pointAt(s);
      (_cells[_key(p[0], p[1])] ??= []).add((s, p[0], p[1]));
    }
  }

  final RouteTrack track;
  final Map<int, List<(double, double, double)>> _cells = {};
  static const _size = 0.0012;

  static int _key(double lat, double lon, [int dy = 0, int dx = 0]) =>
      ((lat / _size).floor() + dy) * 1000003 + (lon / _size).floor() + dx;

  double? at(double lat, double lon, double reach) {
    double? best;
    var bd = reach;
    for (var y = -1; y <= 1; y++) {
      for (var x = -1; x <= 1; x++) {
        for (final (s, a, b) 
            in _cells[_key(lat, lon, y, x)] ?? const <(double, double, double)>[]) {
          final d = distanceM(lat, lon, a, b);
          if (d < bd) {
            bd = d;
            best = s;
          }
        }
      }
    }
    return best;
  }
}
