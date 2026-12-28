/// Road routing for car, bike and foot on two engines.
///
/// OSRM answers first and brings lanes. Valhalla is the backup, and the only
/// engine that can avoid tolls, motorways and ferries.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../core/app_state.dart';
import '../offline/road_graph.dart';
import 'elevation.dart';
import 'offline_router.dart';
import 'route_choice.dart';
import 'detour.dart';
import 'route_track.dart';

/// One lane before a maneuver.
class Lane {
  const Lane(this.dirs, this.valid);

  /// OSRM indications: left, slight right, straight...
  final List<String> dirs;
  final bool valid;
}

class RouteStep {
  const RouteStep({
    required this.name,
    required this.maneuver,
    required this.meters,
    required this.seconds,
    required this.lat,
    required this.lon,
    this.ref = '',
    this.toward = '',
    this.exit = '',
    this.lanes = const [],
  });
  final String name;

  /// `type|modifier`, with `|n` added for the n-th roundabout exit.
  final String maneuver;
  final double meters, seconds;
  final double lat, lon;

  /// Road number, signposted direction and motorway exit number.
  final String ref, toward, exit;
  final List<Lane> lanes;

  String get key => maneuver;

  /// What to call the road ahead.
  String get road {
    if (toward.isNotEmpty) return toward;
    if (name.isNotEmpty) return name;
    return ref;
  }
}

/// What a car route is offered as.
enum RouteKind { fast, free, freeShort, lessToll, short, flat, other }

class LuxRoute {
  const LuxRoute({
    required this.line,
    required this.meters,
    required this.seconds,
    required this.steps,
    this.hasToll = false,
    this.tollM = 0,
    this.kind = RouteKind.fast,
    this.hasHighway = false,
    this.hasFerry = false,
    this.missedAvoid = false,
    this.offline = false,
  });
  final List<List<double>> line; // [lat, lon]
  final double meters, seconds;
  final List<RouteStep> steps;

  /// Filled by Valhalla only.
  final bool hasToll, hasHighway, hasFerry;

  /// The avoid settings could not be honoured.
  final bool missedAvoid;

  /// Computed on the device.
  final bool offline;

  /// Metres on toll roads.
  final double tollM;
  final RouteKind kind;

  LuxRoute as(RouteKind kind) => _copy(kind: kind);
  LuxRoute lasting(double seconds) => _copy(seconds: seconds);

  /// The first of the variants is the one called fast.
  static List<LuxRoute> fastestFirst(List<LuxRoute> list) {
    final l = [...list]..sort((a, b) => a.seconds.compareTo(b.seconds));
    if (identical(l.first, list.first)) return l;
    return [
      l.first.as(RouteKind.fast),
      for (final r in l.skip(1))
        r.kind == RouteKind.fast ? r.as(RouteKind.other) : r,
    ];
  }

  /// By the steps, whatever the traffic made of [seconds].
  double get planned =>
      steps.isEmpty ? seconds : steps.fold(0.0, (a, s) => a + s.seconds);

  LuxRoute _copy({RouteKind? kind, bool? missedAvoid, double? seconds, bool? offline}) =>
      LuxRoute(
        line: line,
        meters: meters,
        seconds: seconds ?? this.seconds,
        steps: steps,
        hasToll: hasToll,
        tollM: tollM,
        kind: kind ?? this.kind,
        hasHighway: hasHighway,
        hasFerry: hasFerry,
        missedAvoid: missedAvoid ?? this.missedAvoid,
        offline: offline ?? this.offline,
      );
}

/// Roads to stay away from, car only.
class RouteOptions {
  const RouteOptions({
    this.avoidTolls = false,
    this.avoidMotorways = false,
    this.avoidFerries = false,
    this.shorter = false,
    this.flatter = false,
  });
  final bool avoidTolls;
  final bool avoidMotorways;
  final bool avoidFerries;

  /// Weighs the distance, not only the time.
  final bool shorter;

  /// Goes around hills by bike and on foot.
  final bool flatter;

  bool get any =>
      avoidTolls || avoidMotorways || avoidFerries || shorter || flatter;

