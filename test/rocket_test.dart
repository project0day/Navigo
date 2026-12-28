import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/sky.dart';
import 'package:navigo/places/flyby_alarm.dart';
import 'package:navigo/places/rocket_pass.dart';
import 'package:navigo/places/space.dart';

Launch _l(String payload, DateTime at, {double lat = 28.608, double lon = -80.604, String orbit = 'LEO'}) =>
    Launch('Falcon 9', payload, at, true, lat, lon, 'Florida', id: 'x', orbit: orbit);

void main() {
  test('the first crewed Dragon came over England 20 minutes after lift-off', () {
    final l = _l('Crew Dragon Demo-2', DateTime.utc(2020, 5, 30, 19, 22, 45));
    final o = RocketPass.orbit(l)!;
    // Over the western approaches at T+20, right above or close to it.
    SkyPoint look(int m, [double lat = 51.5, double lon = -0.12]) {
      final t = l.at.add(Duration(seconds: m * 60));
      return Satellite.look(o.at(t)!, t, lat, lon);
    }

    final alts = {for (var m = 14; m < 30; m++) m: look(m).alt};
    final best = alts.entries.reduce((a, b) => a.value > b.value ? a : b);
    expect(best.key, inInclusiveRange(18, 24), reason: '$alts');
    expect(best.value, greaterThan(8), reason: '$alts');

    // People saw it in the dark one round later, around 21:15 UTC.
    final p = RocketPass.over([l], l.at, 51.5, -0.12);
    expect(p, isNotEmpty);
    final at = p.last.pass.peak.toUtc();
    expect(at.isAfter(DateTime.utc(2020, 5, 30, 21, 5)) && at.isBefore(DateTime.utc(2020, 5, 30, 21, 25)), isTrue,
        reason: '$at');
  });

  test('what cannot be seen is not promised', () {
    final t = DateTime.utc(2027, 1, 2, 17, 38);
    // Too far south for Paris, or nothing known about the orbit.
    expect(RocketPass.over([_l('Starlink Group 6-99', t)], t, 48.85, 2.35), isEmpty);
    expect(RocketPass.over([_l('USSF-494', t)], t, 48.85, 2.35), isEmpty);
    expect(RocketPass.tilt(_l('Starlink Group 10-5', t)), 53.2);
  });

  test('a rocket gets a reminder that knows its flight', () {
    final l = _l('Crew Dragon Demo-2', DateTime.utc(2020, 5, 30, 19, 22, 45));
    final r = FlybyAlarm.rows(RocketPass.over([l], l.at, 51.5, -0.12), l.at);
    expect(r, isNotEmpty);
    expect(r.last['id'], 'x');
    expect(r.last['net'], l.at.millisecondsSinceEpoch);
    expect(r.last['title'], contains('Falcon 9'));
  });
}
