/// Bicycles, scooters and shared cars that can be taken right now, from the
/// open live feeds of their operators.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/geo_math.dart';
import 'nearby.dart';
import 'place_text.dart';

class RentalFeed {
  const RentalFeed(this.name, this.url, this.south, this.west, this.north, this.east, this.kinds);
  final String name, url, kinds;
  final double south, west, north, east;

  bool covers(double lat, double lon) =>
      lat > south - 0.03 && lat < north + 0.03 && lon > west - 0.04 && lon < east + 0.04;

  static List<RentalFeed> read(String json) => [
        for (final r in jsonDecode(json) as List)
          if (r case [final String n, final String u, final num s, final num w, final num a, final num e, final String k])
            RentalFeed(n, u, s.toDouble(), w.toDouble(), a.toDouble(), e.toDouble(), k),
      ];
}

/// One station, or a few vehicles standing together.
class RentalSpot {
  RentalSpot(this.lat, this.lon, this.name,
      {this.free = 0, this.electric = 0, this.docks, this.km = 0, this.link});
  final double lat, lon;

  /// Empty for vehicles left in the street.
  final String name;
  int free, electric;
  final int? docks;

  /// How far the best charged one still goes.
  int km;
  final String? link;
}

class Rentals {
  Rentals({http.Client? client}) : _client = client ?? http.Client();
  static final Rentals I = Rentals();

  final http.Client _client;

  static const forms = {'bikes': 'b', 'scooters': 's', 'carshare': 'c'};

  static bool knows(String key) => forms.containsKey(key);

  static List<RentalFeed>? _feeds;

  static Future<List<RentalFeed>> _all() async =>
      _feeds ??= RentalFeed.read(await rootBundle.loadString('assets/rentals.json'));

  final Map<String, (DateTime, Future<Object?>)> _kept = {};

  Future<Object?> _get(String url, Duration keep) {
    final hit = _kept[url];
    if (hit != null && DateTime.now().difference(hit.$1) < keep) return hit.$2;
    if (_kept.length > 40) _kept.remove(_kept.keys.first);
    final f = _load(url);
    _kept[url] = (DateTime.now(), f);
    unawaited(f.then((v) {
      if (v == null) _kept.remove(url);
    }));
    return f;
  }

  Future<Object?> _load(String url) async {
    try {
      final r = await _client
          .get(Uri.parse(url), headers: const {'User-Agent': 'nav/1.0'})
          .timeout(const Duration(seconds: 9));
      if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
      final b = r.bodyBytes;
      return b.length < 40000
          ? jsonDecode(utf8.decode(b))
          : await Isolate.run(() => jsonDecode(utf8.decode(b)));
    } catch (e) {
      DLog.w('rent', '${Uri.parse(url).host} ${e is String ? e : e.runtimeType}');
      return null;
    }
  }

  /// Nearest first; null when no feed answered.
  Future<List<LuxPlace>?> near(String key, double lat, double lon, {int max = 40}) async {
    final form = forms[key]!;
    final feeds = [
      for (final f in await _all())
        if (f.kinds.contains(form) && f.covers(lat, lon)) f,
    ];
    if (feeds.isEmpty) return const [];
    final got = await Future.wait([
      for (final f in feeds.take(10))
        _feed(f, key, lat, lon).timeout(const Duration(seconds: 11), onTimeout: () => null),
    ]);
    if (got.every((l) => l == null)) return null;
    final out = [for (final l in got) ...?l]
      ..sort((a, b) => a.distanceKm!.compareTo(b.distanceKm!));
    DLog.w('rent', '$key feeds=${feeds.length} found=${out.length}');
    return out.take(max).toList();
  }

