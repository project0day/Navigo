import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/sky.dart';
import 'package:navigo/places/flyby_alarm.dart';
import 'package:navigo/places/swarm.dart';

void main() {
  test('only stations still far enough ahead get a reminder', () {
    final now = DateTime(2026, 12, 27, 18);
    Flyby at(String n, int count, int min) {
      final t = now.add(Duration(minutes: min));
      return Flyby(
          n,
          count,
          SatPass(t, t.add(const Duration(minutes: 2)),
              t.add(const Duration(minutes: 5)), const SkyPoint(10, 270),
              const SkyPoint(60, 0), const SkyPoint(10, 90)));
    }

    final r = FlybyAlarm.rows(
        [at('ISS', 1, 5), at('Starlink', 20, 60), at('ISS', 1, 95)], now);
    expect(r, hasLength(1));
    expect(r.single['at'],
        now.add(const Duration(minutes: 95)).millisecondsSinceEpoch);
    expect(r.single['title'], contains('19:35'));
  });
}
