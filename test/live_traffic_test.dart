import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/map_extras.dart';
import 'package:navigo/places/live_traffic.dart';
import 'package:navigo/places/traffic.dart';
import 'package:navigo/route/official_radars.dart';
import 'package:navigo/route/route_service.dart';
import 'package:navigo/route/route_track.dart';
import 'package:navigo/route/speed_cameras.dart';

List<int> _num(int v) => [
      for (; v > 127; v >>= 7) v & 127 | 128,
      v,
    ];
List<int> _bytes(int field, List<int> b) => [field << 3 | 2, ..._num(b.length), ...b];
List<int> _int(int field, int v) => [field << 3, ..._num(v)];

/// One layer of points in the middle of the tile.
Uint8List _tile(List<Map<String, Object>> points) {
  final keys = <String>[], values = <Object>[], features = <int>[];
  int at<T>(List<T> l, T v) => l.contains(v) ? l.indexOf(v) : (l..add(v)).length - 1;
  for (final p in points) {
    features.addAll(_bytes(2, [
      ..._bytes(2, [
        for (final e in p.entries) ...[..._num(at(keys, e.key)), ..._num(at(values, e.value))],
      ]),
      ..._int(3, 1),
      ..._bytes(4, [9, ..._num(4096), ..._num(4096)]),
    ]));
  }
  return Uint8List.fromList(_bytes(3, [
    ..._bytes(1, utf8.encode('Traffic incident POI')),
    ...features,
    for (final k in keys) ..._bytes(3, utf8.encode(k)),
    for (final v in values)
      ..._bytes(4, v is String ? _bytes(1, utf8.encode(v)) : _int(5, v as int)),
    ..._int(5, 4096),
  ]));
}

