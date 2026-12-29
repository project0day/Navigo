import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/core/journal.dart';
import 'package:navigo/route/nav_session.dart' show NavFix;
import 'package:navigo/ui/trip_parts.dart';
import 'package:navigo/ui/trips_page.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The trips page with made-up trips around Berlin and Paris, drawn to files.
void main() {
  final out = Platform.environment['SHOT_OUT'];
  testWidgets('trips', (t) async {
    late AppState st;
    final dir = Directory.systemTemp.createTempSync('trips');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => dir.path);
    await t.runAsync(() async {
      Future<ByteData> f(String k) =>
          File(Platform.environment[k]!).readAsBytes().then((b) => ByteData.view(b.buffer));
      await (FontLoader('packages/material_symbols_icons/MaterialSymbolsRounded')..addFont(f('FONT_ICONS'))).load();
      await (FontLoader('Roboto')..addFont(f('FONT_TEXT'))).load();
      SharedPreferences.setMockInitialValues(
          {'lux.lang': Platform.environment['LANG_UI'] ?? 'ru', 'lux.theme': Platform.environment['LOOK'] ?? 'night'});
      st = AppState();
      while (!st.loaded) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Journal.I.load();
      final now = DateTime.now();
      final rnd = math.Random(4);
      Future<void> drive(DateTime at, List<double> a, List<double> b, String to,
          {TravelMode mode = TravelMode.car, Map<String, double>? c, Map<String, double>? g}) async {
        Journal.I.begin(mode, to);
        final n = 160;
        final bend = (rnd.nextDouble() - 0.5) * 0.25;
        for (var i = 0; i <= n; i++) {
          final f = i / n;
          final lat = a[0] + (b[0] - a[0]) * f + math.sin(f * math.pi) * bend * (b[1] - a[1]) + math.sin(f * 19) * 0.002;
          final lon = a[1] + (b[1] - a[1]) * f - math.sin(f * math.pi) * bend * (b[0] - a[0]);
          Journal.I.add(NavFix(lat: lat, lon: lon, time: at.add(Duration(seconds: i * 30)), speed: 22, accuracy: 5));
        }

        final tr = await Journal.I.finish();
        if (tr != null) {
          tr.placed = true;
          tr.countries.addAll(c ?? {'DE': tr.meters});
          tr.cities.addAll(g ?? {});
        }
      }
      final berlin = [52.520, 13.405], potsdam = [52.396, 13.058], leipzig = [51.340, 12.375];
      final paris = [48.857, 2.352], lyon = [45.764, 4.836], brussels = [50.850, 4.352];
      await drive(DateTime(now.year, now.month - 7, 4, 9), paris, brussels, 'Grand-Place',
          c: {'FR': 220000, 'BE': 90000}, g: {'FR|Paris': 30000, 'BE|Bruxelles': 20000});
      await drive(DateTime(now.year, now.month - 4, 12, 7), berlin, leipzig, 'Leipzig Hbf',
          g: {'DE|Berlin': 25000, 'DE|Leipzig': 15000});
      await drive(DateTime(now.year, now.month - 2, 2, 23), paris, lyon, 'Place Bellecour',
          c: {'FR': 470000}, g: {'FR|Lyon': 18000, 'FR|Paris': 20000});
      await drive(DateTime(now.year, now.month - 1, 20, 18), berlin, potsdam, 'Sanssouci',
          g: {'DE|Potsdam': 9000, 'DE|Berlin': 18000});
      await drive(DateTime(now.year, now.month, 1, 8), potsdam, berlin, 'Alexanderplatz',
          g: {'DE|Berlin': 18000, 'DE|Potsdam': 6000});
      await drive(DateTime(now.year, now.month, 3, 5, 50), berlin, [52.45, 13.55], 'Treptower Park',
          mode: TravelMode.bike, g: {'DE|Berlin': 11000});
      Journal.I.names.addAll({'DE': 'Германия', 'FR': 'Франция', 'BE': 'Бельгия'});
    });
    await t.binding.setSurfaceSize(const Size(393, 873));
    Future<void> shot(Widget page, String name, double scroll) async {
      final key = GlobalKey();
      await t.pumpWidget(ChangeNotifierProvider.value(
        value: st,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
              fontFamily: 'Roboto', brightness: st.effectiveTheme.isDark ? Brightness.dark : Brightness.light),
          home: RepaintBoundary(key: key, child: page),
        ),
      ));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 150));
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      }
      if (scroll > 0) {
        await t.drag(find.byType(ListView).first, Offset(0, -scroll));
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 150));
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        }
      }
      await t.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.5);
        await File('$out-$name.png')
            .writeAsBytes((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    }

    await shot(const TripsPage(price: 1.8), 'a', 0);
    await shot(const TripsPage(price: 1.8), 'b', 760);
    await shot(const TripsPage(price: 1.8), 'c', 1500);
    await shot(const TripsPage(price: 1.8), 'd', 2400);
    await shot(TripPage(trip: Journal.I.trips[2]), 'e', 0);
  });
}
