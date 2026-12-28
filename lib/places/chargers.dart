/// Charging stations of France from the national register: power, plugs,
/// address, telephone.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/geo_math.dart';
import 'nearby.dart';
import 'place_sources.dart';
import 'place_text.dart';

class Chargers {
  Chargers({http.Client? client}) : _client = client ?? http.Client();
  static final Chargers I = Chargers();
  final http.Client _client;
  final Map<String, List<LuxPlace>> _cache = {};

  static const _plugs = {
    'prise_type_combo_ccs': 'CCS',
    'prise_type_2': 'Type 2',
    'prise_type_chademo': 'CHAdeMO',
    'prise_type_ef': 'Type E',
  };

  Future<List<LuxPlace>?> near(double lat, double lon) async {
    if (!PlaceSources.inFrance(lat, lon)) return null;
    List<LuxPlace>? out;
    for (final m in const [2500, 12000, 40000]) {
      out = await _ask(lat, lon, m);
      if (out == null || out.length >= 5) break;
    }
    return out;
  }

  Future<List<LuxPlace>?> _ask(double lat, double lon, int metres) async {
    final la = lat.toStringAsFixed(4), lo = lon.toStringAsFixed(4), id = '$la|$lo|$metres';
    if (_cache[id] case final hit?) return hit;
    const by = 'nom_enseigne,nom_station,adresse_station,consolidated_commune,'
        'consolidated_latitude,consolidated_longitude,horaires,telephone_operateur,'
        'prise_type_combo_ccs,prise_type_2,prise_type_chademo,prise_type_ef';
    final url = Uri.https('public.opendatasoft.com',
        '/api/explore/v2.1/catalog/datasets/mobilityref-france-irve-220/records', {
      'where': "within_distance(point_geo, geom'POINT($lo $la)', ${metres}m)",
      'select': '$by,max(puissance_nominale) as kw,count(*) as n',
      'group_by': by,
      'limit': '300',
    });
    try {
      final r = await _client
          .get(url, headers: const {'User-Agent': 'nav/1.0'})
          .timeout(const Duration(seconds: 6));
      if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
      final out = parse(jsonDecode(utf8.decode(r.bodyBytes)), lat, lon);
      if (_cache.length > 30) _cache.remove(_cache.keys.first);
      return _cache[id] = out;
    } catch (e) {
      DLog.w('search', 'chargers ${e is String ? e : e.runtimeType}');
      return null;
    }
  }

  static List<LuxPlace> parse(Object? json, double lat, double lon, {int max = 40}) {
    final all = <String, _Site>{};
    for (final r in (json is Map ? json['results'] as List? ?? const [] : const []).whereType<Map>()) {
      final a = r['consolidated_latitude'], o = r['consolidated_longitude'];
      if (a is! num || o is! num) continue;
      String s(String k) => '${r[k] ?? ''}'.trim();
      // Plugs of one station come as rows of their own.
      final site = all['${(a * 5000).round()}|${(o * 3500).round()}'] ??= _Site(a.toDouble(), o.toDouble(),
          s('nom_enseigne'), s('nom_station'), s('adresse_station'), s('consolidated_commune'),
          s('horaires'), s('telephone_operateur'));
      final kw = (r['kw'] as num? ?? 0).toDouble();
      // Some fill the field in watts.
      site.kw = [site.kw, kw > 1000 ? kw / 1000 : kw].reduce((x, y) => x > y ? x : y);
      site.points += (r['n'] as num? ?? 1).toInt();
      for (final e in _plugs.entries) {
        if (const {'1', 'true'}.contains(s(e.key).toLowerCase())) site.plugs.add(e.value);
      }
    }
    final out = <LuxPlace>[];
    for (final s in all.values) {
      final name = s.sign.isNotEmpty ? s.sign : s.name.isNotEmpty ? s.name : pt('charging');
      Nearby.keep(s.lat, s.lon, {
        'name': name,
        if (s.name.isNotEmpty) 'operator': s.sign,
        if (s.hours.isNotEmpty) 'opening_hours': s.hours,
        if (s.phone.length > 5) 'phone': s.phone.replaceAll('(0)', ''),
        'capacity': '${s.points}',
        'plain': '1',
        'facts': [
          if (s.kw > 0) pt('power', {'n': '${s.kw.round()}'}),
          pt('chargePoints', {'n': '${s.points}'}),
          ...s.plugs,
        ].join(' · '),
      });
      out.add(LuxPlace(
        name: name,
        subtitle: s.address.isEmpty ? s.town : s.address.replaceAll(RegExp(r'\s+'), ' '),
        lat: s.lat,
        lon: s.lon,
        category: 'charging',
        distanceKm: distanceM(lat, lon, s.lat, s.lon) / 1000,
      ));
    }
    out.sort((a, b) => a.distanceKm!.compareTo(b.distanceKm!));
    return out.take(max).toList();
  }
}

class _Site {
  _Site(this.lat, this.lon, this.sign, this.name, this.address, this.town, this.hours, this.phone);
  final double lat, lon;
  final String sign, name, address, town, hours, phone;
  final Set<String> plugs = {};
  double kw = 0;
  int points = 0;
}
