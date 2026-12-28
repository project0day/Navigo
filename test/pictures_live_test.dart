// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/carto/amber_style.dart';
import 'package:navigo/map/poi_chips.dart';
import 'package:vmap/vmap.dart';

/// A picture added to the map must not disturb the chips already on it.
/// Needs the network, so it runs on request only.
void main() {
  final cache = Platform.environment['TILE_CACHE'];
  testWidgets('a new picture leaves the chips alone', (t) async {
    HttpOverrides.global = null;
    t.view
      ..devicePixelRatio = 2.75
      ..physicalSize = const Size(1080, 2400);
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      final images = {...await chipImages()};
      final engine = VmapEngine(
        style: VmapStyle.json(amberStyle(lang: 'ru')),
        network: VmapNetworkOptions(cacheDirectory: cache, userAgent: 'nav/1.0'),
      );
      engine.setImages(Map.of(images));
      final map = VmapController(
          const VmapCamera(center: LatLng(48.8640, 2.3400), zoom: 16));
      final shot = GlobalKey();
      Future<Uint8List> look() async {
        final box = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await box.toImage(pixelRatio: 1);
        final data = await img.toByteData();
        img.dispose();
        return data!.buffer.asUint8List();
      }

      await t.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(key: shot, child: Vmap(controller: map, engine: engine)),
      ));
      Future<void> frame() async {
        await t.pump(const Duration(milliseconds: 8));
        await Future<void>.delayed(const Duration(milliseconds: 8));
      }

      final w = Stopwatch()..start();
      while (w.elapsedMilliseconds < 3000) {
        await frame();
      }
      int apart(Uint8List a, Uint8List b) {
        var off = 0;
        for (var p = 0; p < a.length; p += 4) {
          if ((a[p] - b[p]).abs() + (a[p + 1] - b[p + 1]).abs() > 40) off++;
        }
        return off;
      }

      // The map is left to load and to come to rest first.
      var before = await look(), calm = 0;
      while (calm < 3 && w.elapsedMilliseconds < 25000) {
        for (var k = 0; k < 40; k++) {
          await frame();
        }
        final now = await look();
        calm = apart(now, before) == 0 ? calm + 1 : 0;
        before = now;
      }
      debugPrint('at rest after ${w.elapsedMilliseconds} ms, $calm');
      final line = StringBuffer();
      var spoiled = 0, frames = 0, most = 0, worst = 0;
      for (var i = 0; i < 8; i++) {
        final rec = ui.PictureRecorder();
        Canvas(rec).drawCircle(const Offset(64, 64), 60, Paint());
        images['photo-$i'] =
            VmapImage(await rec.endRecording().toImage(128, 128), pixelRatio: 2.75);
        engine.setImages(Map.of(images));
        for (var k = 0; k < 16; k++) {
          final f = Stopwatch()..start();
          await t.pump(const Duration(milliseconds: 8));
          if (f.elapsedMicroseconds > worst) worst = f.elapsedMicroseconds;
          final now = await look();
          final off = apart(now, before);
          frames++;
          line.write('$off ');
          if (off > 60) spoiled++;
          if (off > most) most = off;
        }
      }
      debugPrint('points off by frame $line');
      debugPrint('with ${engine.drawingWith}: spoiled $spoiled of $frames frames, '
          'at worst $most points, longest frame ${worst / 1000} ms');
      if (Platform.environment['SHOT_OUT'] case final out?) {
        final box = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final png = await (await box.toImage(pixelRatio: 1.4)).toByteData(format: ui.ImageByteFormat.png);
        File('$out/pictures.png').writeAsBytesSync(png!.buffer.asUint8List());
      }
      expect(spoiled, 0);
      await t.pumpWidget(const SizedBox());
      engine.dispose();
    });
  }, skip: cache == null, timeout: const Timeout(Duration(minutes: 2)));
}
