/// Borders and names of countries for the globe.
library;

import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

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

  /// Ends of border pieces: x, y, z on the unit sphere, two points a piece.
  final Float32List borders;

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
    final out = Float32List(pieces * 6);
    var k = 0;
    const d = math.pi / 180 / 50;
    void put(num lon, num lat) {
      final c = math.cos(lat * d);
      out[k++] = c * math.cos(lon * d);
      out[k++] = c * math.sin(lon * d);
      out[k++] = math.sin(lat * d);
    }

    for (final r in rings) {
      for (var i = 0; i + 3 < r.length; i += 2) {
        put(r[i] as num, r[i + 1] as num);
        put(r[i + 2] as num, r[i + 3] as num);
      }
    }
    return World(countries, out);
  }
}
