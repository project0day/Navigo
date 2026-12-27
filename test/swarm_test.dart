import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/sky.dart';
import 'package:navigo/places/space.dart';
import 'package:navigo/places/swarm.dart';
import 'package:navigo/places/world.dart';
import 'package:navigo/places/traffic.dart';

const _head = 'OBJECT_NAME,OBJECT_ID,EPOCH,MEAN_MOTION,ECCENTRICITY,'
    'INCLINATION,RA_OF_ASC_NODE,ARG_OF_PERICENTER,MEAN_ANOMALY,EPHEMERIS_TYPE,'
    'CLASSIFICATION_TYPE,NORAD_CAT_ID,ELEMENT_SET_NO,REV_AT_EPOCH,BSTAR,'
    'MEAN_MOTION_DOT,MEAN_MOTION_DDOT,RMS,DATA_SOURCE';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the packed list feeds the globe', () async {
    final b = (await rootBundle.load('assets/sky/starlink.gz'))
        .buffer
        .asUint8List();
    final s = (await Swarm.start(b, null))!;
    expect(s.length, greaterThan(11000));
    final at = s.epoch!.add(const Duration(hours: 5));
    final f = (await s.frame(at))!;
    expect(f.from.where((v) => v.isNaN).length, lessThan(60));
    expect((await s.track(7, at))!.height, inInclusiveRange(200, 620));
    s.close();
  });

  test('satellites from the table follow the reference propagator', () {
    final all = NamedSat.readAll('$_head\n'
        'STARLINK-38128,2026-160A,2026-12-27T12:47:42.000000,15.30412963,.0003163,'
        '70.0011,294.5679,268.7097,178.5647,0,C,100001,361,1,-.4132E-3,-.12185E-3,0,0.293,SpaceX-E\n'
        'STARLINK-31533,2024-071X,2026-12-27T11:50:42.000029,15.27593416,.0001157,'
        '42.9994,126.6429,257.9390,342.6873,0,C,59505,361,1,-.97648E-3,-.26961E-3,0,0.187,SpaceX-E\n'
        'broken,row\n');
    expect(all.length, 2);
    final at = DateTime.utc(2026, 12, 27, 18);
    for (final (i, x, y, z) in [
      (0, -3386.0207, 5457.7172, -2400.1096),
      (1, 5544.8706, -3156.8539, -2527.0310),
    ]) {
      final p = all[i].orbit.at(at)!;
      expect(p.x, closeTo(x, 0.1));
      expect(p.y, closeTo(y, 0.1));
      expect(p.z, closeTo(z, 0.1));
    }
    expect(all.first.launch, '2026-160');
    expect(all.first.orbit.altitude, closeTo(470, 15));
  });

  test('a fresh launch flies as a train', () {
    String row(int i, String id, double motion) =>
        'STARLINK-$i,$id,2026-12-27T12:00:00.000000,$motion,.0001,53.0,10,90,'
        '${i / 10},0,C,${100000 + i},1,1,0,0,0';
    final all = NamedSat.readAll([
      _head.split(',').take(17).join(','),
      for (var i = 0; i < 20; i++) row(i, '2026-297A', 15.93),
      for (var i = 0; i < 20; i++) row(50 + i, '2026-280A', 15.2),
      for (var i = 0; i < 3; i++) row(80 + i, '2026-298A', 15.93),
    ].join('\n'));
    final t = Swarm.trains(all);
    expect(t.length, 1);
    expect(t.single.length, 20);
  });

  test('a ship shows only while it flies alone', () {
    const o = '15.49,.0007,51.63,120,80,150,0,U,1,999,1,.0002,.0001,0,0,x';
    const e = '2026-12-27T01:00:00.000000';
    final all = NamedSat.readAll('$_head\n'
        'ISS (ZARYA),1998-067A,$e,$o\n'
        'SOYUZ-MS 29,2026-162A,$e,$o\n'
        'CREW DRAGON 13,2026-226A,$e,${o.replaceFirst(',150,', ',170,')}\n'
        'DUPLEX,1998-067XT,$e,${o.replaceFirst(',150,', ',190,')}');
    expect(all, hasLength(4));
    expect(
      Space.craftsOf(all, DateTime.utc(2026, 12, 27, 2)).map((s) => s.name),
      ['ISS', 'CREW DRAGON 13'],
    );
  });

  test('launches', () {
    final l = Space.readLaunches('{"results":[{"name":"Falcon 9 Block 5 | '
            'Starlink Group 15-19","net":"2027-01-02T17:38:00Z","net_precision":'
            '{"abbrev":"MIN"},"pad":{"latitude":34.6,"longitude":-120.6,'
            '"location":{"name":"Vandenberg SFB, CA, USA"}}},{"name":"x"}]}')
        .single;
    expect((l.rocket, l.payload, l.place, l.exact),
        ('Falcon 9', 'Starlink Group 15-19', 'Vandenberg SFB', true));
  });

  test('countries have a name in every language', () async {
    final w = await World.load();
    expect(w.countries.length, greaterThan(200));
    final fr = w.countries.firstWhere((c) => c.names[1] == 'France');
    expect([for (final l in ['ru', 'en', 'fr', 'es', 'de']) fr.name(l)],
        ['Франция', 'France', 'France', 'Francia', 'Frankreich']);
    expect(w.countries.every((c) => c.names.length == 5), isTrue);
    expect(w.countries.first.from, lessThan(2));
    for (var i = 0; i < w.borders.length; i += 997) {
      expect(w.borders[i].abs(), lessThanOrEqualTo(i.isEven ? 180.1 : 90));
    }
  });

  test('the nearest trouble ahead', () {
    RoadEvent e(RoadEventKind k, double lat) =>
        RoadEvent(k, lat, 2, 'A1', '', null);
    final t = RouteTraffic(
      const [(3000, 5000, 2), (8000, 8200, 3), (9000, 9900, 1)],
      [(1000, e(RoadEventKind.works, 48)), (6000, e(RoadEventKind.accident, 49))],
      5,
    );
    expect(roadAhead(t, 100, 15)!.kind, RoadEventKind.works);
    final jam = roadAhead(t, 1500, 15)!;
    expect((jam.kind, jam.distance, jam.length), (RoadEventKind.jam, 1500, 2000));
    final inside = roadAhead(t, 4000, 15)!;
    expect((inside.distance, inside.length), (0, 1000));
    expect(roadAhead(t, 4950, 15)!.kind, RoadEventKind.accident);
    expect(roadAhead(t, 4950, 15)!.distance, 1050);
    expect(roadAhead(t, 6100, 30), isNull);
  });
}