  Future<List<LuxPlace>?> _feed(RentalFeed f, String key, double lat, double lon) async {
    final head = await _get(f.url, const Duration(hours: 12));
    final urls = urlsOf(head);
    if (urls.isEmpty) return null;
    const day = Duration(hours: 12), now = Duration(seconds: 50);
    Future<Object?> ask(String k, Duration d) =>
        urls[k] == null ? Future.value() : _get(urls[k]!, d);
    final r = await Future.wait([
      ask('vehicle_types', day),
      ask('station_information', day),
      ask('station_status', now),
      ask(urls.containsKey('vehicle_status') ? 'vehicle_status' : 'free_bike_status', now),
    ]);
    if (r[2] == null && r[3] == null) return null;
    final form = forms[key]!, only = f.kinds == form;
    final spots = await _pick(r, form, only, lat, lon);
    return [
      for (final s in spots)
        () {
          Nearby.keep(s.lat, s.lon, {
            'name': s.name.isEmpty ? f.name : s.name,
            'operator': f.name,
            'plain': '1',
            'free': '${s.free}',
            'facts': facts(key, s),
            'website': ?s.link,
          });
          return LuxPlace(
            name: s.name.isEmpty ? f.name : s.name,
            subtitle: '',
            lat: s.lat,
            lon: s.lon,
            category: key,
            distanceKm: distanceM(lat, lon, s.lat, s.lon) / 1000,
          );
        }(),
    ];
  }

  // Static, or the isolate would be sent the whole client.
  static Future<List<RentalSpot>> _pick(
          List<Object?> r, String form, bool only, double lat, double lon) =>
      Isolate.run(() => spots(r[0], r[1], r[2], r[3], form, only, lat, lon));

  static String facts(String key, RentalSpot s) => [
        pt('free_$key', {'n': '${s.free}'}),
        if (key == 'bikes' && s.electric > 0) pt('freeElectric', {'n': '${s.electric}'}),
        if (s.name.isNotEmpty && s.docks != null) pt('freeDocks', {'n': '${s.docks}'}),
        if (s.km > 0 && s.name.isEmpty) pt('freeRange', {'n': '${s.km}'}),
      ].join(' · ');

  static Map<String, String> urlsOf(Object? head) {
    if (head is! Map || head['data'] is! Map) return const {};
    final d = head['data'] as Map;
    Object? feeds = d['feeds'];
    if (feeds is! List) {
      for (final k in ['fr', 'en', ...d.keys]) {
        final v = d[k];
        if (v is Map && v['feeds'] is List) {
          feeds = v['feeds'];
          break;
        }
      }
    }
    return {
      if (feeds is List)
        for (final f in feeds)
          if (f case {'name': final String n, 'url': final String u}) n: u,
    };
  }

  static String _text(Object? v) {
    if (v is String) return v.trim();
    if (v is List && v.isNotEmpty) {
      final own = v.whereType<Map>();
      final m = own.where((e) => e['language'] == 'fr').firstOrNull ?? own.firstOrNull;
      return '${m?['text'] ?? ''}'.trim();
    }
    return '';
  }

  static bool _yes(Object? v) => v == null || v == true || v == 1;

