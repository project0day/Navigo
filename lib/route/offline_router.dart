/// Routing on the device: over [RoadGraph] with street names, lanes and signs,
/// or over the plainer [RoadTiles] that carry directions and distances only.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/geo_math.dart';
import '../offline/road_graph.dart';
import '../offline/road_tiles.dart';
import 'route_service.dart';

class OfflineRouter {
  static const _ch = MethodChannel('navigo/roads');

  Future<bool> covers(List<(double, double)> points) async {
    final tiles = RoadTiles.instance;
    try {
      await tiles.load();
    } catch (_) {
      return false;
    }
    return points.every((p) => tiles.has(roadTileName(p.$1, p.$2)));
  }

  /// The answer to a request of the same form the server takes.
  Future<Map<String, dynamic>> graph(String dir, String request) async {
    final watch = Stopwatch()..start();
    final body = await _ch.invokeMethod<String>('graph', {
      'dir': dir,
      'stamp': RoadGraph.I.stamp,
      'request': request,
    });
    final j = jsonDecode(body!) as Map<String, dynamic>;
    DLog.w('roads', 'graph ${j['trip'] == null ? 'error ${j['code'] ?? j['error_code']}' : 'ok'} '
        'in ${watch.elapsedMilliseconds}ms');
    return j;
  }

  /// Leg by leg, so every stop ends with its own arrival.
  Future<LuxRoute> route({
    required TravelMode mode,
    required List<(double, double)> points,
    RouteOptions options = const RouteOptions(),
    double? heading,
  }) async {
    final watch = Stopwatch()..start();
    final legs = <LuxRoute>[];
    for (var i = 0; i + 1 < points.length; i++) {
      final a = points[i], b = points[i + 1];
      final body = await _ch.invokeMethod<String>('route', {
        'dir': RoadTiles.instance.path,
        'profile': switch (mode) {
          TravelMode.car => 'car',
          TravelMode.bike => 'bike',
          _ => 'foot',
        },
        'points': Float64List.fromList([a.$1, a.$2, b.$1, b.$2]),
        'params': {
          if (mode == TravelMode.car && options.avoidTolls) 'avoid_toll': '1',
          if (mode == TravelMode.car && options.avoidMotorways)
            'avoid_motorways': '1',
        },
        'heading': i == 0 && heading != null ? heading.round() % 360 : -1,
      });
      legs.add(parse(jsonDecode(body!) as Map<String, dynamic>));
    }
    final r = LuxRoute(
      line: [
        for (final (i, l) in legs.indexed) ...i == 0 ? l.line : l.line.skip(1),
      ],
      meters: legs.fold(0, (s, l) => s + l.meters),
      seconds: legs.fold(0, (s, l) => s + l.seconds),
      steps: [for (final l in legs) ...l.steps],
      missedAvoid: mode == TravelMode.car && options.avoidFerries,
      offline: true,
    );
    DLog.w('roads', 'route ${r.meters.round()}m in ${watch.elapsedMilliseconds}ms');
    return r;
  }

  static LuxRoute parse(Map<String, dynamic> body) {
    final f = (body['features'] as List).first as Map;
    final p = f['properties'] as Map;
    final line = [
      for (final c in (f['geometry'] as Map)['coordinates'] as List)
        [((c as List)[1] as num).toDouble(), (c[0] as num).toDouble()],
    ];
    final times = [
      for (final t in p['times'] as List? ?? const []) (t as num).toDouble(),
    ];
    final cum = [0.0];
    for (var i = 1; i < line.length; i++) {
      cum.add(cum.last +
          distanceM(line[i - 1][0], line[i - 1][1], line[i][0], line[i][1]));
    }
    final total = double.parse('${p['total-time'] ?? 0}');
    double at(int i) =>
        i < times.length ? times[i] : total * cum[i] / (cum.last + 0.01);

    final marks = <(int, String)>[(0, 'depart|')];
    for (final h in p['voicehints'] as List? ?? const []) {
      final v = (h as List).cast<num>();
      final key = _key(v[1].toInt(), v[2].toInt().abs());
      final i = v[0].toInt();
      if (key != null && i > 0 && i < line.length - 1) marks.add((i, key));
    }
    marks.add((line.length - 1, 'arrive|'));
    return LuxRoute(
      line: line,
      meters: cum.last,
      seconds: at(line.length - 1),
      offline: true,
      steps: [
        for (final (n, (i, key)) in marks.indexed)
          RouteStep(
            name: '',
            maneuver: key,
            meters: n + 1 < marks.length ? cum[marks[n + 1].$1] - cum[i] : 0,
            seconds:
                n + 1 < marks.length ? at(marks[n + 1].$1) - at(i) : 0,
            lat: line[i][0],
            lon: line[i][1],
          ),
      ],
    );
  }

  static String? _key(int command, int exit) => switch (command) {
        2 => 'turn|left',
        3 => 'turn|slight left',
        4 => 'turn|sharp left',
        5 => 'turn|right',
        6 => 'turn|slight right',
        7 => 'turn|sharp right',
        8 => 'fork|slight left',
        9 => 'fork|slight right',
        10 || 11 || 15 => 'turn|uturn',
        13 => 'roundabout|right|$exit',
        14 => 'roundabout|left|$exit',
        17 => 'off ramp|left',
        18 => 'off ramp|right',
        _ => null,
      };
}
