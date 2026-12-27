/// The list of fixed cameras the French ministry of the interior publishes.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../core/dlog.dart';
import '../core/geo_math.dart';
import 'speed_cameras.dart';

class OfficialRadars {
  OfficialRadars._();
  static final OfficialRadars I = OfficialRadars._();

  static const _set =
      'https://www.data.gouv.fr/api/1/datasets/liste-des-radars-fixes-en-france/';
  static const _ua = {'User-Agent': 'nav/1.0'};
  static const _fewest = 2000;

  final Map<(int, int), List<SpeedCam>> _cells = {};

  File _file(String name) => File(
      '${CameraStore.documentsDir ?? Directory.systemTemp.path}/$name');
  File get _list => _file('radars_fr.csv');
  File get _from => _file('radars_fr.txt');

  static (int, int) _key(double lat, double lon) =>
      ((lat * 10).floor(), (lon * 10).floor());

  void use(List<SpeedCam> all) {
    _cells.clear();
    for (final c in all) {
      (_cells[_key(c.lat, c.lon)] ??= []).add(c);
    }
  }

  Future<void> load() async {
    try {
      var all = const <SpeedCam>[];
      if (await _list.exists()) all = await _read(await _list.readAsBytes());
      if (all.length < _fewest) {
        final d = await rootBundle.load('assets/radars/fr.csv');
        all = await _read(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes));
      }
      use(all);
    } catch (e) {
      DLog.w('cams', 'official list $e');
    }
  }

  static Future<List<SpeedCam>> _read(Uint8List b) =>
      Isolate.run(() => parse(latin1.decode(b)));

  /// Number; type; since; limit; latitude; longitude.
  static List<SpeedCam> parse(String csv) {
    final out = <SpeedCam>[];
    for (final l in const LineSplitter().convert(csv).skip(1)) {
      final f = [for (final v in l.split(';')) v.trim()];
      if (f.length < 6) continue;
      final lat = double.tryParse(f[4].replaceAll('+', '')),
          lon = double.tryParse(f[5].replaceAll('+', ''));
      if (lat == null || lon == null || lat == 0) continue;
      out.add(SpeedCam(
        lat: lat,
        lon: lon,
        maxspeed: int.tryParse(f[3]),
        kind: switch (f[1]) {
          'ETFR' || 'ETPN' => CamKind.redLight,
          'ETVM' => CamKind.average,
          _ => CamKind.speed,
        },
        rough: math.min(_digits(f[4]), _digits(f[5])) < 4,
      ));
    }
    return out;
  }

  static int _digits(String v) => v.length - 1 - v.lastIndexOf('.');

  /// Those within [box] that [known] does not have.
  List<SpeedCam> missing(
      List<SpeedCam> known, (double, double, double, double) box) {
    final (s, w, n, e) = box;
    final out = <SpeedCam>[];
    for (var y = (s * 10).floor(); y <= (n * 10).floor(); y++) {
      for (var x = (w * 10).floor(); x <= (e * 10).floor(); x++) {
        for (final c in _cells[(y, x)] ?? const <SpeedCam>[]) {
          final red = c.kind == CamKind.redLight;
          final twin = known.any((k) =>
              (k.kind == CamKind.redLight) == red &&
              (k.lat - c.lat).abs() < 0.003 &&
              distanceM(k.lat, k.lon, c.lat, c.lon) < (red ? 60 : 250));
          if (!twin) out.add(c);
        }
      }
    }
    return out;
  }

  /// Looks for a newer list now and then.
  Future<void> refresh() async {
    try {
      if (await _from.exists() &&
          DateTime.now().difference(await _from.lastModified()).inDays < 20) {
        return;
      }
      final r = await http
          .get(Uri.parse(_set), headers: _ua)
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return;
      final url = newest(utf8.decode(r.bodyBytes));
      if (url == null) return;
      if (!await _from.exists() || await _from.readAsString() != url) {
        final f = await http
            .get(Uri.parse(url), headers: _ua)
            .timeout(const Duration(seconds: 40));
        if (f.statusCode != 200) return;
        final all = await _read(f.bodyBytes);
        if (all.length < _fewest) return;
        await _list.writeAsBytes(f.bodyBytes, flush: true);
        use(all);
        DLog.w('cams', 'official list renewed, ${all.length}');
      }
      await _from.writeAsString(url);
    } catch (e) {
      DLog.w('cams', 'official list $e');
    }
  }

  static String? newest(String body) {
    String? url;
    var last = '';
    for (final r in (jsonDecode(body) as Map)['resources'] as List) {
      if (r is! Map || r['format'] != 'csv') continue;
      final at = '${r['last_modified']}';
      if (at.compareTo(last) > 0) {
        last = at;
        url = '${r['url']}';
      }
    }
    return url;
  }
}
