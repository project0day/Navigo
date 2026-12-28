import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/core/strings.dart';
import 'package:navigo/ui/layers_sheet.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The sheet of layers with its switches, drawn to a file.
void main() {
  final out = Platform.environment['SHOT_OUT'];
  testWidgets('places and sights are switched and remembered', (t) async {
    SharedPreferences.setMockInitialValues({'lux.lang': 'ru'});
    t.view
      ..devicePixelRatio = 2.75
      ..physicalSize = const Size(1080, 2400);
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      for (final MapEntry(:key, :value) in Platform.environment.entries) {
        if (!key.startsWith('FONT_')) continue;
        await (FontLoader(key == 'FONT_ICONS'
                ? 'packages/material_symbols_icons/MaterialSymbolsRounded'
                : 'Roboto')
              ..addFont(File(value).readAsBytes().then((b) => ByteData.view(b.buffer))))
            .load();
      }
      final state = AppState();
      while (!state.loaded) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      S.current = const Locale('ru');
      final shot = GlobalKey();
      await t.pumpWidget(RepaintBoundary(
        key: shot,
        child: ChangeNotifierProvider.value(
          value: state,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: const Scaffold(backgroundColor: Color(0xFF10151D),
              body: SingleChildScrollView(
                  padding: EdgeInsets.all(18), child: LayersSheet(lat: 52.52, lon: 13.405)),
            ),
          ),
        ),
      ));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.bySemanticsLabel('Монументы'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect((state.chipsOn, state.sightsOn), (true, false));
      expect((await SharedPreferences.getInstance()).getBool('lux.sights'), isFalse);
      final box = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await (await box.toImage(pixelRatio: 1.2)).toByteData(format: ui.ImageByteFormat.png);
      File('$out/layers.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }, skip: out == null);
}
