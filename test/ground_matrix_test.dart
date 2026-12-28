// ignore_for_file: implementation_imports
import 'package:flutter_test/flutter_test.dart';
import 'package:vmap/src/camera/view.dart';

/// The drawn ground and the labels over it share one projection.
void main() {
  test('the clip matrix agrees with the projection', () {
    for (final (pitch, roll, pad) in [
      (0.0, 0.0, const EdgeInsets2(top: 300)),
      (52.0, 0.0, EdgeInsets2.zero),
      (52.0, 0.0, const EdgeInsets2(top: 314)),
      (52.0, 0.0, const EdgeInsets2(top: 200, left: 90)),
      (42.0, 12.0, const EdgeInsets2(top: 314, right: 60)),
    ]) {
      final v = MapView(centerX: 0.5065, centerY: 0.344, zoom: 16.2, width: 393,
          height: 873, bearing: 37, pitch: pitch, roll: roll, pad: pad);
      final cx = 0.5065 * v.worldSize, cy = 0.344 * v.worldSize;
      final m = v.clipMatrix(originX: cx, originY: cy);
      for (final (x, y, z) in [
        (0.0, 0.0, 0.0), (120.0, -260.0, 0.0), (-150.0, 90.0, 0.0), (60.0, -80.0, 40.0), //
      ]) {
        double at(int r) => m[r] * x + m[4 + r] * y + m[8 + r] * z + m[12 + r];
        final sx = (at(0) / at(3) + 1) * 393 / 2, sy = (1 - at(1) / at(3)) * 873 / 2;
        final want = v.project3(cx + x, cy + y, z);
        expect(sx, closeTo(want.x, 0.01), reason: '$pitch $roll $x $y $z x');
        expect(sy, closeTo(want.y, 0.01), reason: '$pitch $roll $x $y $z y');
      }
    }
  });
}
