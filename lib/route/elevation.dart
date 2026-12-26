/// Heights along a route.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../core/dlog.dart';
import '../core/geo_math.dart';

class Climb {
  const Climb(this.points, this.up, this.down);

  /// Metres of the route and metres above the sea.
  final List<(double, double)> points;
  final double up, down;

  double get low => points.map((p) => p.$2).reduce(math.min);
  double get high => points.map((p) => p.$2).reduce(math.max);

  /// Small waves are noise of the model, not hills.
  static Climb of(List<(double, double)> points, {double noise = 4}) {
    var up = 0.0, down = 0.0;
    var at = points.first.$2;
    for (final (_, h) in points) {
      if (h - at >= noise) {
        up += h - at;
        at = h;
      } else if (at - h >= noise) {
        down += at - h;
        at = h;
      }
    }
    return Climb(points, up, down);
  }

  (double, double) at(double s) {
    var best = points.first;
    for (final p in points) {
      if ((p.$1 - s).abs() < (best.$1 - s).abs()) best = p;
    }
    return best;
  }
}

class Elevation {
  Elevation({http.Client? client}) : _client = client ?? http.Client();
  static Elevation I = Elevation();

  final http.Client _client;
  final Map<String, Future<Climb?>> _known = {};

  Future<Climb?> of(List<List<double>> line) {
    if (line.length < 2) return Future.value();
    final key = [
      line.length, line.first, line[line.length ~/ 2], line.last,
    ].join('|');
    if (_known.length > 24) _known.clear();
    return _known[key] ??= _load(line).then((c) {
      if (c == null) _known.remove(key);
      return c;
    });
  }

  Future<Climb?> _load(List<List<double>> line) async {
    final pts = thin(line);
    try {
      final res = await _client
          .post(
            Uri.parse('https://valhalla1.openstreetmap.de/height'),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'nav/1.0',
            },
            body: jsonEncode({
              'range': true,
              'shape': [
                for (final p in pts)
                  {
                    'lat': double.parse(p[0].toStringAsFixed(5)),
                    'lon': double.parse(p[1].toStringAsFixed(5)),
                  },
              ],
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      return parse(jsonDecode(res.body) as Map);
    } catch (e) {
      DLog.w('climb', '${e.runtimeType}');
      return null;
    }
  }

  static Climb? parse(Map body) {
    final out = <(double, double)>[
      for (final p in (body['range_height'] as List? ?? const []))
        if (p is List && p.length == 2 && p[0] is num && p[1] is num)
          ((p[0] as num).toDouble(), (p[1] as num).toDouble()),
    ];
    return out.length < 2 ? null : Climb.of(out);
  }

  /// At most [max] points at even steps.
  static List<List<double>> thin(List<List<double>> line, {int max = 240}) {
    var total = 0.0;
    for (var i = 1; i < line.length; i++) {
      total += distanceM(
          line[i - 1][0], line[i - 1][1], line[i][0], line[i][1]);
    }
    final step = math.max(25.0, total / max);
    final out = [line.first];
    var gone = 0.0, next = step;
    for (var i = 1; i < line.length; i++) {
      final a = line[i - 1], b = line[i];
      final d = distanceM(a[0], a[1], b[0], b[1]);
      while (d > 0 && next <= gone + d) {
        final k = (next - gone) / d;
        out.add([a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k]);
        next += step;
      }
      gone += d;
    }
    out.add(line.last);
    return out;
  }
}
