import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/app_shell.dart';
import 'package:navigo/map/gl/gl.dart';
import 'package:navigo/map/gl/map_view.dart' show tileFolder;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The whole app over the live map: opens, searches a place, changes looks.
/// Needs the network, so it runs on request only.
void main() {
  final cache = Platform.environment['TILE_CACHE'];
  final out = Platform.environment['SHOT_OUT'];
  testWidgets('the app stands on the map', (t) async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'lux.lang': 'ru'});
    t.view
      ..devicePixelRatio = 2.75
      ..physicalSize = const Size(1080, 2400);
    addTearDown(t.view.reset);
    // No position on the desk.
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/geolocator'),
        (call) async => call.method == 'isLocationServiceEnabled' ? false : null);
    final wrong = <String>{};
    final was = FlutterError.onError;
    FlutterError.onError = (d) => wrong.add(
        '${d.exceptionAsString().split('\n').take(4).join(' ')} @ ${'${d.stack}'.split('\n').where((l) => l.contains('navigo/')).take(4).join(' | ')}');
    await t.runAsync(() async {
      for (final MapEntry(:key, :value) in Platform.environment.entries) {
        if (!key.startsWith('FONT_')) continue;
        for (final name in key == 'FONT_ICONS'
            ? ['packages/material_symbols_icons/MaterialSymbolsRounded']
            : ['Roboto']) {
          await (FontLoader(name)
                ..addFont(File(value).readAsBytes().then((b) => ByteData.view(b.buffer))))
              .load();
        }
      }
      tileFolder = cache;
      final state = AppState();
      while (!state.loaded) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final shot = GlobalKey();
      await t.pumpWidget(RepaintBoundary(
        key: shot,
        child: ChangeNotifierProvider.value(value: state, child: const NavigoApp()),
      ));
      Future<void> rest(int ms) async {
        final w = Stopwatch()..start();
        while (w.elapsedMilliseconds < ms) {
          await t.pump(const Duration(milliseconds: 16));
          await Future<void>.delayed(const Duration(milliseconds: 16));
        }
      }

      Future<void> picture(String name) async {
        if (out == null) return;
        final box = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await box.toImage(pixelRatio: 1.4);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$out/home-$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      }

      await rest(9000);
      await picture('open');
      final c = MapLibreMapController.live!;
      debugPrint('labels ${c.engine.debugLabels().length} ${c.engine.error}');
      // A place on the map opens its card.
      final icon = c.engine.debugLabels().where((l) =>
          l['icon_shown'] == true && '${l['text']}'.isNotEmpty && '${l['layer']}'.startsWith('poi'));
      debugPrint('icons ${icon.length} ${icon.take(1).toList()}');
      await t.tapAt(const Offset(196, 420));
      for (var i = 1; i <= 5; i++) {
        await rest(2000);
        await picture('tap$i');
        final all = c.engine.debugLabels();
        debugPrint('tap $i labels ${all.length} icons ${all.where((l) => l['icon_shown'] == true).length} '
            'text ${all.where((l) => l['text_shown'] == true).length} hidden ${c.engine.hidden.length} muted ${c.engine.muted}');
      }
      await state.setMapStyle(MapStyle.light);
      await rest(6000);
      await picture('light');
      await t.pumpWidget(const SizedBox());
      await rest(300);
    });
    FlutterError.onError = was;
    wrong.take(20).forEach(debugPrint);
    t.takeException();
    expect(wrong, isEmpty);
  }, skip: cache == null, timeout: const Timeout(Duration(minutes: 2)));
}
