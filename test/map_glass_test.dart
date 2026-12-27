import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/map_glass.dart';

void main() {
  testWidgets('glass shows the map that lies behind it', (tester) async {
    MapGlass.on.value = true;
    // Left half red, right half blue.
    final px = Uint8List(8 * 4 * 4);
    for (var i = 0; i < 32; i++) {
      px[i * 4 + (i % 8 < 4 ? 0 : 2)] = 255;
      px[i * 4 + 3] = 255;
    }
    await tester.runAsync(() async {
      MapGlass.I.take({'w': 8, 'h': 4, 'px': px});
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    expect(MapGlass.I.value?.width, 8);
    await tester.pumpWidget(const MaterialApp(
      home: Stack(children: [
        Positioned(
            right: 20,
            top: 40,
            child: GlassPane(
                bare: Colors.white, child: SizedBox(width: 60, height: 60))),
      ]),
    ));
    expect(
      tester.renderObject(find.byType(GlassPane)),
      paints
        ..something((name, args) {
          if (name != #drawImageRect) return false;
          final src = args[1] as Rect;
          return src.left > 4 && src.right < 8.01 && src.width < 1;
        }),
    );
  });
}
