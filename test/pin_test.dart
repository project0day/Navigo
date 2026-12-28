import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/map/gl/gl.dart';
import 'package:navigo/map/map_engine.dart';
import 'package:navigo/map/over_map.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _empty = '{"version":8,"sources":{},"layers":'
    '[{"id":"bg","type":"background","paint":{"background-color":"#101010"}}]}';

/// The tip of the finish pin stays on its point at any zoom and tilt.
void main() {
  testWidgets('the finish pin stays put', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(() async {
      final engine = MapEngine();
      final state = AppState();
      final shot = GlobalKey();
      final up = ValueNotifier(false);
      await t.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(key: shot, child: Stack(fit: StackFit.expand, children: [MapLibreMap(
          styleString: _empty,
          initialCameraPosition: const CameraPosition(target: LatLng(48.8600, 2.3400), zoom: 15),
          onMapCreated: (c) {
            engine.attach(c);
            up.value = true;
          },
          onStyleLoadedCallback: () => engine.onStyleLoaded(state),
        ), ValueListenableBuilder(valueListenable: up, builder: (_, on, _) => !on ? const SizedBox() : MediaQuery(data: const MediaQueryData(devicePixelRatio: 3), child: OverMapLayer(map: engine.view!, over: engine.over)))])),
      ));
      Future<void> rest(int ms) async {
        for (var i = 0; i < ms ~/ 16; i++) {
          await t.pump(const Duration(milliseconds: 16));
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
      }

      await rest(1500);
      const at = LatLng(48.8612, 2.3415);
      await engine.setPins(points: [[at.latitude, at.longitude]], icons: ['lux-pin-finish']);
      await rest(800);
      final map = engine.view!.map;
      Future<(double, double)> tip() async {
        final box = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await box.toImage(pixelRatio: 2);
        final b = (await img.toByteData())!.buffer.asUint8List();
        // The lowest reddish pixel row of the pin.
        var low = -1, sum = 0, n = 0;
        for (var y = img.height - 1; y >= 0 && low < 0; y--) {
          for (var x = 0; x < img.width; x++) {
            final i = (y * img.width + x) * 4;
            if (b[i] > 60 && b[i] > b[i + 2] + 25) { low = y; sum += x; n++; }
          }
        }
        return (n == 0 ? -1.0 : sum / n / 2, low / 2);
      }

      for (final pitch in [0.0, 50.0]) {
        for (var z = 13.0; z <= 17.6; z += 0.35) {
          map.camera = map.camera.copyWith(zoom: z, pitch: pitch);
          await rest(48);
          final p = map.toScreen(at)!;
          final (x, y) = await tip();
          await rest(900);
          final (x2, y2) = await tip();
          if (x > 0) expect((x - p.dx).abs() < 1.5 && (x2 - p.dx).abs() < 1.5 && (y - y2).abs() < 1, isTrue);
          debugPrint('pitch $pitch z ${z.toStringAsFixed(2)} off at once '
              '${(x - p.dx).toStringAsFixed(1)},${(y - p.dy).toStringAsFixed(1)} rested '
              '${(x2 - p.dx).toStringAsFixed(1)},${(y2 - p.dy).toStringAsFixed(1)}');
        }
      }
      await t.pumpWidget(const SizedBox());
      await rest(100);
    });
  }, timeout: const Timeout(Duration(minutes: 2)));
}
