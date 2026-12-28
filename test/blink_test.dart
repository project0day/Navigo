import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/gl/gl.dart';
import 'package:vmap/vmap.dart' show VmapImage;

void main() {
  for (final named in [false, true]) testWidgets('medallions stay up while the list grows and the map zooms, named $named', (t) async {
    t.view
      ..devicePixelRatio = 2.75
      ..physicalSize = const Size(1080, 2400);
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      MapLibreMapController? c;
      Map<String, dynamic> list(int n) => {
            'type': 'FeatureCollection',
            'features': [
              for (var i = 0; i < n; i++)
                {
                  'type': 'Feature',
                  'properties': {'icon': 'i$i', 'name': named ? 'Name $i' : '', 'w': i},
                  'geometry': {
                    'type': 'Point',
                    'coordinates': [2.3183 + 0.0061 * (i % 5) + 0.0003 * i, 48.8422 + 0.0053 * (i ~/ 5)],
                  },
                },
            ],
          };
      final rec = ui.PictureRecorder();
      Canvas(rec).drawCircle(const Offset(32, 32), 30, Paint()..color = const Color(0xFF884400));
      final img = await rec.endRecording().toImage(64, 64);
      await t.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: MapLibreMap(
          styleString: jsonEncode({
            'version': 8,
            'sources': <String, Object>{},
            'layers': [
              {'id': 'bg', 'type': 'background', 'paint': {'background-color': '#ffffff'}},
            ],
          }),
          initialCameraPosition: const CameraPosition(target: LatLng(48.85, 2.33), zoom: 12.2),
          onMapCreated: (m) => c = m,
          onStyleLoadedCallback: () async {
            for (var i = 0; i < 24; i++) {
              c!.addPicture('i$i', VmapImage(img, pixelRatio: 2.75));
            }
            await c!.addGeoJsonSource('sg', list(10));
            await c!.addSymbolLayer('sg', 'medals', const SymbolLayerProperties(
                  iconImage: ['get', 'icon'],
                  iconSize: ['interpolate', ['linear'], ['zoom'], 11.5, 1.2, 14, 1.6, 16, 2.1],
                  iconPadding: 4,
                  textField: ['get', 'name'],
                  textAnchor: 'top',
                  textOffset: ['literal', [0, 2]],
                  textOptional: true,
                  symbolSortKey: ['get', 'w'],
                ));
            c!.commit();
          },
        ),
      ));
      final low = <String, double>{};
      Future<void> run(int frames, void Function(int i)? each) async {
        for (var i = 0; i < frames; i++) {
          each?.call(i);
          await t.pump(const Duration(milliseconds: 16));
          await Future<void>.delayed(const Duration(milliseconds: 6));
          final best = <String, double>{};
          for (final l in c!.engine.debugLabels()) {
            final k = '${l['icon']}', o = l['opacity']! as double;
            if (o > (best[k] ?? 0)) best[k] = o;
          }
          for (final k in low.keys.toList()) {
            if ((best[k] ?? 0) < low[k]!) low[k] = best[k] ?? 0;
          }
        }
      }

      // Those the closer view still holds.
      bool inside(Map<String, Object?> l) =>
          ((l['x']! as double) * 360 - 180 - 2.33).abs() < 0.008 &&
          ((l['y']! as double) - 0.344052).abs() < 0.00004;
      Map<String, double> up() => {
            for (final l in c!.engine.debugLabels())
              if (l['opacity'] == 1.0 && inside(l)) '${l['icon']}': 1.0,
          };

      await run(250, null);

      low.addAll(up());
      expect(low, isNotEmpty);
      await c!.setGeoJsonSource('sg', list(12));
      await run(60, null);
      debugPrint('at ${c!.engine.debugLabels().take(1)}');
      debugPrint('list grew: $low');
      final grown = Map.of(low);
      low
        ..clear()
        ..addAll(up());
      final p = c!.map.camera;
      await run(140, (i) => c!.map.camera = p.copyWith(zoom: 12.2 + i * 0.01));
      debugPrint('zoom in: $low');
      final near = Map.of(low);
      low
        ..clear()
        ..addAll(up());
      await run(140, (i) => c!.map.camera = p.copyWith(zoom: 13.6 - i * 0.01));
      debugPrint('zoom out: $low');
      await t.pumpWidget(const SizedBox());
      expect(grown.values.every((o) => o > 0.99), isTrue, reason: 'list grew $grown');
      expect(near.isNotEmpty && near.values.every((o) => o > 0.99), isTrue, reason: 'zoom $near');
    });
  });
}
