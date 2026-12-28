import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/map/gl/gl.dart';
import 'package:navigo/map/map_engine.dart';
import 'package:navigo/map/nav_cam.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _empty = '{"version":8,"sources":{},"layers":'
    '[{"id":"bg","type":"background","paint":{"background-color":"#101010"}}]}';

/// The camera runs along the route between the fixes and lets go for a finger.
void main() {
  testWidgets('follows the road until a finger takes over', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(() async {
      final engine = MapEngine();
      final state = AppState();
      var released = 0;
      final cam =
          NavCam(over: engine.over, view: () => engine.view, onReleased: () => released++);
      await t.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: MapLibreMap(
          styleString: _empty,
          initialCameraPosition: const CameraPosition(target: LatLng(48.8600, 2.3400), zoom: 14),
          onMapCreated: engine.attach,
          onStyleLoadedCallback: () => engine.onStyleLoaded(state),
        ),
      ));
      Future<void> rest(int ms) async {
        for (var i = 0; i < ms ~/ 16; i++) {
          await t.pump(const Duration(milliseconds: 16));
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
      }

      await rest(1500);
      final puck = engine.over.pictures.keys.firstWhere((k) => k.contains('nav-puck'));
      final line = [for (var i = 0; i <= 40; i++) [48.8600 + i * 0.0005, 2.3400]];
      await cam.start(puck, line);
      expect(cam.live, isTrue);
      await cam.follow(true);
      final view = engine.view!.map;
      final at = <double>[];
      for (var s = 0; s < 6; s++) {
        await cam.fix(
            onRoute: true, s: s * 14.0, lat: 48.8600 + s * 14 / 111320, lon: 2.3400,
            speed: 14, bearing: 0, zoom: 17, tilt: 50);
        for (var i = 0; i < 6; i++) {
          await rest(160);
          at.add(view.camera.center.latitude);
        }
      }
      expect(cam.following, isTrue);
      expect(released, 0);
      expect(view.camera.zoom, closeTo(17, 0.3));
      expect(view.camera.pitch, closeTo(50, 3));
      // Forward all the time, in even steps.
      final steps = [for (var i = 13; i < at.length; i++) (at[i] - at[i - 1]) * 111320];
      debugPrint('steps ${steps.map((s) => s.toStringAsFixed(1)).toList()}');
      expect(steps.every((s) => s > 0.3 && s < 7), isTrue);

      final g = await t.startGesture(const Offset(400, 300));
      for (var i = 0; i < 12; i++) {
        await g.moveBy(const Offset(9, 6));
        await rest(32);
      }
      await g.up();
      await rest(200);
      expect(cam.following, isFalse);
      expect(released, 1);
      await cam.stop();
      cam.dispose();
      await t.pumpWidget(const SizedBox());
      await rest(100);
    });
  });
}
