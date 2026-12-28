// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vmap/vmap.dart';

/// Chips stand where they are on the ground while a tilted map is pushed.
void main() {
  testWidgets('chips stay on the ground of a tilted map', (t) async {
    t.view
      ..devicePixelRatio = 2.75
      ..physicalSize = const Size(1080, 2400);
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      const pad = EdgeInsets.only(top: 300);
      const pts = [
        [2.3400, 48.8640], [2.3400, 48.8665], [2.3400, 48.8700], [2.3400, 48.8620], //
      ];
      final data = {
        'type': 'FeatureCollection',
        'features': [
          for (final (i, p) in pts.indexed)
            {
              'type': 'Feature',
              'properties': {'n': 'Name $i'},
              'geometry': {'type': 'Point', 'coordinates': p},
            },
        ],
      };
      const e = 0.0006;
      final squares = {
        'type': 'FeatureCollection',
        'features': [
          for (final p in pts)
            {
              'type': 'Feature',
              'properties': const <String, Object>{},
              'geometry': {
                'type': 'Polygon',
                'coordinates': [[[p[0], p[1]], [p[0] + e, p[1]], [p[0] + e, p[1] + e / 2], [p[0], p[1] + e / 2], [p[0], p[1]]]],
              },
            },
        ],
      };
      final rec = ui.PictureRecorder();
      Canvas(rec).drawRect(const Rect.fromLTWH(0, 0, 60, 60), Paint()..color = const Color(0xFFFF0000));
      final chip = await rec.endRecording().toImage(60, 60);
      final engine = VmapEngine(
        style: VmapStyle.json({
          'version': 8,
          'transition': {'duration': 0, 'delay': 0},
          'sources': {'p': {'type': 'geojson', 'data': data}, 'g': {'type': 'geojson', 'data': squares}},
          'layers': [
            {'id': 'bg', 'type': 'background', 'paint': {'background-color': '#000000'}},
            {
              'id': 'spot', 'type': 'fill', 'source': 'g', 'paint': {'fill-color': '#00FF00', 'fill-antialias': false},
            },
            {
              'id': 'chip', 'type': 'symbol', 'source': 'p',
              'layout': {'icon-image': 'chip', 'icon-allow-overlap': true, 'icon-offset': ['literal', [-40, 0]]},
            },
          ],
        }),
        network: const VmapNetworkOptions(userAgent: 'nav/1.0'),
      )..setImages({'chip': VmapImage(chip, pixelRatio: 2.75)});
      final shot = GlobalKey();
      final map = VmapController(
          const VmapCamera(center: LatLng(48.8640, 2.3400), zoom: 15.59, pitch: 52, padding: pad));
      await t.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(key: shot, child: Vmap(controller: map, engine: engine)),
      ));
      late Uint8List d;
      late int wide, high;
      Future<void> look() async {
        final box = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await box.toImage(pixelRatio: 2.75);
        d = (await img.toByteData())!.buffer.asUint8List();
        wide = img.width;
        high = img.height;
        img.dispose();
      }

      // Lower left corner of the green square, in points.
      (double, double) corner(Offset near) {
        final y0 = (near.dy * 2.75).round(), x0 = (near.dx * 2.75).round();
        var left = 1e9, low = -1e9;
        for (var y = math.max(0, y0 - 40); y < math.min(high, y0 + 30); y++) {
          for (var x = math.max(0, x0 - 30); x < math.min(wide, x0 + 40); x++) {
            final i = (y * wide + x) * 4;
            if (d[i + 1] > 120 && d[i] < 120) {
              if (y > low) low = y.toDouble();
              if (x < left && y > y0 - 6) left = x.toDouble();
            }
          }
        }
        return (left / 2.75 - near.dx, (low + 1) / 2.75 - near.dy);
      }

      // Middle of the red chip beside it.
      (double, double) red(Offset near) {
        var sx = 0.0, sy = 0.0, n = 0;
        for (var y = math.max(0, ((near.dy - 22) * 2.75).round()); y < math.min(high, (near.dy + 22) * 2.75); y++) {
          for (var x = math.max(0, ((near.dx - 75) * 2.75).round()); x < math.min(wide, (near.dx - 5) * 2.75); x++) {
            final i = (y * wide + x) * 4;
            if (d[i] > 120 && d[i + 1] < 120) {
              sx += x + 0.5;
              sy += y + 0.5;
              n++;
            }
          }
        }
        return n == 0 ? (-1.0, -1.0) : (sx / n / 2.75 - near.dx, sy / n / 2.75 - near.dy);
      }

      for (var i = 0; i < 80; i++) {
        await t.pump(const Duration(milliseconds: 16));
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }
      debugPrint('with ${engine.drawingWith}');
      for (var i = 0; i < 40; i++) {
        final y = 48.8640 + (i < 20 ? i : 40 - i) * 0.00009;
        map.camera = VmapCamera(center: LatLng(y, 2.3400), zoom: 15.59, pitch: 52, padding: pad);
        await t.pump(const Duration(milliseconds: 8));
        await Future<void>.delayed(const Duration(milliseconds: 4));
        final line = StringBuffer('$i ');
        await look();
        for (final p in pts) {
          final want = map.toScreen(LatLng(p[1], p[0]));
          if (want == null) continue;
          final (gx, gy) = corner(want);
          final (rx, ry) = red(want);
          line.write('| ${want.dy.toStringAsFixed(1)} land ${gx.toStringAsFixed(1)},${gy.toStringAsFixed(1)} chip ${rx.toStringAsFixed(1)},${ry.toStringAsFixed(1)} ');
        }
        debugPrint('$line');
      }
      await t.pumpWidget(const SizedBox());
      engine.dispose();
    });
  }, timeout: const Timeout(Duration(minutes: 2)));
}
