/// Shops, chemists, restaurants and the like all over France with their
/// hours, telephones and sites, from an open copy of the map data.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/geo_math.dart';
import 'nearby.dart';
import 'place_sources.dart';
import 'place_text.dart';
import 'search_text.dart';

const _shops = 'shop-craft-office', _food = 'food-service', _care = 'healthcare';

/// Category key, the table it is in and its types there.
const Map<String, (String, List<String>)> _tables = {
  'pharmacy': (_care, ['pharmacy']),
  'hospital': (_care, ['hospital', 'clinic']),
  'dentist': (_care, ['dentist']),
  'doctors': (_care, ['doctors', 'clinic']),
  'supermarket': (_shops, ['supermarket']),
  'bakery': (_shops, ['bakery']),
  'beauty': (_shops, ['hairdresser', 'beauty']),
  'car_repair': (_shops, ['car_repair', 'tyres']),
  'car_wash': (_shops, ['car_wash']),
  'mall': (_shops, ['mall', 'department_store']),
  'laundry': (_shops, ['laundry', 'dry_cleaning']),
  'clothes': (_shops, ['clothes']),
  'cinema': (_shops, ['cinema']),
  'bank': (_shops, ['bank']),
  'post': (_shops, ['post_office']),
  'restaurant': (_food, ['restaurant', 'fast_food']),
  'cafe': (_food, ['cafe']),
  'bar': (_food, ['bar', 'pub']),
  'hotel': ('tourism-accommodation', ['hotel', 'hostel', 'motel', 'guest_house']),
  'police': ('public-service', ['police']),
  'library': ('library', ['library']),
};

class FrenchPlaces {
  FrenchPlaces({http.Client? client}) : _client = client ?? http.Client();
  static final FrenchPlaces I = FrenchPlaces();

  final http.Client _client;
  final Map<String, List<LuxPlace>> _cache = {};
  DateTime? _pause;

  static bool knows(String key, double lat, double lon) =>
      _tables.containsKey(key) && PlaceSources.inFrance(lat, lon);

  /// Places of one kind, nearest first; null when there was no answer.
  Future<List<LuxPlace>?> near(String key, double lat, double lon, {int max = 40}) async {
    final t = _tables[key];
    if (t == null || !PlaceSources.inFrance(lat, lon)) return null;
    final types = t.$2.map((v) => '"$v"').join(',');
    List<LuxPlace>? out;
    // The circle grows until there is something to choose from.
    for (final m in const [6000, 40000]) {
      out = await _ask(t.$1, 'type in ($types)', lat, lon, m, max, key: key);
      if (out == null || out.length >= 5) break;
    }
    return out;
  }

  /// One kind inside a circle, up to a hundred.
  Future<List<LuxPlace>?> within(String key, double lat, double lon, int metres) {
    final t = _tables[key]!;
    return _ask(t.$1, 'type="${t.$2.first}"', lat, lon, metres, 100, key: key);
  }

  /// Places that bear a name, nearest first.
  Future<List<LuxPlace>> named(String name, double lat, double lon,
      {double km = 60, int max = 30}) async {
    final q = _plain(name);
    if (q.length < 3 || !PlaceSources.inFrance(lat, lon)) return const [];
    final where = '(search(name,"$q") or search(brand,"$q"))';
    final parts = await Future.wait([
      _ask(_shops, where, lat, lon, (km * 1000).round(), max),
      _ask(_care, 'search(name,"$q")', lat, lon, (km * 1000).round(), 10),
    ]);
    return join([for (final p in parts) ...?p], max: max);
  }

  /// What is known about the place of this name at this very spot.
  Future<LuxPlace?> at(String name, double lat, double lon) async {
    if (!PlaceSources.inFrance(lat, lon) || name.trim().isEmpty) return null;
    final parts = await Future.wait([
      _ask(_shops, '', lat, lon, 90, 40),
      _ask(_care, '', lat, lon, 90, 20),
    ]);
    LuxPlace? best;
    for (final p in [for (final l in parts) ...?l]) {
      if (fold(p.name) != fold(name)) continue;
      if (best == null || p.distanceKm! < best.distanceKm!) best = p;
    }
    return best;
  }