  RouteOptions but({bool? avoidTolls, bool? shorter}) => RouteOptions(
        avoidTolls: avoidTolls ?? this.avoidTolls,
        avoidMotorways: avoidMotorways,
        avoidFerries: avoidFerries,
        shorter: shorter ?? this.shorter,
      );
}

List<String> _osrmBases(TravelMode mode) => switch (mode) {
      TravelMode.car => const [
          'https://routing.openstreetmap.de/routed-car',
          'https://router.project-osrm.org',
        ],
      TravelMode.bike => const ['https://routing.openstreetmap.de/routed-bike'],
      _ => const ['https://routing.openstreetmap.de/routed-foot'],
    };

const String kValhallaUrl = 'https://valhalla1.openstreetmap.de/route';

String _valhallaCosting(TravelMode mode) => switch (mode) {
      TravelMode.car => 'auto',
      TravelMode.bike => 'bicycle',
      _ => 'pedestrian',
    };

class RouteService {
  RouteService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  final OfflineRouter _device = OfflineRouter();

  /// All variants, fastest first. [heading] is the way the car is moving, so
  /// the new route does not begin with a U-turn. Without internet the route
  /// comes from the downloaded roads.
  Future<List<LuxRoute>> fetchRoutes({
    required TravelMode mode,
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    List<LuxPlace> via = const [],
    RouteOptions options = const RouteOptions(),
    bool alternatives = true,
    double? heading,
  }) async {
    Future<List<LuxRoute>> online() => _fetchOnline(
          mode: mode,
          fromLat: fromLat,
          fromLon: fromLon,
          toLat: toLat,
          toLon: toLon,
          via: via,
          options: options,
          alternatives: alternatives,
          heading: heading,
        );
    final points = [
      (fromLat, fromLon),
      for (final p in via) (p.lat, p.lon),
      (toLat, toLon),
    ];
    final graph = await RoadGraph.I.folderFor(points).catchError((_) => null);
    final plain = await _device.covers(points);
    if (graph == null && !plain) return online();
    Future<List<LuxRoute>> squares() async => [
          await _device.route(
              mode: mode, points: points, options: options, heading: heading),
        ];
    return _withBackup(
      online,
      graph == null
          ? squares
          : () async {
              try {
                return await _onDevice(graph, mode, points, options, alternatives, heading);
              } catch (_) {
                if (!plain) rethrow;
                return squares();
              }
            },
      Duration(seconds: graph == null ? 7 : 4),
    );
  }

  Future<List<LuxRoute>> _onDevice(
      String dir,
      TravelMode mode,
      List<(double, double)> points,
      RouteOptions options,
      bool alternatives,
      double? heading) async {
    Future<List<LuxRoute>> ask(RouteOptions o, bool more) async {
      final request = valhallaRequest(
          mode: mode, points: points, options: o, alternatives: more, heading: heading);
      try {
        return parseValhalla(await _device.graph(dir, request));
      } catch (_) {
        // Not a way without tolls at all: as few as possible then.
        if (!o.avoidTolls) rethrow;
        return parseValhalla(await _device.graph(dir, softTolls(request)));
      }
    }

    final car = mode == TravelMode.car;
    var list = await ask(options, alternatives);
    if (car && alternatives) {
      if (list.any((r) => !isTollFree(r)) && !options.avoidTolls) {
        final free = await ask(options.but(avoidTolls: true), false)
            .catchError((_) => const <LuxRoute>[]);
        list = [...list, ...free];
      }
      list = chooseCarRoutes(list, freeOnly: options.avoidTolls);
    } else {
      list = _sortAndDedup(list);
    }
    return [
      for (final r in list)
        r._copy(
          offline: true,
          missedAvoid: car && options.avoidTolls && !isTollFree(r),
        ),
    ];
  }

  static String softTolls(String request) =>
      request.replaceFirst(',"exclude_tolls":true', '');