  /// Whatever stands within three kilometres and can be taken.
  static List<RentalSpot> spots(Object? types, Object? info, Object? status, Object? loose,
      String form, bool only, double lat, double lon) {
    List<Map> list(Object? j, List<String> keys) {
      final d = j is Map ? j['data'] : null;
      if (d is! Map) return const [];
      for (final k in keys) {
        if (d[k] is List) return (d[k] as List).whereType<Map>().toList();
      }
      return const [];
    }

    final mine = <String>{}, powered = <String>{};
    for (final t in list(types, const ['vehicle_types'])) {
      final id = '${t['vehicle_type_id']}', shape = '${t['form_factor']}';
      final f = shape.contains('bicycle')
          ? 'b'
          : shape.startsWith('scooter')
              ? 's'
              : shape == 'car'
                  ? 'c'
                  : '';
      if (f == form) mine.add(id);
      if ('${t['propulsion_type']}'.startsWith('electric')) powered.add(id);
    }
    bool close(num a, num o) =>
        (a - lat).abs() < 0.03 && (o - lon).abs() < 0.045 &&
        distanceM(lat, lon, a.toDouble(), o.toDouble()) < 3000;

    final out = <RentalSpot>[];
    final roaming = list(loose, const ['vehicles', 'bikes']);
    final live = {for (final s in list(status, const ['stations'])) '${s['station_id']}': s};
    for (final s in list(info, const ['stations'])) {
      if (s['lat'] is! num || s['lon'] is! num || !close(s['lat'] as num, s['lon'] as num)) continue;
      // A painted box on the pavement: its vehicles are listed one by one.
      if (s['is_virtual_station'] == true && roaming.isNotEmpty) continue;
      final now = live['${s['station_id']}'];
      if (now == null || !_yes(now['is_installed'])) continue;
      var free = 0, electric = 0;
      final by = now['vehicle_types_available'];
      if (by is List && by.isNotEmpty && mine.isNotEmpty) {
        for (final v in by.whereType<Map>()) {
          final id = '${v['vehicle_type_id']}', n = (v['count'] as num? ?? 0).toInt();
          if (!mine.contains(id)) continue;
          free += n;
          if (powered.contains(id)) electric += n;
        }
      } else if (only) {
        free = ((now['num_bikes_available'] ?? now['num_vehicles_available'] ?? 0) as num).toInt();
        final split = now['num_bikes_available_types'];
        if (split is List) {
          for (final m in split.whereType<Map>()) {
            electric += (m['ebike'] as num? ?? 0).toInt();
          }
        }
      } else {
        continue;
      }
      if (!_yes(now['is_renting'])) free = 0;
      final docks = now['num_docks_available'];
      if (free == 0 && (docks is! num || docks == 0)) continue;
      out.add(RentalSpot((s['lat'] as num).toDouble(), (s['lon'] as num).toDouble(),
          _nice(_text(s['name'])),
          free: free, electric: electric, docks: docks is num ? docks.toInt() : null, link: _link(s)));
    }

    final piles = <(int, int), RentalSpot>{};
    for (final v in roaming) {
      if (v['lat'] is! num || v['lon'] is! num || !close(v['lat'] as num, v['lon'] as num)) continue;
      if (v['is_disabled'] == true || v['is_reserved'] == true ||
          v['is_disabled'] == 1 || v['is_reserved'] == 1) {
        continue;
      }
      final id = '${v['vehicle_type_id']}';
      if (mine.isEmpty ? !only : !mine.contains(id)) continue;
      final a = (v['lat'] as num).toDouble(), o = (v['lon'] as num).toDouble();
      final km = ((v['current_range_meters'] as num? ?? 0) / 1000).floor();
      final cell = ((a * 111320 / 40).floor(), (o * 111320 * math.cos(lat * math.pi / 180) / 40).floor());
      final p = piles[cell] ??= RentalSpot(a, o, '', link: _link(v));
      p.free++;
      if (powered.contains(id)) p.electric++;
      p.km = math.max(p.km, km);
    }
    out.addAll(piles.values);
    out.sort((a, b) => distanceM(lat, lon, a.lat, a.lon).compareTo(distanceM(lat, lon, b.lat, b.lon)));
    return out.take(60).toList();
  }

  /// Opens the vehicle in the app of its operator, where it is unlocked.
  static String? _link(Map v) {
    final u = v['rental_uris'];
    final s = u is Map ? u['android'] ?? u['web'] : null;
    return s is String && s.startsWith('https://') ? s : null;
  }

  static String _nice(String s) {
    var t = s.replaceFirst(RegExp(r'^\d+\s*[-_:]\s*'), '').trim();
    if (t.isEmpty) t = s;
    if (t != t.toUpperCase() || t.length < 4) return t;
    return t.toLowerCase().replaceAllMapped(
        RegExp(r"(^|[\s\-'/(])(\p{L})", unicode: true), (m) => '${m[1]}${m[2]!.toUpperCase()}');
  }
}
