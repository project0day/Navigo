import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vmap/gestures.dart';

class _Map implements MapGestureTarget {
  final steps = <MapGestureStep>[];
  MapGlide? coast;
  int stops = 0;
  @override
  Size get size => const Size(400, 800);
  @override
  Offset get centre => const Offset(200, 400);
  @override
  double zoom = 12;
  @override
  double get minZoom => 0;
  @override
  double get maxZoom => 20;
  @override
  bool get isMoving => false;
  @override
  void stop() => stops++;
  @override
  void jump(MapGestureStep step) {
    steps.add(step);
    zoom += step.zoomBy;
  }

  @override
  void ease(MapGestureStep step, Duration duration, {Curve curve = Curves.ease}) {}
  @override
  void glide(MapGlide glide) => coast = glide;
}

void main() {
  test('a pinch starts without a jump and hardly runs on', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final map = _Map();
    final g = MapGestureRecognizer(map);
    Duration at(int ms) => Duration(milliseconds: ms);
    g.down(PointerDownEvent(pointer: 1, position: const Offset(200, 350), timeStamp: at(0)));
    g.down(PointerDownEvent(pointer: 2, position: const Offset(200, 450), timeStamp: at(0)));
    var last = 0.0;
    for (var i = 1; i <= 40; i++) {
      final half = 50 + i * 1.5;
      g.move(PointerMoveEvent(pointer: 1, position: Offset(200, 400 - half), timeStamp: at(i * 8)));
      g.move(PointerMoveEvent(pointer: 2, position: Offset(200, 400 + half), timeStamp: at(i * 8)));
      last = half;
    }
    expect(last, 110);
    expect(map.steps, isNotEmpty);
    expect(map.steps.map((s) => s.zoomBy.abs()).reduce((a, b) => a > b ? a : b), lessThan(0.03));
    final by = map.zoom;
    g.up(PointerUpEvent(pointer: 1, position: Offset(200, 400 - last), timeStamp: at(321)));
    g.up(PointerUpEvent(pointer: 2, position: Offset(200, 400 + last), timeStamp: at(322)));
    expect(map.zoom, by);
    expect(map.coast!.at(1).zoomBy.abs(), inInclusiveRange(0.05, 0.45));
  });

  Offset slid(_Map m, int from) {
    var by = Offset.zero;
    for (final s in m.steps.skip(from)) {
      if (s.from != null) by += s.to! - s.from!;
    }
    final c = m.coast?.at(1);
    return c?.from == null ? by : by + (c!.to! - c.from!);
  }

  // The fingers move at one speed and leave [gap] ms apart, the later one
  // still on its way.
  (_Map, int) pinch({required double each, required Offset both, required int gap}) {
    TestWidgetsFlutterBinding.ensureInitialized();
    final map = _Map();
    final g = MapGestureRecognizer(map);
    Duration at(int ms) => Duration(milliseconds: ms);
    Offset a(double i) => Offset(200, 330 - each * i) + both * i;
    Offset b(double i) => Offset(200, 470 + each * i) + both * i;
    g.down(PointerDownEvent(pointer: 1, position: a(0), timeStamp: at(0)));
    g.down(PointerDownEvent(pointer: 2, position: b(0), timeStamp: at(0)));
    for (var i = 1; i <= 30; i++) {
      g.move(PointerMoveEvent(pointer: 1, position: a(i / 1), timeStamp: at(i * 8)));
      g.move(PointerMoveEvent(pointer: 2, position: b(i / 1), timeStamp: at(i * 8)));
    }
    final done = map.steps.length;
    g.up(PointerUpEvent(pointer: 1, position: a(30), timeStamp: at(241)));
    for (var ms = 8; ms <= gap; ms += 8) {
      g.move(PointerMoveEvent(pointer: 2, position: b(30 + ms / 8), timeStamp: at(240 + ms)));
    }
    g.up(PointerUpEvent(pointer: 2, position: b(30 + gap / 8), timeStamp: at(242 + gap)));
    return (map, done);
  }

  for (final gap in [0, 16, 40, 80]) {
    test('after a zoom the ground stays, fingers $gap ms apart', () {
      final (map, done) = pinch(each: 3, both: const Offset(1, 0.5), gap: gap);
      debugPrint('gap $gap slid ${slid(map, done)}');
      expect(slid(map, done).distance, lessThan(6));
    });
  }

  // A quick pinch runs on about the middle of the fingers, as far whichever
  // of them stays longer and however long.
  test('a quick zoom runs on about its middle, the same way each time', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    Duration at(int ms) => Duration(milliseconds: ms);
    for (final way in [1.0, -1.0]) {
      final far = <double>[];
      for (final stays in [1, 2]) {
        for (final gap in [0, 8, 24, 48, 96]) {
          final map = _Map();
          final g = MapGestureRecognizer(map);
          Offset p(int id, double i) =>
              Offset(200, 400 + (id == 1 ? -1 : 1) * ((way > 0 ? 60 : 180) + way * 5 * i));
          for (final id in [1, 2]) {
            g.down(PointerDownEvent(pointer: id, position: p(id, 0), timeStamp: at(0)));
          }
          for (var i = 1; i <= 20; i++) {
            for (final id in [1, 2]) {
              g.move(PointerMoveEvent(pointer: id, position: p(id, i / 1), timeStamp: at(i * 8)));
            }
          }
          g.up(PointerUpEvent(pointer: 3 - stays, position: p(3 - stays, 20), timeStamp: at(161)));
          for (var ms = 8; ms <= gap; ms += 8) {
            g.move(PointerMoveEvent(pointer: stays, position: p(stays, 20 + ms / 8), timeStamp: at(160 + ms)));
          }
          g.up(PointerUpEvent(pointer: stays, position: p(stays, 20 + gap / 8), timeStamp: at(162 + gap)));
          final end = map.coast!.at(1);
          expect((end.anchor! - const Offset(200, 400)).distance, lessThan(4), reason: 'stays $stays gap $gap');
          far.add(end.zoomBy);
        }
      }
      debugPrint('way $way runs on $far');
      expect(far.every((z) => (z - far.first).abs() < 0.02), isTrue, reason: '$far');
      expect(far.first.sign, way);
    }
  });

  test('a finger left on the map after a zoom does not cut it short', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    Duration at(int ms) => Duration(milliseconds: ms);
    final map = _Map();
    final g = MapGestureRecognizer(map);
    for (final (id, y) in [(1, 340.0), (2, 460.0)]) {
      g.down(PointerDownEvent(pointer: id, position: Offset(200, y), timeStamp: at(0)));
    }
    for (var i = 1; i <= 20; i++) {
      g.move(PointerMoveEvent(pointer: 1, position: Offset(200, 340 - i * 5), timeStamp: at(i * 8)));
      g.move(PointerMoveEvent(pointer: 2, position: Offset(200, 460 + i * 5), timeStamp: at(i * 8)));
    }
    g.up(PointerUpEvent(pointer: 1, position: const Offset(200, 240), timeStamp: at(161)));
    expect(map.coast, isNotNull);
    final done = map.steps.length, stops = map.stops;
    for (var i = 1; i <= 40; i++) {
      g.move(PointerMoveEvent(pointer: 2, position: Offset(200 + i % 2, 560), timeStamp: at(161 + i * 8)));
    }
    expect(map.steps.length, done);
    expect(map.stops, stops);
    // A real push takes over.
    for (var i = 1; i <= 10; i++) {
      g.move(PointerMoveEvent(pointer: 2, position: Offset(200 + i * 4, 560), timeStamp: at(481 + i * 8)));
    }
    expect(map.stops, stops + 1);
    expect(map.steps.length, greaterThan(done));
  });

  test('two fingers that only push still fling', () {
    final (map, done) = pinch(each: 0, both: const Offset(4, 0), gap: 0);
    expect(slid(map, done).dx, greaterThan(40));
  });

  test('a finger that stays after a zoom pushes the map again', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final (map, _) = pinch(each: 3, both: Offset.zero, gap: 80);
    expect(map.steps, isNotEmpty);
    final g = MapGestureRecognizer(map);
    Duration at(int ms) => Duration(milliseconds: ms);
    g.down(PointerDownEvent(pointer: 1, position: const Offset(200, 330), timeStamp: at(0)));
    g.down(PointerDownEvent(pointer: 2, position: const Offset(200, 470), timeStamp: at(0)));
    for (var i = 1; i <= 30; i++) {
      g.move(PointerMoveEvent(pointer: 1, position: Offset(200, 330 - i * 3), timeStamp: at(i * 8)));
    }
    g.up(PointerUpEvent(pointer: 1, position: const Offset(200, 240), timeStamp: at(241)));
    final done = map.steps.length;
    for (var i = 1; i <= 60; i++) {
      g.move(PointerMoveEvent(pointer: 2, position: Offset(200 + i * 2, 470), timeStamp: at(241 + i * 8)));
    }
    expect(slid(map..coast = null, done).dx, inInclusiveRange(60, 121));
  });

  test('the map takes hold at once, a shaky tap is still a tap', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    Duration at(int ms) => Duration(milliseconds: ms);
    final map = _Map();
    var taps = 0;
    final g = MapGestureRecognizer(map, onTap: (_) => taps++);
    g.down(PointerDownEvent(pointer: 1, position: const Offset(200, 400), timeStamp: at(0)));
    g.move(PointerMoveEvent(pointer: 1, position: const Offset(200, 403), timeStamp: at(8)));
    expect(map.steps, isEmpty);
    g.move(PointerMoveEvent(pointer: 1, position: const Offset(200, 405), timeStamp: at(16)));
    expect(slid(map, 0), const Offset(0, 5));
    g.up(PointerUpEvent(pointer: 1, position: const Offset(200, 405), timeStamp: at(60)));
    expect(taps, 1);
    expect(map.coast, isNull);
  });

  test('two fingers lifted up together still tilt, apart at once zoom', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    Duration at(int ms) => Duration(milliseconds: ms);
    // One finger a step ahead of the other, as touches come.
    final tilted = _Map();
    var g = MapGestureRecognizer(tilted);
    g.down(PointerDownEvent(pointer: 1, position: const Offset(130, 400), timeStamp: at(0)));
    g.down(PointerDownEvent(pointer: 2, position: const Offset(280, 410), timeStamp: at(4)));
    for (var i = 1; i <= 25; i++) {
      g.move(PointerMoveEvent(pointer: 1, position: Offset(130 + i * 0.2, 400 - i * 4), timeStamp: at(i * 8)));
      g.move(PointerMoveEvent(pointer: 2, position: Offset(280 - i * 0.1, 410 - i * 3.8), timeStamp: at(i * 8 + 4)));
    }
    expect(tilted.steps.fold(0.0, (n, s) => n + s.tilt), greaterThan(20));
    expect(tilted.steps.every((s) => s.zoomBy == 0), isTrue);

    final zoomed = _Map();
    g = MapGestureRecognizer(zoomed);
    g.down(PointerDownEvent(pointer: 1, position: const Offset(130, 300), timeStamp: at(0)));
    g.down(PointerDownEvent(pointer: 2, position: const Offset(280, 600), timeStamp: at(0)));
    g.move(PointerMoveEvent(pointer: 1, position: const Offset(127, 295), timeStamp: at(8)));
    g.move(PointerMoveEvent(pointer: 2, position: const Offset(283, 605), timeStamp: at(8)));
    expect(zoomed.steps, isNotEmpty);
  });

  test('a push runs as far and as long as measured on the phone', () {
    for (final (speed, way, most) in [
      (436.0, 42.0, 0.33),
      (1273.0, 302.0, 0.7),
      (2364.0, 871.0, 1.1),
    ]) {
      final g = MapGlide.of(focal: Offset.zero, pan: Offset(0, speed))!;
      expect(g.at(1).to!.dy, closeTo(way, way * 0.12));
      expect(g.duration.inMilliseconds / 1000, lessThan(most));
      // It leaves at the speed of the finger and only ever slows down.
      final s = g.duration.inMicroseconds / 1e6;
      final way0 = g.at(0.008 / s).to!.dy;
      expect(way0 / 0.008, closeTo(speed, speed * 0.05));
      var last = way0, before = way0;
      for (var t = 0.016; t < s; t += 0.008) {
        final now = g.at(t / s).to!.dy;
        expect(now - before, lessThanOrEqualTo(last + 1e-6));
        last = now - before;
        before = now;
      }
    }
    for (final (rate, way) in [(4.6, 0.42), (11.8, 2.68)]) {
      final g = MapGlide.of(focal: Offset.zero, zoom: rate)!;
      expect(g.at(1).zoomBy, closeTo(way, way * 0.3));
      expect(g.at(1).to, Offset.zero);
    }
  });
}
