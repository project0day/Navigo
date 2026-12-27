/// Borders and names of countries for the globe.
library;

import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;

class Country {
  const Country(this.lat, this.lon, this.rank, this.from, this.names);
  final double lat, lon;

  /// Size class, small numbers are big countries.
  final int rank;

  /// Web map zoom the name shows from.
  final double from;

  /// ru, en, fr, es, de.
  final List<String> names;

  String name(String lang) =>
      names[math.max(0, const ['ru', 'en', 'fr', 'es', 'de'].indexOf(lang))];
}

class World {
  const World(this.countries, this.borders);

  /// The most important first.
  final List<Country> countries;

  /// Ends of border pieces: longitude, latitude, two points a piece.
  final Float32List borders;

  /// The borders inside a box of degrees as white lines on nothing.
  ui.Image draw((double, double, double, double) box, int width, int height,
      double stroke) {
    final (west, south, east, north) = box;
    final kx = width / (east - west), ky = height / (north - south);
    final b = borders, out = Float32List(borders.length);
    var n = 0;
    for (var i = 0; i < b.length; i += 4) {
      final x = b[i], y = b[i + 1], x2 = b[i + 2], y2 = b[i + 3];
      if (x < west && x2 < west || x > east && x2 > east ||
          y < south && y2 < south || y > north && y2 > north) {
        continue;
      }
      out[n++] = (x - west) * kx;
      out[n++] = (north - y) * ky;
      out[n++] = (x2 - west) * kx;
      out[n++] = (north - y2) * ky;
    }
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawRawPoints(
      ui.PointMode.lines,
      Float32List.sublistView(out, 0, n),
      ui.Paint()
        ..color = const ui.Color(0xFFFFFFFF)
        ..strokeCap = ui.StrokeCap.round
        ..strokeWidth = stroke,
    );
    final pic = rec.endRecording();
    final img = pic.toImageSync(width, height);
    pic.dispose();
    return img;
  }

  static Future<World>? _all;
  static Future<World> load() => _all ??= () async {
        final b = await rootBundle.load('assets/sky/countries.gz');
        final bytes = b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes);
        return Isolate.run(() => read(bytes));
      }();

  static World read(Uint8List packed) {
    final j = jsonDecode(utf8.decode(gzip.decode(packed))) as Map;
    final countries = [
      for (final n in (j['n'] as List).cast<List>())
        Country(
          (n[1] as num).toDouble(),
          (n[0] as num).toDouble(),
          n[2] as int,
          (n[3] as num).toDouble(),
          n.sublist(4).cast<String>(),
        ),
    ]..sort((a, b) =>
        a.from != b.from ? a.from.compareTo(b.from) : a.rank - b.rank);
    final rings = (j['l'] as List).cast<List>();
    var pieces = 0;
    for (final r in rings) {
      pieces += r.length ~/ 2 - 1;
    }
    final out = Float32List(pieces * 4);
    var k = 0;
    for (final r in rings) {
      for (var i = 0; i + 3 < r.length; i += 2) {
        for (var m = 0; m < 4; m++) {
          out[k++] = (r[i + m] as num) / 50;
        }
      }
    }
    return World(countries, out);
  }
}
