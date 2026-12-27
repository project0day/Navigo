/// The best hours for stars and the darkest ground nearby.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'sky.dart';

class StarNight {
  const StarNight(this.from, this.to, this.moonrise, this.clouds);

  /// The longest stretch without the Sun and, if possible, without the Moon.
  final DateTime from, to;

  /// The Moon ends the dark at [to].
  final DateTime? moonrise;

  /// Mean cover in percent, null when there is no forecast.
  final int? clouds;

  Duration get length => to.difference(from);
}

/// [day] counts from the coming night.
StarNight? starNight(DateTime now, double lat, double lon, int day,
    Map<DateTime, int> clouds) {
  final solar = now.toUtc().add(Duration(minutes: (lon * 4).round()));
  // Local solar noon before the night in question.
  var noon = DateTime.utc(solar.year, solar.month, solar.day, 12)
      .subtract(Duration(minutes: (lon * 4).round()));
  if (solar.hour < 9) noon = noon.subtract(const Duration(days: 1));
  noon = noon.add(Duration(days: day));
  for (final level in [kDark, -12.0]) {
    DateTime? start;
    var best = (noon, noon);
    var moonEnds = false;
    void close(DateTime t, bool byMoon) {
      if (start == null) return;
      if (t.difference(start!) > best.$2.difference(best.$1)) {
        best = (start!, t);
        moonEnds = byMoon;
      }
      start = null;
    }

    for (var m = 0; m <= 1440; m += 10) {
      final t = noon.add(Duration(minutes: m));
      if (t.isBefore(now)) continue;
      final dark = sunPoint(t, lat, lon).alt < level;
      final moon = moonPoint(t, lat, lon).alt > 0 && MoonPhase.at(t).lit > 0.2;
      if (dark && !moon) {
        start ??= t;
      } else {
        close(t, dark && moon);
      }
    }
    close(noon.add(const Duration(days: 1)), false);
    if (best.$2.difference(best.$1).inMinutes < 40) continue;
    final (a, b) = best;
    final cover = [
      for (final e in clouds.entries)
        if (e.key.isAfter(a.subtract(const Duration(minutes: 40))) &&
            e.key.isBefore(b.add(const Duration(minutes: 20))))
          e.value,
    ];
    return StarNight(
      a,
      b,
      moonEnds ? b : null,
      cover.isEmpty ? null : cover.reduce((x, y) => x + y) ~/ cover.length,
    );
  }
  return null;
}

const kLightZoom = 8;

/// Position on the level 8 square grid.
(double, double) lightCell(double lat, double lon) {
  const n = 1 << kLightZoom;
  final p = lat * math.pi / 180;
  return (
    (lon + 180) / 360 * n,
    (1 - math.log(math.tan(p) + 1 / math.cos(p)) / math.pi) / 2 * n,
  );
}

(double, double) lightPoint(double x, double y) {
  const n = 1 << kLightZoom;
  final s = math.pi * (1 - 2 * y / n);
  final sinh = (math.exp(s) - math.exp(-s)) / 2;
  return (math.atan(sinh) * 180 / math.pi, x / n * 360 - 180);
}

/// Artificial light on the ground in blocks of 8 pixels of the night map.
class LightField {
  LightField(this.x0, this.y0, this.w, this.h) : _v = Float32List(w * h * 1024);

  /// First square and size in squares.
  final int x0, y0, w, h;
  final Float32List _v;

  void put(int x, int y, Uint8List rgba) {
    for (var by = 0; by < 32; by++) {
      for (var bx = 0; bx < 32; bx++) {
        var sum = 0.0;
        for (var j = 0; j < 8; j++) {
          var i = ((by * 8 + j) * 256 + bx * 8) * 4;
          for (var k = 0; k < 8; k++, i += 4) {
            final r = rgba[i] - 60;
            if (r > 0) sum += r * r;
          }
        }
        _v[((y - y0) * 32 + by) * w * 32 + (x - x0) * 32 + bx] =
            sum / 64 / (195 * 195);
      }
    }
  }

  static double _blockKm(double lat) =>
      40075 * math.cos(lat * math.pi / 180) / (256 << kLightZoom) * 8;

  /// Sky glow: about 5 in a capital, below 0.05 far from towns.
  double glow(double lat, double lon) {
    final (fx, fy) = lightCell(lat, lon);
    final cx = (fx - x0) * 32, cy = (fy - y0) * 32;
    final k = _blockKm(lat), k2 = k * k;
    var sum = 0.0;
    for (var y = 0; y < h * 32; y++) {
      final dy = y + 0.5 - cy;
      for (var x = 0; x < w * 32; x++) {
        final v = _v[y * w * 32 + x];
        if (v < 0.0004) continue;
        final dx = x + 0.5 - cx;
        final d2 = (dx * dx + dy * dy) * k2 + 9;
        sum += v / (d2 * math.sqrt(math.sqrt(d2)));
      }
    }
    return sum * k2;
  }

  /// Dark places within [reach] km, best first and apart from each other.
  List<(double, double, double)> darkest(double lat, double lon,
      {double reach = 105}) {
    final k = _blockKm(lat);
    final (fx, fy) = lightCell(lat, lon);
    final all = <(double, double, double, double)>[];
    final span = (reach / k).floor();
    for (var j = -span; j <= span; j += 3) {
      for (var i = -span; i <= span; i += 3) {
        final km = math.sqrt(i * i + j * j) * k;
        if (km > reach || km < 5) continue;
        final (a, o) = lightPoint(fx + i / 32, fy + j / 32);
        final g = glow(a, o);
        // Twice as dark is worth some 40 km more.
        all.add((math.log(g + 0.025) / math.ln2 + km / 40, a, o, g));
      }
    }
    all.sort((a, b) => a.$1.compareTo(b.$1));
    final out = <(double, double, double)>[];
    for (final c in all) {
      if (out.length == 6) break;
      final near = out.any((p) =>
          math.pow((p.$1 - c.$2) * 111, 2) +
              math.pow((p.$2 - c.$3) * 111 * math.cos(lat * math.pi / 180), 2) <
          200);
      if (!near) out.add((c.$2, c.$3, c.$4));
    }
    return out;
  }
}

/// 2 the Milky Way is clear, 1 faint, 0 drowned.
int milkyWay(double glow) => glow < 0.1 ? 2 : glow < 0.4 ? 1 : 0;
