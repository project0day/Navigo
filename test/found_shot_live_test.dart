import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/places/chargers.dart';
import 'package:navigo/places/french_places.dart';
import 'package:navigo/places/place_facts.dart';
import 'package:navigo/places/rentals.dart';
import 'package:navigo/ui/found_sheet.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The list of places found, with real answers, drawn to a file.
void main() {
  final out = Platform.environment['SHOT_OUT'];
  testWidgets('found', (t) async {
    late AppState st;
    late List<LuxPlace> l;
    final kind = Platform.environment['KIND'] ?? 'pharmacy';
    final name = Platform.environment['NAME'];
    HttpOverrides.global = null;
    await t.runAsync(() async {
      Future<ByteData> f(String k) =>
          File(Platform.environment[k]!).readAsBytes().then((b) => ByteData.view(b.buffer));
      await (FontLoader('packages/material_symbols_icons/MaterialSymbolsRounded')..addFont(f('FONT_ICONS'))).load();
      await (FontLoader('Roboto')..addFont(f('FONT_TEXT'))).load();
      SharedPreferences.setMockInitialValues({'lux.lang': 'ru'});
      st = AppState();
      while (!st.loaded) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      l = name != null
          ? await FrenchPlaces.I.named(name, 45.7640, 4.8357)
          : Rentals.knows(kind)
              ? (await Rentals.I.near(kind, 45.7640, 4.8357))!
              : kind == 'charging'
                  ? (await Chargers.I.near(45.7640, 4.8357))!
                  : (await FrenchPlaces.I.near(kind, 45.7640, 4.8357))!;
      final w = Stopwatch()..start();
      await Future.wait([
        for (final p in l.take(6)) ...[
          PlaceFacts.address(p),
          PlaceFacts.picture(p).then((b) => debugPrint('${p.name}: ${b?.length} ${w.elapsedMilliseconds}ms')),
        ],
      ]);
    });
    await t.binding.setSurfaceSize(const Size(393, 873));
    final key = GlobalKey();
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: st,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
            fontFamily: 'Roboto', brightness: st.effectiveTheme.isDark ? Brightness.dark : Brightness.light),
        home: RepaintBoundary(
          key: key,
          child: Scaffold(
            body: FoundSheet(
              list: FoundList(kind, l, title: name),
              color: const Color(0xFFFF8C95),
              onClose: () {},
              onOpen: (_) {},
              onRoute: (_) {},
            ),
          ),
        ),
      ),
    ));
    await t.drag(find.byType(CustomScrollView), const Offset(0, -500));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 150));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    }
    await t.runAsync(() async {
      final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      await File(out!).writeAsBytes((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }, skip: out == null);
}