  Future<List<LuxRoute>> _fetchOnline({
    required TravelMode mode,
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    required List<LuxPlace> via,
    required RouteOptions options,
    required bool alternatives,
    double? heading,
  }) async {
    Future<List<LuxRoute>> osrm(double? h) => _raceOsrm(
          mode: mode,
          fromLat: fromLat,
          fromLon: fromLon,
          toLat: toLat,
          toLon: toLon,
          via: via,
          alternatives: alternatives,
          heading: h,
        );
    Future<List<LuxRoute>> valhalla(double? h, [RouteOptions? o]) =>
        _fetchValhalla(
          mode: mode,
          fromLat: fromLat,
          fromLon: fromLon,
          toLat: toLat,
          toLon: toLon,
          via: via,
          options: o ?? options,
          alternatives: alternatives,
          heading: h,
        );

    if (mode == TravelMode.car && alternatives) {
      final list = await _carChoice(options, osrm, valhalla);
      if (list.isNotEmpty) return list;
    }
    if (mode == TravelMode.car && options.any) {
      try {
        return [
          for (final r in _sortAndDedup(await valhalla(heading)))
            options.avoidTolls && !isTollFree(r) ? r._copy(missedAvoid: true) : r,
        ];
      } catch (_) {
        return [
          for (final r in _sortAndDedup(await osrm(null)))
            r._copy(missedAvoid: true),
        ];
      }
    }
    return _sortAndDedup(await _withBackup(
      () => osrm(heading),
      () => valhalla(null),
      const Duration(milliseconds: 3500),
    ));
  }

  /// Every variant on one engine, so that times and tolls can be compared.
  /// Empty when it does not answer.
  Future<List<LuxRoute>> _carChoice(
    RouteOptions options,
    Future<List<LuxRoute>> Function(double?) osrm,
    Future<List<LuxRoute>> Function(double?, [RouteOptions?]) valhalla,
  ) async {
    Future<List<LuxRoute>> quiet(Future<List<LuxRoute>> f, int seconds) => f
        .timeout(Duration(seconds: seconds))
        .then<List<LuxRoute>>((r) => r, onError: (_) => const <LuxRoute>[]);
    final free = options.but(avoidTolls: true);
    final asked = [
      if (!options.avoidTolls) quiet(valhalla(null, options), 7),
      quiet(valhalla(null, free), 7),
      quiet(valhalla(null, free.but(shorter: true)), 7),
    ];
    final plain = options.any ? null : quiet(osrm(null), 7);
    final got = await Future.wait(asked);
    if (got.first.isEmpty) return const [];
    final list = chooseCarRoutes([for (final l in got) ...l],
        freeOnly: options.avoidTolls);
    if (list.isEmpty) return const [];
    final twin = plain == null
        ? null
        : (await plain).where((r) => sameRoad(r, list.first)).firstOrNull;
    return [
      if (twin == null)
        list.first._copy(
            missedAvoid: options.avoidTolls && !isTollFree(list.first))
      else
        _dressed(twin, list.first),
      ...list.skip(1),
    ];
  }

  /// The better described [plain] route with the time and tolls of [r].
  static LuxRoute _dressed(LuxRoute plain, LuxRoute r) {
    final k = plain.seconds <= 0 ? 1.0 : r.seconds / plain.seconds;
    return LuxRoute(
      line: plain.line,
      meters: plain.meters,
      seconds: r.seconds,
      steps: [
        for (final s in plain.steps)
          RouteStep(
            name: s.name,
            maneuver: s.maneuver,
            meters: s.meters,
            seconds: s.seconds * k,
            lat: s.lat,
            lon: s.lon,
            ref: s.ref,
            toward: s.toward,
            exit: s.exit,
            lanes: s.lanes,
          ),
      ],
      hasToll: r.hasToll,
      tollM: r.tollM,
      kind: r.kind,
      hasHighway: r.hasHighway,
      hasFerry: r.hasFerry,
    );
  }

  /// True when both run over the same roads.
  static bool sameRoad(LuxRoute a, LuxRoute b) {
    if ((a.meters - b.meters).abs() > math.max(60, b.meters * 0.01)) {
      return false;
    }
    final x = RouteTrack(a.line), y = RouteTrack(b.line);
    const n = 60;
    var off = 0;
    for (var i = 0; i <= n; i++) {
      final s = x.length * i / n;
      final p = x.pointAt(s);
      final at = y.length * i / n, room = 400 + y.length * 0.02;
      final m = y.match(p[0], p[1],
          from: at - room, to: at + room, maxOffset: 30);
      if (m == null) off++;
    }
    return off <= 1;
  }

