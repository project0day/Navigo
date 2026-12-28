import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/tile_pool.dart';

void main() {
  test('a place seen before needs nothing new', () {
    final p = TilePool(3);
    const a = ((1, 1), false), b = ((2, 1), false), c = ((3, 1), false);
    expect(p.covers([a]), isFalse);
    expect(p.plus([a]), [(1, 1)]);
    p.hold([a]);
    expect(p.covers([a]), isTrue);
    expect(p.covers([a, b]), isFalse);
    expect(p.plus([b]), [(2, 1), (1, 1)]);
    p.hold([b, a]);
    expect(p.covers([a]), isTrue);
    p.hold([c, b, a]);
    expect(p.plus([((4, 1), false)]), [(4, 1), (3, 1), (2, 1)]);
  });

  test('a renewed tile replaces the old one', () {
    final p = TilePool(2)..hold([((1, 1), true)]);
    expect(p.covers([((1, 1), false)]), isFalse);
    expect(p.plus([((1, 1), false)]), [(1, 1)]);
  });

  test('a wide view is never cut short', () {
    final p = TilePool(1)..hold([((9, 9), false)]);
    expect(p.plus([((1, 1), false), ((2, 1), false)]), hasLength(2));
  });
}
