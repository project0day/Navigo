/// What comes from above: station orbit, auroral index, night clouds and the
/// daily pictures of the whole Earth.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/dlog.dart';
import '../core/sky.dart';

class Space {
  Space._();
  static final Space I = Space._();

  static const _ua = {'User-Agent': 'nav/1.0'};
  static const _wms =
      'https://gibs.earthdata.nasa.gov/wms/epsg4326/best/wms.cgi?SERVICE=WMS'
      '&REQUEST=GetMap&VERSION=1.1.1&SRS=EPSG:4326&BBOX=-180,-90,180,90'
      '&WIDTH=2048&HEIGHT=1024';

  final Map<String, Future<Uint8List?>> _running = {};

  /// Bytes behind [url], kept on disk; an old copy is better than none.
  Future<Uint8List?> fetch(String name, String url, Duration keep) =>
      _running[name] ??= _fetch(name, url, keep).whenComplete(() {
        // The removed future is this very one: returning it would wait forever.
        _running.remove(name);
      });

  Future<Uint8List?> _fetch(String name, String url, Duration keep) async {
    File? f;
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/sky');
      await dir.create(recursive: true);
      f = File('${dir.path}/$name');
      if (await f.exists() &&
          DateTime.now().difference(await f.lastModified()) < keep) {
        return await f.readAsBytes();
      }
    } catch (_) {}
    try {
      final r = await http
          .get(Uri.parse(url), headers: _ua)
          .timeout(const Duration(seconds: 25));
      if (r.statusCode == 200 && r.bodyBytes.isNotEmpty) {
        await f?.writeAsBytes(r.bodyBytes);
        return r.bodyBytes;
      }
      DLog.w('sky', '$name ${r.statusCode}');
    } catch (e) {
      DLog.w('sky', '$name ${e.runtimeType}');
    }
    try {
      if (f != null && await f.exists()) return await f.readAsBytes();
    } catch (_) {}
    return null;
  }

  Satellite? _station;

  Future<Satellite?> station() async {
    final have = _station;
    if (have != null &&
        DateTime.now().toUtc().difference(have.epoch).inHours < 30) {
      return have;
    }
    final b = await fetch(
        'iss.txt',
        'https://celestrak.org/NORAD/elements/gp.php?CATNR=25544&FORMAT=TLE',
        const Duration(hours: 8));
    final s = b == null ? null : Satellite.parse(utf8.decode(b));
    // The orbit is corrected often: old elements are minutes off.
    if (s == null || DateTime.now().toUtc().difference(s.epoch).inDays > 6) {
      return null;
    }
    return _station = s;
  }

  static List<(DateTime, double)> readKp(String body) => [
        for (final r in jsonDecode(body) as List)
          if (r case {'time_tag': final String t, 'kp': final num k})
            (DateTime.parse('${t}Z'), k.toDouble()),
      ];

  /// The strongest index expected in the next [hours].
  Future<double?> kp({int hours = 24}) async {
    final b = await fetch(
        'kp.json',
        'https://services.swpc.noaa.gov/products/noaa-planetary-k-index-forecast.json',
        const Duration(hours: 2));
    if (b == null) return null;
    try {
      final now = DateTime.now().toUtc();
      double? top;
      for (final (t, k) in readKp(utf8.decode(b))) {
        final left = t.difference(now).inMinutes;
        if (left < -180 || left > hours * 60) continue;
        if (top == null || k > top) top = k;
      }
      return top;
    } catch (e) {
      DLog.w('sky', 'kp $e');
      return null;
    }
  }

  /// Cloud cover in percent by the hour for the next days.
  Future<Map<DateTime, int>> clouds(double lat, double lon) async {
    final a = lat.toStringAsFixed(1), o = lon.toStringAsFixed(1);
    final b = await fetch(
        'cloud_${a}_$o.json',
        'https://api.open-meteo.com/v1/forecast?latitude=$a&longitude=$o'
            '&hourly=cloud_cover&forecast_days=5&timezone=UTC',
        const Duration(hours: 1));
    if (b == null) return const {};
    try {
      final h = (jsonDecode(utf8.decode(b)) as Map)['hourly'] as Map;
      final t = h['time'] as List, c = h['cloud_cover'] as List;
      return {
        for (var i = 0; i < t.length; i++)
          if (c[i] case final num v) DateTime.parse('${t[i]}:00Z'): v.round(),
      };
    } catch (e) {
      DLog.w('sky', 'clouds $e');
      return const {};
    }
  }

  static String _yesterday() => DateTime.now()
      .toUtc()
      .subtract(const Duration(hours: 30))
      .toIso8601String()
      .substring(0, 10);

  Future<Uint8List?> cloudPicture() => fetch(
      'earth_clouds.jpg',
      '$_wms&LAYERS=VIIRS_NOAA20_CorrectedReflectance_TrueColor'
          '&FORMAT=image/jpeg&TIME=${_yesterday()}',
      const Duration(hours: 10));

  Future<Uint8List?> firePicture() => fetch(
      'earth_fires.png',
      '$_wms&LAYERS=VIIRS_NOAA20_Thermal_Anomalies_375m_All'
          '&FORMAT=image/png&TRANSPARENT=true&TIME=${_yesterday()}',
      const Duration(hours: 10));

  /// City lights, one web map square of level 8.
  Future<Uint8List?> lights(int x, int y) => fetch(
      'light_${x}_$y.png',
      'https://gibs.earthdata.nasa.gov/wmts/epsg3857/best/VIIRS_Black_Marble/'
          'default/2016-01-01/GoogleMapsCompatible_Level8/8/$y/$x.png',
      const Duration(days: 90));
}
