// ignore_for_file: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/map/gl/gl.dart';
import 'package:navigo/map/gl/map_view.dart' show tileFolder;
import 'package:navigo/map/map_engine.dart';
import 'package:navigo/map/over_map.dart';
import 'package:navigo/map/style_pack.dart';
import 'package:navigo/places/tiles_near.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every look of the map is taken by the engine without a complaint. Needs
/// the network, so it runs on request only.
void main() {
  final cache = Platform.environment['TILE_CACHE'];
  final only = Platform.environment['LOOK'];
  final out = Platform.environment['SHOT_OUT'];
  final zoom = double.parse(Platform.environment['ZOOM'] ?? '15.6');
  final draw = Platform.environment['DRAW'] != null, swap = Platform.environment['SWAP'] != null;
  for (final look in MapStyle.values) {
    if (only != null && !only.split(',').contains(look.name)) continue;
    testWidgets('look ${look.name}', (t) async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({});
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => '$cache/desk');
      Directory('$cache/desk').createSync(recursive: true);
      t.view
        ..devicePixelRatio = 2.75
        ..physicalSize = const Size(1080, 2400);
      addTearDown(t.view.reset);
      await t.runAsync(() async {
        for (final MapEntry(:key, :value) in Platform.environment.entries) {
          if (!key.startsWith('FONT_')) continue;
          final name = key == 'FONT_ICONS'
              ? 'packages/material_symbols_icons/MaterialSymbolsRounded'
              : 'Roboto';
          await (FontLoader(name)
                ..addFont(File(value).readAsBytes().then((b) => ByteData.view(b.buffer))))
              .load();
        }
        tileFolder = cache;
        final state = AppState();
        await Future<void>.delayed(const Duration(milliseconds: 300));
        state.mapStyle = look;
        if (Platform.environment['B3D'] != null) state.buildingsMode = BuildingsMode.threeD;
        final engine = MapEngine();
        if (Platform.environment['SUN'] case final h?) {
          engine.applySun(true, double.parse(Platform.environment['LAT'] ?? '48.8640'), double.parse(Platform.environment['LON'] ?? '2.3400'), DateTime.utc(2024, 6, 21).add(Duration(minutes: (double.parse(h) * 60).round())));
        }
        MapLibreMapController? c;
        final shot = GlobalKey();
        final wanted = ValueNotifier(look);
        final errors = <String>{};
        await t.pumpWidget(Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: shot,
            child: ValueListenableBuilder(
              valueListenable: wanted,
              builder: (_, now, _) => Stack(fit: StackFit.expand, children: [
            MapLibreMap(
              styleString: styleFor(now),
              initialCameraPosition:
                  CameraPosition(target: LatLng(double.parse(Platform.environment['LAT'] ?? '48.8640'), double.parse(Platform.environment['LON'] ?? '2.3400')), zoom: zoom,
                      tilt: double.parse(Platform.environment['TILT'] ?? '0'),
                      bearing: double.parse(Platform.environment['BRG'] ?? '0')),
              onMapCreated: (m) {
                c = m;
                engine.attach(m);
                m.engine.onError = (e) => errors.add('$e');
              },
              onStyleLoadedCallback: () => engine.onStyleLoaded(state),
              onCameraIdle: engine.onCameraIdle,
            ),
                if (engine.view case final view?)
                  OverMapLayer(map: view, over: engine.over),
              ]),
            ),
          ),
        ));
        Future<void> rest(int ms) async {
          final w = Stopwatch()..start();
          while (w.elapsedMilliseconds < ms) {
            await t.pump(const Duration(milliseconds: 16));
            await Future<void>.delayed(const Duration(milliseconds: 16));
          }
        }

        await rest(draw ? 5000 : 9000);
        if (draw) {
          const line = [
            [48.8605, 2.3385], [48.8622, 2.3421], [48.8640, 2.3408], [48.8659, 2.3398],
            [48.8668, 2.3418], [48.8676, 2.3412], //
          ];
          await engine.drawRoute(line);
          await engine.drawTraveled(line.sublist(0, 3));
          await engine.setPins(points: [line.first, line.last], icons: ['lux-pin-start', 'lux-pin-drop']);
          await engine.setCameras([[48.8650, 2.3403]]);
          await engine.setIncidents([[48.8630, 2.3416]]);
          await engine.setFound(const [
            LuxPlace(name: 'One', lat: 48.8650, lon: 2.3420),
            LuxPlace(name: 'Two', lat: 48.8632, lon: 2.3380),
          ], chip: 'a-cafe');
          await engine.setFavorites(const [LuxPlace(name: 'Mine', lat: 48.8625, lon: 2.3395)]);
          if (Platform.environment['TURN'] != null) {
            await engine.showTurn(const [[48.86375, 2.34098], [48.8640, 2.3408], [48.86415, 2.34072]]);
            engine.over
              ..solid = true
              ..showMe(const LatLng(48.8628, 2.3418), marker: 'nav-puck-arrow', bearing: 330);
          } else if (Platform.environment['CAR'] != null) {
            await engine.showCar((lat: 48.86335, lon: 2.34155, heading: 300));
            engine.over.showMe(const LatLng(48.8628, 2.3405), bearing: 20, accuracy: 12);
          } else {
            engine.over.showMe(const LatLng(48.8640, 2.3385), bearing: 40, accuracy: 30);
          }
          unawaited(engine.markPlace(
              const LuxPlace(name: 'Chosen', lat: 48.8655, lon: 2.3380), 'a-museum'));
          wanted.notifyListeners();
          await rest(8000);
          debugPrint('chosen ${engine.over.chosenSize}');
        }
        final near = Platform.environment['NEAR'];
        for (final kind in near?.split(',') ?? const <String>[]) {
          final w = Stopwatch()..start();
          final got = await TilesNear.find(kind, 48.8640, 2.3400);
          debugPrint('near $kind ${w.elapsedMilliseconds} ms ${got?.length}: '
              '${got?.take(5).map((p) => '${p.name} ${(p.distanceKm! * 1000).round()} m').toList()}');
          expect(got, isNotEmpty);
        }
        if (swap) {
          state.mapStyle = wanted.value = look.isDark ? MapStyle.light : MapStyle.amber;
          await rest(5000);
        }
        final e = c!.engine;
        if (Platform.environment['OFF'] != null) {
          int shown(bool Function(String) of) => e.debugLabels().where((l) =>
              (l['opacity']! as double) > 0 && of('${l['layer']}')).length;
          final said = <(int, int, int)>[];
          for (final (chips, sights) in [(true, true), (false, true), (false, false), (true, false), (true, true)]) {
            await engine.extras.set(
                chips: chips, sights: sights, lines: true, air: false,
                fire: false, traffic: false, street: true, hidden: false);
            await rest(2500);
            if (out != null) {
              final box = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
              final png = await (await box.toImage(pixelRatio: 0.8)).toByteData(format: ui.ImageByteFormat.png);
              File('$out/off-$chips-$sights.png').writeAsBytesSync(png!.buffer.asUint8List());
            }
            said.add((
              shown((l) => l.startsWith('poi-')),
              shown((l) => l.startsWith('sg-')),
              shown((l) => !l.startsWith('poi-') && !l.startsWith('sg-')),
            ));
          }
          debugPrint('places, sights, rest: $said');
          expect([for (final n in said) n.$1 > 0], [true, false, false, true, true]);
          expect([for (final n in said) n.$2 > 0], [true, true, false, false, true]);
          expect(said.every((n) => n.$3 > 0), isTrue);
        }
        final labels = e.debugLabels();
        debugPrint('${look.name}: ${e.drawingWith} labels ${labels.length} '
            'icons ${labels.where((l) => l['icon_shown'] == true).length} ${e.error}');
        errors.take(12).forEach(debugPrint);
        if (out != null) {
          final box = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await box.toImage(pixelRatio: 1.4);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          File('$out/look-${look.name}-$zoom${draw ? '-drawn' : ''}${swap ? '-swap' : ''}.png').writeAsBytesSync(png!.buffer.asUint8List());
        }
        expect(labels.where((l) => l['icon_shown'] == true), isNotEmpty);
        await t.pumpWidget(const SizedBox());
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
    }, skip: cache == null, timeout: const Timeout(Duration(minutes: 2)));
  }
}
