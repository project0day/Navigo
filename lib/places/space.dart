/// What comes from above: station orbit, auroral index, night clouds and the
/// daily pictures of the whole Earth.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'swarm.dart';
import '../core/dlog.dart';
import '../core/sky.dart';

class Space {
  Space._();
  static final Space I = Space._();

  static const _ua = {'User-Agent': 'nav/1.0'};
  static const _patience = Duration(minutes: 50);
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
      // A server that said no must not be asked again and again.
      final no = File('${f.path}.no');
      if (await no.exists() &&
          DateTime.now().difference(await no.lastModified()) < _patience) {
        return await f.exists() ? await f.readAsBytes() : null;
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
      if (f != null) await File('${f.path}.no').writeAsString('');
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

  /// The stations and the ships on their own way to or from them.
  Future<List<NamedSat>> crafts() async {
    final (iss, b) = await (station(), stations()).wait;
    final now = DateTime.now().toUtc();
    final all = [
      for (final s in b == null
          ? const <NamedSat>[]
          : NamedSat.readAll(utf8.decode(b)))
        if (now.difference(s.orbit.epoch).inDays <= 6) s,
    ];
    final out = craftsOf(all, now);
    if (iss != null && !out.any((s) => s.name == 'ISS')) {
      out.insert(0, NamedSat('ISS', '1998-067', iss));
    }
    return out;
  }

  static final _ship = RegExp(
      r'^(CREW DRAGON|CARGO DRAGON|DRAGON|STARLINER|SOYUZ-MS|PROGRESS-MS|CYGNUS|SHENZHOU|TIANZHOU)\b');

  static List<NamedSat> craftsOf(List<NamedSat> all, DateTime now) {
    final out = Swarm.bright(all);
    final homes = [for (final s in out) ?s.orbit.at(now)];
    for (final s in all) {
      if (!_ship.hasMatch(s.name)) continue;
      final p = s.orbit.at(now);
      // Docked ships share the place of their station.
      if (p == null ||
          homes.any((h) =>
              math.max((h.x - p.x).abs(),
                  math.max((h.y - p.y).abs(), (h.z - p.z).abs())) <
              150)) {
        continue;
      }
      out.add(s);
    }
    return out;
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

  /// Only the latest pieces of ground stay on the disk.
  Future<void> _trim() async {
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/sky');
      final all = [
        await for (final f in dir.list())
          if (f is File && f.path.contains('ground_')) (f, f.statSync().modified),
      ]..sort((a, b) => b.$2.compareTo(a.$2));
      for (final (f, _) in all.skip(60)) {
        await f.delete();
      }
    } catch (_) {}
  }

  /// A sharp piece of the ground by day or by night, NASA, 500 m a pixel.
  Future<Uint8List?> ground(
      double west, double south, double east, double north,
      {required bool night}) {
    final name = 'ground_${night ? 'n' : 'd'}_${west}_${south}_${east}_$north.jpg';
    unawaited(_trim());
    final wide = (east - west) >= (north - south);
    final w = wide ? 2200 : (2200 * (east - west) / (north - south)).round();
    final h = wide ? (2200 * (north - south) / (east - west)).round() : 2200;
    return fetch(
      name,
      'https://gibs.earthdata.nasa.gov/wms/epsg4326/best/wms.cgi?SERVICE=WMS'
      '&REQUEST=GetMap&VERSION=1.1.1&SRS=EPSG:4326'
      '&BBOX=$west,$south,$east,$north&WIDTH=$w&HEIGHT=$h&FORMAT=image/jpeg'
      '&STYLES=&LAYERS=${night ? 'VIIRS_Black_Marble&TIME=2016-01-01' : 'BlueMarble_ShadedRelief_Bathymetry'}',
      const Duration(days: 60),
    );
  }

  Future<Uint8List?> firePicture() => fetch(
      'earth_fires.png',
      '$_wms&LAYERS=VIIRS_NOAA20_Thermal_Anomalies_375m_All'
          '&FORMAT=image/png&TRANSPARENT=true&TIME=${_yesterday()}',
      const Duration(hours: 10));

  /// Orbits of all Starlink satellites: the plans of SpaceX itself, which
  /// have fresh launches at once, or else the tracked ones.
  Future<Uint8List?> starlink() async =>
      await fetch(
          'starlink.csv',
          'https://celestrak.org/NORAD/elements/supplemental/'
              'sup-gp.php?FILE=starlink&FORMAT=csv',
          const Duration(hours: 10)) ??
      await fetch(
          'starlink2.csv',
          'https://celestrak.org/NORAD/elements/gp.php?GROUP=starlink&FORMAT=csv',
          const Duration(hours: 10)) ??
      // The server serves one copy per address in two hours, and phones of one
      // network share theirs: the list from the package fills the gap.
      (await rootBundle.load('assets/sky/starlink.gz')).buffer.asUint8List();

  Future<Uint8List?> stations() => fetch(
      'stations.csv',
      'https://celestrak.org/NORAD/elements/gp.php?GROUP=stations&FORMAT=csv',
      const Duration(hours: 8));

  static List<Launch> readLaunches(String body) => [
        for (final r in (jsonDecode(body) as Map)['results'] as List)
          if (r
              case {
                'name': final String name,
                'net': final String net,
                'pad': {
                  'latitude': final num lat,
                  'longitude': final num lon,
                  'location': {'name': final String place},
                },
              })
            Launch(
              name.split('|').first.replaceFirst(' Block 5', '').trim(),
              name.split('|').last.trim(),
              DateTime.parse(net).toUtc(),
              const {'SEC', 'MIN', 'HR'}
                  .contains((r['net_precision'] as Map?)?['abbrev']),
              lat.toDouble(),
              lon.toDouble(),
              place.split(',').first,
              id: '${r['id'] ?? ''}',
              orbit: '${((r['mission'] as Map?)?['orbit'] as Map?)?['abbrev'] ?? ''}',
            ),
      ];

  /// Coming SpaceX launches, soonest first.
  Future<List<Launch>?> launches() async {
    final b = await fetch(
        'launches.json',
        'https://ll.thespacedevs.com/2.3.0/launches/upcoming/'
            '?limit=10&mode=normal&lsp__id=121',
        const Duration(hours: 2));
    if (b == null) return null;
    try {
      final now = DateTime.now().toUtc();
      return readLaunches(utf8.decode(b))
          .where((l) => now.difference(l.at).inMinutes < 130)
          .toList();
    } catch (e) {
      DLog.w('sky', 'launches $e');
      return null;
    }
  }
}

class Launch {
  const Launch(this.rocket, this.payload, this.at, this.exact, this.lat,
      this.lon, this.place, {this.id = '', this.orbit = ''});
  final String rocket, payload, place;

  /// Its number in the calendar and the kind of orbit it goes to.
  final String id, orbit;
  final DateTime at;

  /// The hour is known, not only the day or month.
  final bool exact;
  final double lat, lon;
}
