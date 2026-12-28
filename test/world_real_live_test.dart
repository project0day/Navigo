import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/places/world_places.dart';
import 'package:vmap/vmap.dart' show PmTiles;

void main() {
  test('real tiles', () async {
    final a = PmTiles('pmtiles://https://overturemaps-extras-us-west-2.s3.amazonaws.com/tiles/2026-12-16.0/places.pmtiles', userAgent: 'nav/1.0');
    final got = await Future.wait([for (final c in const [(45.7578, 4.8351), (52.52, 13.405)])
      (() async { final (x, y) = WorldPlaces.tilesAt(c.$1, c.$2).first; return (c, x, y, await a.tile(14, x, y)); })()]);
    for (final (c, x, y, raw) in got) {
      final s = Stopwatch()..start();
      final all = WorldPlaces.read(raw, x, y);
      final read = s.elapsedMilliseconds;
      final z = WorldPlaces.pack(all);
      s.reset();
      WorldPlaces.unpack(z);
      print('all=${all.length} read=${read}ms kept=${z.length ~/ 1024}KB again=${s.elapsedMilliseconds}ms');
      final w = WorldPlaces(reader: (a, b) async => a == x && b == y ? all : []);
      for (final k in ['pharmacy', 'supermarket', 'hotel', 'dentist']) {
        final l = (await w.near(k, c.$1, c.$2, max: 12))!;
        print('$k ${l.length}: ${l.map((p) => '${p.name} [${p.subtitle}] ${(p.distanceKm! * 1000).round()}m').join(' | ')}');
      }
      s.reset();
      for (final q in ['ikea', 'pharmacie voltaire', 'fnac', 'sephora', 'hackesche']) {
        print('"$q" ${w.named(q, c.$1, c.$2, max: 4).map((p) => '${p.name}/${p.category}').toList()}');
      }
      print('search ${s.elapsedMilliseconds}ms for 5');
      final kinds = <String, int>{};
      for (final p in all) { kinds[p.kind] = (kinds[p.kind] ?? 0) + 1; }
      print((kinds.entries.toList()..sort((a, b) => b.value - a.value)).take(25));
    }
    a.close();
  }, timeout: const Timeout(Duration(seconds: 55)));
}