void main() {
  test('the official cameras fill the gaps of the map', () {
    final all = OfficialRadars.parse(
        latin1.decode(File('assets/radars/fr.csv').readAsBytesSync()));
    expect(all.length, greaterThan(3200));
    expect({for (final c in all) c.kind}, CamKind.values.toSet());
    expect(all.where((c) => c.rough).length, lessThan(400));
    OfficialRadars.I.use(const [
      SpeedCam(lat: 48.05, lon: 2.05, maxspeed: 80),
      SpeedCam(lat: 48.06, lon: 2.05, maxspeed: 80),
      SpeedCam(lat: 48.06, lon: 2.05, kind: CamKind.redLight),
      SpeedCam(lat: 48.30, lon: 2.05),
    ]);
    final got = OfficialRadars.I.missing(
        const [SpeedCam(lat: 48.0601, lon: 2.0501)], (48, 2, 48.249, 2.249));
    expect([for (final c in got) (c.lat, c.kind)],
        [(48.05, CamKind.speed), (48.06, CamKind.redLight)]);
    expect(
        OfficialRadars.newest('{"resources":['
            '{"format":"csv","last_modified":"2024-10-18","url":"a"},'
            '{"format":"pdf","last_modified":"2026-01-01","url":"p"},'
            '{"format":"csv","last_modified":"2025-12-30","url":"b"}]}'),
        'b');
  });

  test('accidents come first, jams and far ends are left out', () {
    final tile = _tile([
      {'icon_category_0': 9, 'description_0': 'Works', 'icon_category_1': 1, 'description_1': 'Crash', 'delay': 130, 'road_type': 'Local road', 'poi_type': 'start_poi'},
      {'icon_category_0': 1, 'road_type': 'Local road', 'poi_type': 'end_poi'},
      {'icon_category_0': 6, 'road_type': 'Motorway', 'poi_type': 'start_poi'},
      {'icon_category': 8, 'description': 'Closed', 'road_type': 'Local road'},
      {'icon_category': 13, 'cluster_size': 3},
    ]);
    final far = LiveTraffic.readEvents(tile, 12, 2074, 1409);
    expect(far.single.kind, RoadEventKind.accident);
    expect(far.single.text, startsWith('Works. Crash. +2'));
    expect(far.single.lat, closeTo(48.835, 0.01));
    expect(far.single.lon, closeTo(2.329, 0.01));
    expect(LiveTraffic.readEvents(tile, 14, 8296, 5636), hasLength(2));
  });

  test('the card names the street, the crossings and the lane', () {
    const e = RoadEvent(RoadEventKind.works, 52.5469, 13.1877, '', '', null, live: true);
    Map<String, Object?> one(int cat, String note, double lat) => {
          'geometry': {'type': 'LineString', 'coordinates': [[13.1877, lat], [13.1892, lat]]},
          'properties': {
            'events': [{'iconCategory': cat, 'description': note}],
            'from': 'A (Main/L2)', 'to': 'B - C (Main/L2)', 'length': 110.5, 'delay': 130,
            'startTime': '2026-12-02T05:06:15Z', 'endTime': null, 'roadNumbers': ['L2'],
          },
        };
    final d = LiveTraffic.readDetails(
        jsonEncode({'incidents': [one(1, 'Crash', 52.5469), one(7, 'Right lane closed', 52.547)]}), e)!;
    expect((d.street, d.from, d.to, d.late), ('Main/L2', 'A', 'B - C', 2));
    expect(d.notes, ['Right lane closed']);
    expect(d.course, closeTo(90, 1));
    expect(d.until, isNull);
    expect(LiveTraffic.readDetails(jsonEncode({'incidents': [one(7, 'x', 52.6)]}), e), isNull);
  });

  test('the street under a closed part, not the one it crosses', () {
    Map<String, Object> way(String name, List<List<double>> c) => {
          'type': 'Feature',
          'properties': {'name': name},
          'geometry': {'type': 'LineString', 'coordinates': c},
        };
    final all = [
      way('Cross', [[2.001, 47.99], [2.001, 48.01]]),
      way('Own', [[1.99, 48.00005], [2.02, 48.00005]]),
    ];
    expect(MapExtras.nameUnder(all, [[48, 2], [48, 2.002]]), 'Own');
    expect(MapExtras.nameUnder(all, [[48.005, 2.01], [48.005, 2.012]]), '');
  });

  final line = [for (var i = 0; i <= 100; i++) [48.0 + i * 0.001, 2.0]];
  String answer(double meters) => jsonEncode({
        'routes': [
          {
            'summary': {'lengthInMeters': meters, 'travelTimeInSeconds': 900, 'trafficDelayInSeconds': 240},
            'legs': [
              {'points': [for (final p in line.skip(50)) {'latitude': p[0], 'longitude': p[1]}]},
            ],
            'sections': [
              {'sectionType': 'TRAFFIC', 'simpleCategory': 'JAM', 'startPointIndex': 10, 'endPointIndex': 20, 'effectiveSpeedInKmh': 6, 'delayInSeconds': 240, 'magnitudeOfDelay': 1},
              {'sectionType': 'TRAFFIC', 'simpleCategory': 'ROAD_CLOSURE', 'startPointIndex': 30, 'endPointIndex': 31},
            ],
          }
        ],
      });

  test('traffic on the rest of the way is placed on the whole route', () {
    final t = RouteTrack(line);
    final got = LiveTraffic.readRoute(answer(5560), t, 600, from: t.length / 2)!;
    expect(got.pace, 1.5);
    expect(got.minutes, 4);
    final (a, b, level) = got.jams.single;
    expect(a, closeTo(t.length * 0.6, 40));
    expect(b, closeTo(t.length * 0.7, 40));
    expect(level, 2);
    expect(got.events.single.$2.kind, RoadEventKind.closed);
    expect(LiveTraffic.readRoute(answer(9000), t, 600, from: t.length / 2), isNull);
  });

  test('the variant that is fastest now takes the lead', () {
    LuxRoute r(double s, RouteKind k) =>
        LuxRoute(line: line, meters: 1, seconds: s, steps: const [], kind: k);
    final l = LuxRoute.fastestFirst([r(900, RouteKind.fast), r(700, RouteKind.free)]);
    expect([for (final x in l) (x.seconds, x.kind)],
        [(700, RouteKind.fast), (900, RouteKind.other)]);
  });
}
