import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/sky.dart';

const _tle = '''
ISS (ZARYA)
1 25544U 98067A   26360.66968306  .00005637  00000+0  10664-3 0  9991
2 25544  51.6322  67.3895 0006566 170.3643 189.7473 15.50007816601599
''';
const _lat = 48.8566, _lon = 2.3522;

void main() {
  final noon = DateTime.utc(2026, 12, 27, 12);

  test('sun and moon stand where the ephemeris puts them', () {
    for (final (t, sa, sz, ma, mz, lit) in [
      (noon, 17.803, 182.02, -15.808, 311.797, 0.8343),
      (DateTime.utc(2026, 6, 21, 18, 30), 11.6, 292.467, 37.76, 195.296, 0.4864),
      (DateTime.utc(2027, 3, 3, 22), -40.511, 318.298, -61.562, 36.26, 0.1781),
    ]) {
      final s = sunPoint(t, _lat, _lon), m = moonPoint(t, _lat, _lon);
      expect(s.alt, closeTo(sa, 0.05));
      expect(s.az, closeTo(sz, 0.05));
      expect(m.alt, closeTo(ma, 0.15));
      expect(m.az, closeTo(mz, 0.25));
      expect(MoonPhase.at(t).lit, closeTo(lit, 0.01));
    }
  });

  test('rise, set and phases', () {
    void near(DateTime? a, DateTime b, int minutes) =>
        expect(a!.difference(b).inSeconds.abs(), lessThan(minutes * 60));
    near(sunEvent(noon, _lat, _lon, kRiseSun, rising: false),
        DateTime.utc(2026, 12, 27, 16, 0, 15), 2);
    near(sunEvent(noon, _lat, _lon, kRiseSun, rising: true),
        DateTime.utc(2026, 12, 28, 7, 43, 17), 2);
    near(moonEvent(noon, _lat, _lon, rising: true),
        DateTime.utc(2026, 12, 27, 20, 37, 25), 4);
    near(moonEvent(noon, _lat, _lon, rising: false),
        DateTime.utc(2026, 12, 28, 10, 30, 55), 4);
    near(MoonPhase.next(noon, 180), DateTime.utc(2027, 1, 22, 12, 17), 20);
    near(MoonPhase.next(noon, 0), DateTime.utc(2027, 1, 7, 20, 24), 20);
    expect(MoonPhase.at(DateTime.utc(2027, 1, 22, 12)).key, 'moonFull');
    expect(MoonPhase.at(noon).key, 'moonWaneGibbous');
    expect(sunEvent(DateTime.utc(2026, 12, 20), 78, 15, kRiseSun, rising: true),
        isNull);
  });

  test('station follows the reference propagator', () {
    final iss = Satellite.parse(_tle)!;
    for (final (h, x, y, z) in [
      (0.0, 4817.649, 3085.047, -3680.056),
      (1.3, 3099.627, -3043.795, -5230.132),
      (30.0, -3906.706, 1677.8, 5290.297),
    ]) {
      final p = iss.at(noon.add(Duration(seconds: (h * 3600).round())))!;
      expect(p.x, closeTo(x, 0.05));
      expect(p.y, closeTo(y, 0.05));
      expect(p.z, closeTo(z, 0.05));
      expect(p.height, inInclusiveRange(400, 440));
    }
    final p = iss.passes(noon, _lat, _lon);
    // Dark sky, station in the light, high enough: only the morning pass.
    expect(p, isNotEmpty);
    expect(p.first.start.day, 28);
    expect(p.first.start.hour, 5);
    expect(p.first.top.alt, closeTo(56, 1.5));
    expect(Satellite.parse('nothing'), isNull);
  });

  test('low sun ahead dazzles, sun behind does not', () {
    const s = SkyPoint(6, 230);
    expect(sunDazzles(s, 240), isTrue);
    expect(sunDazzles(s, 60), isFalse);
    expect(sunDazzles(const SkyPoint(30, 230), 230), isFalse);
    expect(auroraNeeds(69.6, 18.9), lessThan(1));
    expect(auroraNeeds(_lat, _lon), greaterThan(4));
  });
}
