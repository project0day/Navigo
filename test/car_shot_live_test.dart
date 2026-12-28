import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/map/poi_chips.dart';
import 'package:navigo/ui/car_sheet.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The car sheet and the hospital chip drawn to a file.
void main() {
  final out = Platform.environment['SHOT_OUT'];
  testWidgets('car', (t) async {
    late AppState st;
    late ui.Image chip;
    await t.runAsync(() async {
      Future<ByteData> f(String k) =>
          File(Platform.environment[k]!).readAsBytes().then((b) => ByteData.view(b.buffer));
      await (FontLoader('packages/material_symbols_icons/MaterialSymbolsRounded')
            ..addFont(f('FONT_ICONS')))
          .load();
      await (FontLoader('Roboto')..addFont(f('FONT_TEXT'))).load();
      SharedPreferences.setMockInitialValues({'lux.lang': 'ru'});
      st = AppState();
      while (!st.loaded) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await parkHere(st, (lat: 48.8566, lon: 2.3522, rough: true));
      await st.setSpot(st.spot!.copyWith(floor: -3, place: '401'));
      st.deviceHeading = 20;
      chip = await decodeImageFromList(await chosenPng('a-hospital', dark: false));
    });
    await t.binding.setSurfaceSize(const Size(393, 873));
    final key = GlobalKey();
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: st,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Roboto', brightness: st.effectiveTheme.isDark ? Brightness.dark : Brightness.light),
        home: RepaintBoundary(
          key: key,
          child: Scaffold(
            backgroundColor: st.effectiveTheme.surface,
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                CarView(
                    here: () => (lat: 48.8590, lon: 2.3560, rough: false),
                    onRoute: (_) {}),
                Row(children: [
                  CarButton(spot: st.spot, onTap: () {}),
                  const SizedBox(width: 12),
                  CarButton(spot: null, onTap: () {}),
                  const SizedBox(width: 12),
                  RawImage(image: chip, width: 76),
                ]),
              ]),
            ),
          ),
        ),
      ),
    ));
    await t.pump(const Duration(seconds: 1));
    await t.runAsync(() async {
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await (await b.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
      File('$out/car.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    await t.pumpWidget(const SizedBox());
  }, skip: out == null);
}