  /// Seconds each stop adds to the trip. A stop is given by the metre of the
  /// route next to it and its place. Null when there is no answer.
  Future<List<double?>?> detours(TravelMode mode, RouteTrack track, double from,
      List<(double, double, double)> stops) async {
    final span = switch (mode) {
      TravelMode.car => 9000.0,
      TravelMode.bike => 2000.0,
      _ => 700.0,
    };
    final pts = <String>[];
    for (final (s, lat, lon) in stops) {
      final a = track.pointAt(math.max(from, s - span));
      final b = track.pointAt(math.min(track.length, s + span));
      for (final p in [a, [lat, lon], b]) {
        pts.add('${p[1].toStringAsFixed(6)},${p[0].toStringAsFixed(6)}');
      }
    }
    for (final base in _osrmBases(mode)) {
      try {
        final res = await _client
            .get(
              Uri.parse('$base/table/v1/driving/${pts.join(';')}'
                  '?annotations=duration'),
              headers: {'User-Agent': 'nav/1.0'},
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) continue;
        return readDetours(jsonDecode(res.body) as Map, stops.length);
      } catch (_) {}
    }
    return null;
  }

  static List<double?> readDetours(Map body, int count) {
    final d = body['durations'] as List;
    double? at(int a, int b) => ((d[a] as List)[b] as num?)?.toDouble();
    return [
      for (var i = 0; i < count; i++)
        () {
          final there = at(3 * i, 3 * i + 1);
          final on = at(3 * i + 1, 3 * i + 2);
          final plain = at(3 * i, 3 * i + 2);
          return there == null || on == null || plain == null
              ? null
              : math.max(0.0, there + on - plain);
        }(),
    ];
  }

  /// Runs [backup] when [first] fails or is slow; the first answer wins.
  static Future<T> _withBackup<T>(
    Future<T> Function() first,
    Future<T> Function() backup,
    Duration patience,
  ) {
    final done = Completer<T>();
    var started = false, failed = 0;
    late final Timer timer;
    void fail(Object e) {
      if (++failed == 2 && !done.isCompleted) done.completeError(e);
    }

    void ok(T v) {
      timer.cancel();
      if (!done.isCompleted) done.complete(v);
    }

    void second() {
      if (started || done.isCompleted) return;
      started = true;
      backup().then(ok, onError: fail);
    }

    timer = Timer(patience, second);
    first().then(ok, onError: (Object e) {
      timer.cancel();
      fail(e);
      second();
    });
    return done.future;
  }

  /// Adds a way around the hills when there are hills to avoid.
  Future<List<LuxRoute>> withFlat(
      List<LuxRoute> list, TravelMode mode, List<LuxPlace> via) async {
    if (list.isEmpty || list.first.offline) return list;
    try {
      final best = list.first;
      final (climb, flats) = await (
        Elevation.I.of(best.line),
        _fetchValhalla(
          mode: mode,
          fromLat: best.line.first[0],
          fromLon: best.line.first[1],
          toLat: best.line.last[0],
          toLon: best.line.last[1],
          via: via,
          options: const RouteOptions(flatter: true),
          alternatives: false,
        ),
      ).wait.timeout(const Duration(seconds: 5));
      final flat = flats.first;
      if (climb == null || climb.up < 35 || flat.seconds > best.seconds * 1.6) {
        return list;
      }
      final low = await Elevation.I
          .of(flat.line)
          .timeout(const Duration(seconds: 4));
      if (low == null || low.up > climb.up * 0.7) return list;
      return [...list.take(2), flat.as(RouteKind.flat)];
    } catch (_) {
      return list;
    }
  }

  /// The single best route.
  Future<LuxRoute> fetchRoute({
    required TravelMode mode,
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    List<LuxPlace> via = const [],
    RouteOptions options = const RouteOptions(),
    double? heading,
  }) async {
    final all = await fetchRoutes(
      mode: mode,
      fromLat: fromLat,
      fromLon: fromLon,
      toLat: toLat,
      toLon: toLon,
      via: via,
      options: options,
      alternatives: false,
      heading: heading,
    );
    return all.first;
  }

