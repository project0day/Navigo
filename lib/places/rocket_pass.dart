/// Whether a rocket can be seen from here on its way to orbit.
library;

import 'dart:math' as math;

import '../core/sky.dart';
import 'space.dart';
import 'swarm.dart';

const _rad = math.pi / 180;

class RocketPass {
  RocketPass._();

  /// Tilt of the orbit, null when the flight does not tell.
  static double? tilt(Launch l) {
    final what = '${l.payload} ${l.rocket}';
    final group = RegExp(r'Starlink Group (\d+)-').firstMatch(what);
    if (group != null) {
      return switch (int.parse(group[1]!)) {
        6 || 5 || 12 => 43,
        2 || 15 => 70,
        3 || 17 => 97.6,
        _ => 53.2,
      };
    }
    if (RegExp(r'Crew|CRS|Dragon|Cygnus|Starliner|Axiom|Ax-|ISS|Vast|Haven')
        .hasMatch(what)) {
      return 51.6;
    }
    if (RegExp(r'Amazon Leo|Kuiper').hasMatch(what)) return 51.9;
    if (l.orbit == 'SSO' || RegExp(r'Transporter|Bandwagon').hasMatch(what)) {
      return what.contains('Bandwagon') ? 45 : 97.6;
    }
    return null;
  }

  /// The orbit as elements, right from the moment it is reached.
  static Satellite? orbit(Launch l) {
    final i = tilt(l);
    if (i == null) return null;
    // Climbing costs time: the rocket trails one already in orbit by this.
    final t = l.at.add(const Duration(seconds: 300));
    // From Florida steep flights leave to the north-east, all others south.
    final north = l.lon > -100 && i >= 50 && i < 90;
    final k = (math.sin(l.lat * _rad) / math.sin(i * _rad)).clamp(-1.0, 1.0);
    final up = math.asin(k);
    final u = north ? up : math.pi - up;
    final along = math.atan2(math.cos(i * _rad) * math.sin(u), math.cos(u));
    final node = siderealDeg(julian(t)) + l.lon - along / _rad;
    return Satellite.fromRow({
      'EPOCH': t.toUtc().toIso8601String().replaceAll('Z', ''),
      'MEAN_MOTION': '16.15',
      'ECCENTRICITY': '0.0005',
      'INCLINATION': '$i',
      'RA_OF_ASC_NODE': '${(node % 360 + 360) % 360}',
      'ARG_OF_PERICENTER': '0',
      'MEAN_ANOMALY': '${(u / _rad % 360 + 360) % 360}',
    });
  }

  /// The first two rounds of each flight, as seen from the ground.
  static List<Flyby> over(List<Launch> all, DateTime now, double lat, double lon) => [
        for (final l in all)
          if (l.exact && l.at.difference(now).inHours < 24 * 10)
            for (final p in orbit(l)?.passes(
                    l.at.add(const Duration(minutes: 10)), lat, lon,
                    hours: 3, max: 2, floor: 5, peak: 9) ??
                const <SatPass>[])
              if (p.end.isAfter(now)) Flyby(l.rocket, 1, p, rocket: l),
      ];
}
