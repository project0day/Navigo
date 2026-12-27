import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/transit_net.dart';
import 'package:navigo/places/air.dart';
import 'package:navigo/places/fires.dart';
import 'package:navigo/places/wildfires.dart';

const _deg = 1 / 111320;

Map<String, dynamic> _way(int id, List<(double, double)> m) => {
      'type': 'way',
      'id': id,
      'geometry': [
        for (final (x, y) in m) {'lat': y * _deg, 'lon': x * _deg},
      ],
    };

Map<String, dynamic> _rel(int id, String ref, String colour, List<int> ways,
        {String route = 'tram'}) =>
    {
      'type': 'relation',
      'id': id,
      'tags': {'route': route, 'ref': ref, 'colour': colour, 'network': 'n'},
      'members': [
        for (final w in ways) {'type': 'way', 'ref': w, 'role': ''},
        {'type': 'node', 'ref': 900 + id, 'role': 'stop'},
      ],
    };

NetShape _build(List<Map<String, dynamic>> e, [NetKind k = NetKind.rail]) {
  final t = NetTile.parse(e);
  return NetBuilder(k, [NetTile.decode(t.encode())]).build();
}

void main() {
  test('twin tracks of a line become one', () {
    final s = _build([
      _rel(1, 'A', '#802990', [1, 2]),
      _rel(2, 'A', '#802990', [3]),
      _way(1, [(0, 0), (400, 0)]),
      _way(2, [(400, 0), (900, 0)]),
      _way(3, [(900, 4), (450, 4), (0, 4)]),
    ]);
    expect(s.lines, hasLength(1));
    final c = (s.lines.single['geometry'] as Map)['coordinates'] as List;
    expect(((c.last as List)[0] - (c.first as List)[0]).abs() / _deg,
        closeTo(900, 1));
  });

  test('lines on one street lie side by side and keep their sides', () {
    final s = _build([
      _rel(1, 'A', '#802990', [1, 2]),
      _rel(2, 'B', 'red', [1, 3]),
      _way(1, [(0, 0), (500, 0)]),
      _way(2, [(500, 0), (900, 300)]),
      _way(3, [(500, 0), (900, -300)]),
    ]);
    final o = {
      for (final f in s.lines)
        '${(f['properties'] as Map)['r']}${(f['properties'] as Map)['o']}',
    };
    expect(o, {'A-0.5', 'B0.5', 'A0.0', 'B0.0'});
  });

  test('buses share one line that names them all', () {
    final s = _build([
      _rel(1, '16', '#0086CB', [1], route: 'bus'),
      _rel(2, '4', '#00B1EB', [1], route: 'bus'),
      _way(1, [(0, 0), (500, 0)]),
    ], NetKind.bus);
    expect((s.lines.single['properties'] as Map)['r'], '4 · 16');
  });

  test('stops of both directions become one', () {
    Map<String, dynamic> node(int id, double x) => {
          'type': 'node',
          'id': id,
          'lat': 0.0,
          'lon': x * _deg,
          'tags': {'name': 'Quinconces'},
        };
    final s = _build([
      _rel(1, 'B', '#ED164B', [1]),
      _rel(2, 'B', '#ED164B', [1]),
      _way(1, [(0, 0), (500, 0)]),
      node(901, 100),
      node(902, 140),
    ]);
    expect(s.stops, hasLength(1));
    expect((s.stops.single['properties'] as Map)['class'], 'tram');
  });

  test('station signs', () {
    String sign(String route, String ref, String network) =>
        NetTile.signOf({'route': route, 'ref': ref, 'network': network});
    expect(sign('subway', '6', 'Metro'), 'm');
    expect(sign('subway', 'U5', 'VBB'), 'u');
    expect(sign('train', 'A', 'RER'), 'rer');
    expect(sign('light_rail', 'S7', 'S-Bahn Berlin'), 's');
    expect(sign('train', 'J', 'Transilien'), '');
    expect(sign('tram', 'B', 'TBM'), '');
  });

  test('signs of one station stand together', () {
    Map<String, dynamic> node(int id, String name, double x) => {
          'type': 'node',
          'id': id,
          'lat': 0.0,
          'lon': x * _deg,
          'tags': {'name': name},
        };
    Map<String, dynamic> line(int id, String ref, String route, String net) {
      final r = _rel(id, ref, '#ED164B', [1], route: route);
      (r['tags'] as Map)['network'] = net;
      return r;
    }

    final s = _build([
      line(1, 'U5', 'subway', 'VBB'),
      line(2, 'S7', 'light_rail', 'S-Bahn Berlin'),
      line(3, 'M4', 'tram', 'VBB'),
      _way(1, [(0, 0), (500, 0)]),
      node(901, 'U Alexanderplatz', 100),
      node(902, 'S Alexanderplatz', 180),
      node(903, 'Alexanderplatz', 150),
    ]);
    final p = [for (final f in s.stops) f['properties'] as Map];
    expect(p, hasLength(2));
    expect(p.first['m'], 's-u');
    expect(p.first['f'], 's');
    expect(p.first['name'], 'Alexanderplatz');
    expect(p.last['class'], 'tram');
    expect(p.last.containsKey('m'), isFalse);
    expect(s.named, ['S Alexanderplatz', 'U Alexanderplatz']);
  });

  test('tiles of an earlier form are shown but renewed', () {
    final t = NetTile.decode(
        '{"w":{},"l":[],"s":[["Bir-Hakeim","metro",48.85,2.29]]}');
    expect(t.old, isTrue);
    expect(t.stops.single.mark, 'm');
    expect(NetTile.decode(t.encode()).old, isFalse);
  });

  test('line colours', () {
    expect(NetTile.hex('#abc'), '#AABBCC');
    expect(NetTile.hex('ED164B'), '#ED164B');
    expect(NetTile.hex('mauve?'), isNull);
    expect(NetBuilder.luma(NetBuilder.lift('#00643C')), closeTo(0.42, 0.02));
    expect(NetBuilder.lift('#FFBE00'), '#FFBE00');
  });

  test('tile box holds its point', () {
    final (x, y) = TransitNet.tileOf(44.84, -0.58, 11);
    final (s, w, n, e) = TransitNet.boxOf(x, y, 11);
    expect(s <= 44.84 && 44.84 < n && w <= -0.58 && -0.58 < e, isTrue);
  });

  test('air answers, bands and grid', () {
    expect(AirService.read('{"current":{"european_aqi":28,"pm2_5":4.1}}')
        .single!.aqi, 28);
    expect(AirService.read('[{"current":{"european_aqi":null}},'
        '{"current":{"european_aqi":81}}]').map((a) => a?.aqi), [null, 81]);
    expect(AirService.band(20).$2, 'airGood');
    expect(AirService.band(20.5).$2, 'airFair');
    expect(AirService.band(300).$2, 'airAwful');
    for (final (s, w, n, e) in [
      (44.7, -0.7, 44.9, -0.5),
      (41.0, -5.0, 51.0, 9.0),
      (44.83, -0.58, 44.84, -0.57),
    ]) {
      final g = AirService.gridFor(s, w, n, e);
      expect(g.covers(s, w, n, e), isTrue);
      expect(g.cols * g.rows, lessThanOrEqualTo(72));
      expect(g.cols > 1 && g.rows > 1, isTrue);
    }
  });

  testWidgets('air picture', (t) async {
    await t.runAsync(() async {
      final g = AirService.gridFor(44.7, -0.7, 44.9, -0.5);
      final img = await g.paint();
      expect(img.width, 96);
      final px = await img.toByteData();
      expect(Color.fromARGB(255, px!.getUint8(0), px.getUint8(1), px.getUint8(2)),
          AirService.blend(0));
    });
  });

  test('fires are merged and faint specks dropped', () {
    const head = 'latitude,longitude,bright_ti4,scan,track,acq_date,acq_time,'
        'satellite,confidence,version,bright_ti5,frp,daynight';
    String row(double la, double lo, String t, String c, double p) =>
        '$la,$lo,300,0.4,0.4,2026-08-10,$t,N20,$c,2.0NRT,270,$p,N';
    final f = FireService.parse([
      [
        head,
        row(44.500, -1.000, '0041', 'nominal', 20),
        row(44.505, -1.005, '1230', 'high', 5),
        row(43.0, 1.0, '0041', 'nominal', 0.5),
        row(42.0, 1.0, '0041', 'low', 90),
        '',
      ].join('\n'),
    ]);
    expect(f, hasLength(1));
    expect(f.single.count, 2);
    expect(f.single.power, 25);
    expect(f.single.seen, DateTime.utc(2026, 8, 10, 12, 30));
    expect(FireService.regionsFor(44.8, -0.6), ['Europe']);
  });

  test('wildfires: outline, age, share of ground, one badge per fire', () {
    final now = DateTime.utc(2026, 12, 27);
    String fire(String day, int ha) =>
        '{"properties":{"FIREDATE":"$day 11:21:00","FINALDATE":"$day 11:21:00",'
        '"PROVINCE":"Loiret","COMMUNE":"N.A.","AREA_HA":"$ha","CONIFER":"60",'
        '"MIXED":"10","AGRIAREAS":"30"},"geometry":{"type":"Polygon",'
        '"coordinates":[[[2,47],[2.1,47],[2.1,47.1],[2,47.1],[2,47]]]}}';
    final got = WildfireService.parse(
        'effis',
        '{"features":[${fire('2026-12-20', 65)},${fire('2026-11-01', 90)},'
            '${fire('2026-12-20', 4)}]}',
        now);
    expect(got, hasLength(1));
    final f = got.single;
    expect((f.name, f.ha, f.forest, f.fields), ('Loiret', 65, 70, 30));
    expect(f.covers(47.05, 2.05), isTrue);
    expect(f.covers(47.2, 2.05), isFalse);

    String far(double lon) =>
        '{"properties":{"iscurrent":"true","country":"X","fromdate":'
        '"2026-12-12T00:00:00","datemodified":"2026-12-26T00:00:00",'
        '"severitydata":{"severity":9000}},'
        '"geometry":{"type":"Point","coordinates":[$lon,47]}}';
    final big = WildfireService.parse(
        'gdacs', '{"features":[${far(2)},${far(30)}]}', now);
    expect(WildfireService.merge([...got, ...big]).map((w) => w.lon.round()),
        [2, 30]);
  });
}
