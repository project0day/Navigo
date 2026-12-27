import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/places/live_places.dart';
import 'package:navigo/places/live_traffic.dart';
import 'package:navigo/places/photo_credits.dart';
import 'package:navigo/route/detour.dart';
import 'package:navigo/route/route_track.dart';

void main() {
  final straight =
      RouteTrack([for (var i = 0; i <= 100; i++) [48.0, 2.0 + i * 0.001]]);
  final around = RouteTrack([
    [48.0, 2.02], [48.0, 2.05], [48.01, 2.05], [48.01, 2.08], [48.0, 2.08],
    [48.0, 2.1],
  ]);

  test('the fork is where the ways part', () {
    final from = straight.match(48.0, 2.02)!.s;
    final fork = Detour.forkOf(straight, from, around)!;
    expect(fork, closeTo(straight.match(48.0, 2.05)!.s, 60));
    expect(Detour.forkOf(straight, 0, straight), isNull);
    expect(Detour.strays(straight, straight), 0);
    expect(Detour.strays(around, straight), greaterThan(6));
  });

  test('the router is told to repeat the way and to stop where asked', () {
    final q = Detour.retrace(around, [(48.0101, 2.07)])!;
    final pts = q.split('?').first.split(';');
    final args = Uri.splitQueryString(q.split('?').last);
    final real = args['waypoints']!.split(';').map(int.parse).toList();
    final turns = args['bearings']!.split(';');
    expect(turns, hasLength(pts.length));
    expect(real, [0, isNot(0), pts.length - 1]);
    expect(pts[real[1]], '2.070000,48.010100');
    expect(turns[real[1]], '');
    expect(turns.first, '90,45');
    expect(Detour.retrace(around, [(48.2, 2.07)]), isNull);
  });

  test('a small gain is not worth another road', () {
    expect(Detour.worth(600), 180);
    expect(Detour.worth(7200), closeTo(504, 1));
  });

  test('the fastest way is read with its time', () {
    final w = LiveTraffic.readWay('{"routes":[{"summary":'
        '{"travelTimeInSeconds":420},"legs":['
        '{"points":[{"latitude":1,"longitude":2},{"latitude":1,"longitude":3}]},'
        '{"points":[{"latitude":1,"longitude":3},{"latitude":1,"longitude":4}]}'
        ']}]}')!;
    expect(w.line, [[1, 2], [1, 3], [1, 4]]);
    expect(w.seconds, 420);
    expect(LiveTraffic.readWay('{"routes":[]}'), isNull);
  });

  test('free plugs by kind, the strongest first', () {
    Map<String, Object> plug(String type, int free, int busy, double kw,
            [int unknown = 0]) =>
        {
          'type': type,
          'availability': {
            'current': {'available': free, 'occupied': busy, 'unknown': unknown},
            'perPowerLevel': [{'powerKW': kw}],
          },
        };
    final l = LivePlaces.readPlugs({
      'connectors': [
        plug('IEC62196Type2Outlet', 1, 2, 22),
        plug('IEC62196Type2CableAttached', 1, 0, 11),
        plug('IEC62196Type2CCS', 0, 2, 150),
        plug('Chademo', 0, 0, 50, 2),
      ],
    });
    expect([for (final p in l) (p.name, p.kw, p.free, p.total)],
        [('CCS', 150, 0, 2), ('Type 2', 22, 2, 4)]);
    expect(LivePlaces.readPlugs(null), isEmpty);
  });

  test('the site of a neighbour is not taken', () {
    final body = [
      {'name': 'Hotel Roma', 'url': 'hotel-roma.com'},
      {'name': 'Trattoria Roma Berlin', 'url': 'roma.de', 'phone': '+49 1'},
    ];
    expect(LivePlaces.readContact(body, 'Trattoria Roma')?.site, 'https://roma.de');
    expect(LivePlaces.readContact(body, 'Sushi Roma'), isNull);
  });

  test('author and licence of a picture', () {
    const url = 'https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/'
        'Caf%C3%A9_de_Paris.jpg/960px-Caf%C3%A9_de_Paris.jpg';
    expect(PhotoCredits.fileOf(url),
        ('commons.wikimedia.org', 'Café de Paris.jpg'));
    expect(
        PhotoCredits.fileOf('https://upload.wikimedia.org/wikipedia/fr/a/ab/X.jpg'),
        ('fr.wikipedia.org', 'X.jpg'));
    final c = PhotoCredits.read({
      'query': {
        'pages': {
          '1': {
            'title': 'File:Café de Paris.jpg',
            'imageinfo': [
              {
                'extmetadata': {
                  'Artist': {'value': '<a href="x">Ann &amp; Bob</a>'},
                  'LicenseShortName': {'value': 'CC BY-SA 4.0'},
                },
              },
            ],
          },
          '2': {'title': 'File:Y.jpg', 'imageinfo': [{'extmetadata': []}]},
        },
      },
    }, 'commons.wikimedia.org');
    expect(c.values.single.line, 'Ann & Bob, CC BY-SA 4.0');
    expect(PhotoCredits.I.of('https://www.cafe.fr/a.jpg').line, 'cafe.fr');
    expect(PhotoCredits.I.of(url).line, 'Wikimedia Commons');
  });
}