  static String _plain(String s) =>
      s.replaceAll(RegExp(r'["\\]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  Future<List<LuxPlace>?> _ask(
      String table, String where, double lat, double lon, int metres, int max,
      {String? key}) async {
    final la = lat.toStringAsFixed(4), lo = lon.toStringAsFixed(4);
    final id = '$table|$where|$la|$lo|$metres|$max';
    if (_cache[id] case final hit?) return hit;
    if (_pause?.isAfter(DateTime.now()) ?? false) return null;
    final point = "geom'POINT($lo $la)'";
    final url = Uri.https('public.opendatasoft.com',
        '/api/explore/v2.1/catalog/datasets/osm-france-$table/records', {
      'where': [
        if (where.isNotEmpty) where,
        'within_distance(meta_geo_point, $point, ${metres}m)',
      ].join(' and '),
      'order_by': 'distance(meta_geo_point, $point)',
      'limit': '$max',
    });
    try {
      final r = await _client
          .get(url, headers: const {'User-Agent': 'nav/1.0'})
          .timeout(const Duration(seconds: 5));
      if (r.statusCode == 429) {
        _pause = DateTime.now().add(const Duration(minutes: 10));
      }
      if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
      final out = parse(jsonDecode(utf8.decode(r.bodyBytes)), lat, lon, key: key);
      if (_cache.length > 80) _cache.remove(_cache.keys.first);
      return _cache[id] = out;
    } catch (e) {
      DLog.w('search', 'french $table ${e.runtimeType} ${e is String ? e : ''}');
      return null;
    }
  }

  static String town(String s) =>
      s.replaceFirst(RegExp(r'\s+Arrondissement$', caseSensitive: false), '');

  static List<LuxPlace> parse(Object? json, double lat, double lon, {String? key}) {
    final out = <LuxPlace>[];
    if (json is! Map || json['results'] is! List) return out;
    for (final r in (json['results'] as List).whereType<Map>()) {
      final at = r['meta_geo_point'];
      if (at is! Map || at['lat'] is! num || at['lon'] is! num) continue;
      final a = (at['lat'] as num).toDouble(), o = (at['lon'] as num).toDouble();
      String? s(String k) {
        final v = r[k];
        final t = v is List ? v.join(';') : v == null ? '' : '$v'.trim();
        return t.isEmpty ? null : t;
      }

      final type = s('type') ?? key ?? '';
      final name = s('name') ?? s('brand') ?? s('operator');
      if (name == null && key == null) continue;
      final city = town(s('meta_name_com') ?? '');
      Nearby.keep(a, o, {
        'kind': type,
        'name': ?name,
        for (final k in const [
          'brand', 'operator', 'opening_hours', 'phone', 'website', 'email',
          'facebook', 'wheelchair', 'cuisine', 'stars', 'wikidata',
          'internet_access', 'takeaway', 'delivery', 'emergency',
        ])
          k: ?s(k),
        if (city.isNotEmpty) 'town': city,
        'osm:id': ?s('meta_osm_id'),
        'osm:type': ?s('meta_osm_type'),
      });
      out.add(LuxPlace(
        name: name ?? pt(key!),
        subtitle: city,
        lat: a,
        lon: o,
        category: type.isEmpty ? key : type,
        distanceKm: distanceM(lat, lon, a, o) / 1000,
      ));
    }
    return join(out);
  }

  /// One shop drawn twice on the map is still one shop.
  static List<LuxPlace> join(List<LuxPlace> all, {int max = 100}) {
    all.sort((a, b) => (a.distanceKm ?? 0).compareTo(b.distanceKm ?? 0));
    final out = <LuxPlace>[];
    for (final p in all) {
      if (out.length == max) break;
      if (out.any((o) =>
          o.name.toLowerCase() == p.name.toLowerCase() &&
          categoryKey(o.category ?? '') == categoryKey(p.category ?? '') &&
          distanceM(o.lat, o.lon, p.lat, p.lon) < 70)) {
        continue;
      }
      out.add(p);
    }
    return out;
  }
}