  /// Fastest variant first; drop near-duplicates (same distance ±40 m and
  /// same duration ±90 s are the same road with tiny data differences).
  static List<LuxRoute> _sortAndDedup(List<LuxRoute> routes) {
    final sorted = [...routes]..sort((a, b) => a.seconds.compareTo(b.seconds));
    final out = <LuxRoute>[];
    for (final r in sorted) {
      final dup = out.any(
        (o) =>
            (o.meters - r.meters).abs() < 40 && (o.seconds - r.seconds).abs() < 90,
      );
      if (!dup) out.add(r);
    }
    return out.take(3).toList();
  }

  /// Returns the first future that completes with a VALID answer; failures
  /// are swallowed while at least one attempt is still alive.
  static Future<List<LuxRoute>> _firstValid(
    List<Future<List<LuxRoute>>> futures,
  ) {
    final completer = Completer<List<LuxRoute>>();
    var pending = futures.length;
    for (final f in futures) {
      f.then((r) {
        if (!completer.isCompleted) completer.complete(r);
      }).catchError((Object e) {
        pending--;
        if (pending == 0 && !completer.isCompleted) {
          completer.completeError(e);
        }
      });
    }
    return completer.future;
  }

  Future<List<LuxRoute>> _raceOsrm({
    required TravelMode mode,
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    required List<LuxPlace> via,
    required bool alternatives,
    double? heading,
  }) {
    final attempts = <Future<List<LuxRoute>>>[
      for (final base in _osrmBases(mode))
        _fetchOsrm(
          base: base,
          mode: mode,
          fromLat: fromLat,
          fromLon: fromLon,
          toLat: toLat,
          toLon: toLon,
          via: via,
          alternatives: alternatives,
          heading: heading,
        ),
    ];
    return _firstValid(attempts);
  }

