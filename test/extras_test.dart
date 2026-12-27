import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/landmarks.dart';
import 'package:navigo/offline/place_index.dart';
import 'package:navigo/places/fires.dart';
import 'package:navigo/places/traffic.dart';

void main() {
  test('far fires are thinned, near ones all show', () {
    final r = math.Random(4);
    final all = [
      for (var i = 0; i < 17000; i++)
        Fire(r.nextDouble() * 30 + 2, r.nextDouble() * 50 - 15, 2,
            r.nextDouble() * 300, DateTime(2026)),
    ];
    final sw = Stopwatch()..start();
    final got = FireService.thin(all);
    // ignore: avoid_print
    print('thin ${sw.elapsedMilliseconds}ms '
        '${[for (var z = 0; z < 12; z++) got.where((f) => f.from <= z).length]}');
    expect(got.length, all.length);
    expect(got.where((f) => f.from <= 5).length, lessThan(3500));
    final strongest = all.reduce((a, b) => a.power > b.power ? a : b);
    expect(got.firstWhere((f) => f.power == strongest.power).from, 0);
    for (final z in [3.0, 5.5, 7.0, 9.0, 12.0]) {
      final n = FireService.near(got, 15, 10, z).length;
      // ignore: avoid_print
      print('z$z sends $n');
      expect(n, lessThan(6000));
    }
  });

  test('landmarks: big named parks, small ones left out', () {
    final got = Landmarks.parse([
        {
          'type': 'way',
          'tags': {'leisure': 'park', 'name': 'Big'},
          'geometry': [
            {'lat': 48.80, 'lon': 2.30}, {'lat': 48.80, 'lon': 2.32},
            {'lat': 48.82, 'lon': 2.32}, {'lat': 48.82, 'lon': 2.30},
            {'lat': 48.80, 'lon': 2.30},
          ],
        },
        {
          'type': 'way',
          'tags': {'leisure': 'park', 'name': 'Tiny'},
          'geometry': [
            {'lat': 48.8000, 'lon': 2.3000}, {'lat': 48.8000, 'lon': 2.3001},
            {'lat': 48.8001, 'lon': 2.3001}, {'lat': 48.8000, 'lon': 2.3000},
          ],
        },
    ]);
    expect([for (final m in got) m.name], ['Big']);
  });

  test('places found on the phone', () {
    final got = PlaceIndex.read([
      {'name': 'Rue de Rivoli', 'type': 'street', 'kind': 'street',
        'town': 'Paris', 'lat': 48.86, 'lon': 2.34},
      {'name': 'broken'},
    ], null);
    expect(got.single.place.name, 'Rue de Rivoli');
    expect(got.single.place.subtitle, 'Paris');
  });

  test('road office notes are cleaned', () {
    expect(
        Traffic.tidy('A-016-RN20-2026 ( Annule et replace A-010(TER)-RN20-2026)\n'
            'tous les usagers (véhicules)'),
        'tous les usagers (véhicules)');
    expect(Traffic.tidy('La mesure est obligatoire'), '');
    expect(Traffic.tidy('Alternat manuel\nAménagement RN85'),
        'Alternat manuel. Aménagement RN85');
  });

  test('a German jam and a closed road', () {
    final (flows, events) = Traffic.readGermany(
        '{"warning":[{"identifier":"1","title":"A9 | X - Y","isBlocked":"false",'
        '"coordinate":{"lat":"52.1","long":"12.1"},"description":["Stau"],'
        '"geometry":{"type":"LineString","coordinates":[[12.1,52.1],[12.2,52.2]]},'
        '"abnormalTrafficType":"STATIONARY_TRAFFIC","delayTimeValue":"9","averageSpeed":"20"}]}',
        'A9',
        false);
    expect((flows.single.level, flows.single.delay, events.length), (3, 9, 0));
  });
}
