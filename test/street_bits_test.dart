import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/street_bits.dart';
import 'package:navigo/map/transit_net.dart';

void main() {
  test('one answer is shared out among its tiles', () {
    const a = StreetBit(BitKind.zebra, 48.8600, 2.3350, 0, 'minor');
    const b = StreetBit(BitKind.light, 48.8600, 2.3600, 0, 'minor');
    final parts = StreetBits.split([a, b, a]);
    expect(parts, hasLength(2));
    expect(parts[TransitNet.tileOf(a.lat, a.lon, StreetBits.zoom)], [a, a]);
    expect(parts[TransitNet.tileOf(b.lat, b.lon, StreetBits.zoom)], [b]);
  });

  Map<String, Object> node(int id, double lon, Map<String, String> tags) =>
      {'type': 'node', 'id': id, 'lat': 0.0, 'lon': lon, 'tags': tags};

  test('zebras side by side become one, carriageways keep theirs', () {
    StreetBit z(double along, double aside) => StreetBit(
        BitKind.zebra, along / 111320, aside / 111320, 0, 'primary');
    final kept = StreetBits.thin([z(0, 0), z(4, 0), z(8, 1), z(0, 8), z(30, 0)]);
    expect([for (final b in kept) ((b.lat * 111320).round(), (b.lon * 111320).round())],
        [(0, 0), (0, 8), (30, 0)]);
  });

  test('crossings lie across the road, lights are thinned out', () {
    final bits = StreetBits.parse([
      node(1, 0.001, {'highway': 'crossing', 'crossing': 'traffic_signals'}),
      node(2, 0.00105, {'highway': 'traffic_signals'}),
      node(3, 0.002, {'highway': 'crossing', 'crossing': 'unmarked'}),
      node(4, 0.003, {'highway': 'crossing'}),
      node(9, 0.009, {'highway': 'crossing'}),
      node(7, 0.0, {'highway': 'stop'}),
      {
        'type': 'way',
        'id': 5,
        'tags': {'highway': 'secondary_link'},
        'nodes': [7, 1, 2, 3, 4],
        'geometry': [
          for (final x in [0.0, 0.001, 0.00105, 0.002, 0.003])
            {'lat': 0.0, 'lon': x},
        ],
      },
    ]);
    final zebras = bits.where((b) => b.kind == BitKind.zebra).toList();
    final lights = bits.where((b) => b.kind == BitKind.light).toList();
    expect(zebras.map((b) => b.lon), [0.001, 0.003]);
    expect(zebras.first.turn, 90);
    expect(zebras.first.road, 'secondary');
    expect(lights, hasLength(1));
    expect(lights.single.lat.abs(), greaterThan(0));
    expect(bits.where((b) => b.kind == BitKind.stop), hasLength(1));
    final again = StreetBit.read(lights.single.toJson());
    expect(again.lon, closeTo(lights.single.lon, 1e-6));
  });
}