  Future<List<LuxRoute>> _fetchOsrm({
    required String base,
    required TravelMode mode,
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    required List<LuxPlace> via,
    required bool alternatives,
    double? heading,
  }) async {
    final coords = [
      '$fromLon,$fromLat',
      for (final p in via) '${p.lon},${p.lat}',
      '$toLon,$toLat',
    ].join(';');
    final bearings = heading == null
        ? ''
        : '&bearings=${heading.round() % 360},60${';' * (via.length + 1)}';
    final url = '$base/route/v1/driving/$coords'
        '?overview=full&geometries=geojson&steps=true$bearings'
        '${alternatives && via.isEmpty ? '&alternatives=3' : ''}';
    final res = await _client
        .get(Uri.parse(url), headers: {'User-Agent': 'nav/1.0'})
        .timeout(const Duration(seconds: 9));
    if (res.statusCode != 200) {
      // No road in that direction: ask again without it.
      if (heading != null && res.statusCode == 400) {
        return _fetchOsrm(
          base: base,
          mode: mode,
          fromLat: fromLat,
          fromLon: fromLon,
          toLat: toLat,
          toLon: toLon,
          via: via,
          alternatives: alternatives,
        );
      }
      throw Exception('OSRM HTTP ${res.statusCode}');
    }
    return parseOsrm(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  /// A route with its turns over the very roads of [way].
  Future<LuxRoute?> retrace(
      List<List<double>> way, List<(double, double)> stops) async {
    final track = RouteTrack(way);
    for (final (i, base) in _osrmBases(TravelMode.car).indexed) {
      final ask = Detour.retrace(track, stops, gap: i == 0 ? 1500 : 800);
      if (ask == null) return null;
      try {
        final res = await _client
            .get(Uri.parse('$base/route/v1/driving/$ask'),
                headers: {'User-Agent': 'nav/1.0'})
            .timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) continue;
        final r = parseOsrm(
                jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>)
            .first;
        final t = RouteTrack(r.line);
        if ((t.length - track.length).abs() <= 200 + track.length * 0.04 &&
            Detour.strays(track, t) <= 6) {
          return r;
        }
      } catch (_) {}
    }
    return null;
  }

  static List<LuxRoute> parseOsrm(Map<String, dynamic> body) {
    final code = body['code'] as String?;
    if (code != 'Ok') {
      throw Exception('OSRM code $code');
    }
    final routes = body['routes'] as List;
    if (routes.isEmpty) throw Exception('OSRM empty routes');

    final out = <LuxRoute>[];
    for (final rRaw in routes) {
      final r0 = rRaw as Map<String, dynamic>;
      final coords = (((r0['geometry'] as Map)['coordinates']) as List)
          .map<List<double>>(
            // OSRM speaks [lon, lat]; the app works with [lat, lon].
            (c) => [(c[1] as num).toDouble(), (c[0] as num).toDouble()],
          )
          .toList();
      if (coords.length < 2) continue;
      final steps = <RouteStep>[];
      final legs = r0['legs'] as List;
      for (final leg in legs) {
        for (final s in (leg as Map)['steps'] as List) {
          final step = s as Map<String, dynamic>;
          final man = (step['maneuver'] ?? {}) as Map<String, dynamic>;
          final loc = (man['location'] ?? [0, 0]) as List;
          steps.add(
            RouteStep(
              name: (step['name'] ?? '') as String,
              ref: _first(step['ref']),
              toward: _sign(step['destinations']),
              exit: _first(step['exits']),
              lanes: _lanes(step['intersections']),
              maneuver: _osrmKey(man),
              meters: (step['distance'] as num).toDouble(),
              seconds: (step['duration'] as num).toDouble(),
              lat: (loc[1] as num).toDouble(),
              lon: (loc[0] as num).toDouble(),
            ),
          );
        }
      }
      out.add(
        LuxRoute(
          line: coords,
          meters: (r0['distance'] as num).toDouble(),
          seconds: (r0['duration'] as num).toDouble(),
          steps: steps,
        ),
      );
    }
    if (out.isEmpty) throw Exception('OSRM no usable geometry');
    return out;
  }

  static String _osrmKey(Map<String, dynamic> man) {
    final type = '${man['type'] ?? 'continue'}';
    final mod = '${man['modifier'] ?? ''}';
    final exit = man['exit'];
    if ((type == 'roundabout' || type == 'rotary') && exit is num) {
      return '$type|$mod|${exit.toInt()}';
    }
    return '$type|$mod';
  }

  static String _first(Object? v) =>
      v is String ? v.split(RegExp('[;,]')).first.trim() : '';

  /// `A 630: Paris, Bordeaux` becomes `A 630, Paris`.
  static String _sign(Object? v) {
    if (v is! String || v.isEmpty) return '';
    final p = v.split(':');
    if (p.length < 2) return v.split(',').take(2).map((e) => e.trim()).join(', ');
    return '${p[0].split(',').first.trim()}, ${p[1].split(',').first.trim()}';
  }

  static List<Lane> _lanes(Object? intersections) {
    if (intersections is! List || intersections.isEmpty) return const [];
    final raw = (intersections.first as Map)['lanes'];
    if (raw is! List) return const [];
    return [
      for (final l in raw)
        if (l is Map)
          Lane(
            [for (final d in (l['indications'] as List? ?? const [])) '$d'],
            l['valid'] == true,
          ),
    ];
  }

  Future<List<LuxRoute>> _fetchValhalla({
    required TravelMode mode,
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    required List<LuxPlace> via,
    required RouteOptions options,
    required bool alternatives,
    double? heading,
  }) async {
    final payload = valhallaRequest(
      mode: mode,
      points: [
        (fromLat, fromLon),
        for (final p in via) (p.lat, p.lon),
        (toLat, toLon),
      ],
      options: options,
      alternatives: alternatives,
      heading: heading,
    );
    var res = await _client
        .post(
          Uri.parse(kValhallaUrl),
          headers: {
            'Content-Type': 'application/json',
            'User-Agent': 'nav/1.0',
          },
          body: payload,
        )
        .timeout(const Duration(seconds: 12));
    // Not a way without tolls at all: as few as possible then.
    if (res.statusCode == 400 && options.avoidTolls) {
      res = await _client
          .post(
            Uri.parse(kValhallaUrl),
            headers: {
              'Content-Type': 'application/json',
              'User-Agent': 'nav/1.0',
            },
            body: softTolls(payload),
          )
          .timeout(const Duration(seconds: 12));
    }
    if (res.statusCode != 200) {
      throw Exception('Valhalla HTTP ${res.statusCode}');
    }
    return parseValhalla(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  static String valhallaRequest({
    required TravelMode mode,
    required List<(double, double)> points,
    required RouteOptions options,
    required bool alternatives,
    double? heading,
  }) {
    final costingOptions = <String, dynamic>{};
    if (mode == TravelMode.car) {
      costingOptions['auto'] = {
        if (options.avoidTolls) ...{'use_tolls': 0, 'exclude_tolls': true},
        if (options.shorter) 'use_distance': 0.6,
        if (options.avoidMotorways) 'use_highways': 0.3,
        if (options.avoidFerries) 'use_ferries': 0,
      };
    }
    return jsonEncode({
      'locations': [
        for (final (i, p) in points.indexed)
          {
            'lat': p.$1,
            'lon': p.$2,
            'type': 'break',
            if (i == 0 && heading != null) 'heading': heading.round() % 360,
          },
      ],
      'costing': _valhallaCosting(mode),
      if (options.flatter && mode != TravelMode.car)
        'costing_options': {
          _valhallaCosting(mode): {'use_hills': 0},
        }
      else if (costingOptions.isNotEmpty) 'costing_options': costingOptions,
      'directions_type': 'detailed',
      'turn_lanes': true,
      'alternates': alternatives && points.length == 2 ? 2 : 0,
    });
  }

  static List<LuxRoute> parseValhalla(Map<String, dynamic> body) {
    if (body['trip'] == null) {
      throw Exception('Valhalla error ${body['error_code'] ?? ''}');
    }
    final trips = <Map<String, dynamic>>[
      body['trip'] as Map<String, dynamic>,
      for (final aRaw in (body['alternates'] as List? ?? const []))
        if ((aRaw as Map<String, dynamic>)['trip'] is Map<String, dynamic>)
          (aRaw['trip'] as Map<String, dynamic>),
    ];
    final out = <LuxRoute>[];
    for (final trip in trips) {
      final r = _parseValhallaTrip(trip);
      if (r != null) out.add(r);
    }
    if (out.isEmpty) throw Exception('Valhalla empty trip');
    return out;
  }

  static LuxRoute? _parseValhallaTrip(Map<String, dynamic> trip) {
    final legs = trip['legs'] as List?;
    if (legs == null || legs.isEmpty) return null;

    // 1) Reassemble the full geometry from per-leg polyline6 shapes.
    final line = <List<double>>[];
    for (final legRaw in legs) {
      final leg = legRaw as Map<String, dynamic>;
      final shape = decodePolyline6(leg['shape'] as String);
      if (line.isNotEmpty && shape.isNotEmpty) line.removeLast();
      line.addAll(shape);
    }
    if (line.length < 2) return null;

    // 2) Flatten maneuvers into the app's step model.
    final steps = <RouteStep>[];
    var tollM = 0.0;
    for (final legRaw in legs) {
      final leg = legRaw as Map<String, dynamic>;
      final shape = decodePolyline6(leg['shape'] as String);
      for (final mRaw in (leg['maneuvers'] as List)) {
        final m = mRaw as Map<String, dynamic>;
        final idx = (m['begin_shape_index'] as num?)?.toInt() ?? 0;
        final lat = idx < shape.length ? shape[idx][0] : line.first[0];
        final lon = idx < shape.length ? shape[idx][1] : line.first[1];
        if (m['toll'] == true) {
          tollM += ((m['length'] as num?)?.toDouble() ?? 0) * 1000;
        }
        final all = (m['street_names'] as List?)?.cast<String>() ?? const [];
        final refs = all.where(_isRef).toList();
        final names = all.where((n) => !_isRef(n)).toList();
        steps.add(
          RouteStep(
            name: names.isNotEmpty ? names.first : '',
            ref: refs.isNotEmpty ? refs.first : '',
            maneuver: _valhallaKey(m),
            toward: _valhallaSign(m, 'exit_toward_elements'),
            exit: _valhallaSign(m, 'exit_number_elements'),
            lanes: _valhallaLanes(m['lanes']),
            meters: ((m['length'] as num?)?.toDouble() ?? 0) * 1000,
            seconds: ((m['time'] as num?)?.toDouble() ?? 0),
            lat: lat,
            lon: lon,
          ),
        );
      }
    }
    final summary = (trip['summary'] ?? {}) as Map<String, dynamic>;
    final meters = ((summary['length'] as num?)?.toDouble() ?? 0) * 1000;
    var seconds = 0.0;
    for (final s in steps) {
      seconds += s.seconds;
    }
    if (meters <= 0) {
      // Very short routes can produce an empty summary — measure the line.
      var acc = 0.0;
      for (var i = 1; i < line.length; i++) {
        final dLat = (line[i][0] - line[i - 1][0]) * 111320;
        final dLon = (line[i][1] - line[i - 1][1]) *
            111320 *
            math.cos(line[i][0] * math.pi / 180);
        acc += math.sqrt(dLat * dLat + dLon * dLon);
      }
      return LuxRoute(
        line: line,
        meters: acc,
        seconds: seconds <= 0 ? acc / 12.5 : seconds,
        steps: steps,
        hasToll: summary['has_toll'] == true,
        hasHighway: summary['has_highway'] == true,
        hasFerry: summary['has_ferry'] == true,
      );
    }
    return LuxRoute(
      line: line,
      meters: meters,
      seconds: seconds <= 0
          ? (summary['time'] as num?)?.toDouble() ?? meters / 12.5
          : seconds,
      steps: steps,
      tollM: tollM,
      hasToll: summary['has_toll'] == true,
      hasHighway: summary['has_highway'] == true,
      hasFerry: summary['has_ferry'] == true,
    );
  }

  static final _refLike = RegExp(r'^[A-ZА-Я]{1,3}[ -]?\d{1,4}[A-Za-z]?$');
  static bool _isRef(String s) => _refLike.hasMatch(s);

  static const _laneDirs = {
    2: 'straight',
    4: 'sharp left',
    8: 'left',
    16: 'slight left',
    32: 'slight right',
    64: 'right',
    128: 'sharp right',
    256: 'uturn',
  };

  static List<Lane> _valhallaLanes(Object? raw) => [
        if (raw is List)
          for (final l in raw.whereType<Map>())
            Lane(
              [
                for (final d in _laneDirs.entries)
                  if (((l['directions'] as num? ?? 0).toInt() & d.key) != 0)
                    d.value,
              ],
              l['active'] != null || l['valid'] != null,
            ),
      ];

  static String _valhallaSign(Map<String, dynamic> m, String key) {
    final list = (m['sign'] as Map?)?[key];
    if (list is! List || list.isEmpty) return '';
    return list.take(2).map((e) => '${(e as Map)['text']}').join(', ');
  }

  static String _valhallaKey(Map<String, dynamic> m) {
    final t = (m['type'] as num?)?.toInt() ?? 8;
    if (t == 26) {
      final n = (m['roundabout_exit_count'] as num?)?.toInt();
      return n == null ? 'roundabout|right' : 'roundabout|right|$n';
    }
    return switch (t) {
      1 || 2 || 3 => 'depart|',
      4 || 5 || 6 => 'arrive|',
      9 => 'turn|slight right',
      10 => 'turn|right',
      11 => 'turn|sharp right',
      12 || 13 => 'turn|uturn',
      14 => 'turn|sharp left',
      15 => 'turn|left',
      16 => 'turn|slight left',
      17 => 'on ramp|straight',
      18 => 'on ramp|right',
      19 => 'on ramp|left',
      20 => 'off ramp|right',
      21 => 'off ramp|left',
      22 => 'continue|straight',
      23 => 'fork|slight right',
      24 => 'fork|slight left',
      25 || 37 || 38 => 'merge|',
      27 => 'exit roundabout|',
      28 => 'ferry|',
      _ => 'continue|straight',
    };
  }

}

/// Decodes an encoded polyline (precision 6, the Valhalla format) into
/// [lat, lon] pairs.
List<List<double>> decodePolyline6(String encoded) {
  final out = <List<double>>[];
  var index = 0, lat = 0, lng = 0;
  final n = encoded.length;
  while (index < n) {
    var b = 0, shift = 0, result = 0;
    do {
      b = encoded.codeUnitAt(index++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20);
    lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
    shift = 0;
    result = 0;
    do {
      b = encoded.codeUnitAt(index++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20);
    lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
    out.add([lat / 1e6, lng / 1e6]);
  }
  return out;
}
