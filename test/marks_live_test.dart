import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/sprites.dart';

/// The marks of the way drawn side by side to a file.
void main() {
  final out = Platform.environment['SHOT_OUT'];
  testWidgets('marks', (t) async {
    await t.runAsync(() async {
      await (FontLoader('packages/material_symbols_icons/MaterialSymbolsRounded')
            ..addFont(File(Platform.environment['FONT_ICONS']!)
                .readAsBytes()
                .then((b) => ByteData.view(b.buffer))))
          .load();
      final all = <String, Uint8List>{};
      await registerSprites((n, b) async => all[n] = b, const Color(0xFF3D8BFF));
      final rec = ui.PictureRecorder();
      final c = Canvas(rec)
        ..drawRect(const Rect.fromLTWH(0, 0, 900, 200), Paint()..color = const Color(0xFF1F1F23))
        ..drawRect(const Rect.fromLTWH(0, 200, 900, 200), Paint()..color = const Color(0xFFF1EEE8));
      for (final y in [30.0, 230.0]) {
        var x = 20.0;
        for (final n in ['lux-pin-start', 'lux-pin-finish', 'lux-pin-drop', 'lux-home', 'nav-puck-arrow', 'nav-puck-car']) {
          final img = await decodeImageFromList(all[n]!);
          c.drawImage(img, Offset(x, y), Paint());
          x += img.width + 24;
        }
      }
      final png = await (await rec.endRecording().toImage(900, 400)).toByteData(format: ui.ImageByteFormat.png);
      File('$out/marks.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }, skip: out == null);
}
