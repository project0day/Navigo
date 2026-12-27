/// Free plugs of charging stations and the web sites of places, by way of the
/// same relay as the traffic.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/dlog.dart';
import 'live_traffic.dart';

class Plugs {
  const Plugs(this.name, this.kw, this.free, this.total);
  final String name;
  final double kw;
  final int free, total;
}

class LivePlaces {
  LivePlaces._();

  static const _names = {
    'IEC62196Type1': 'Type 1',
    'IEC62196Type1CCS': 'CCS 1',
    'IEC62196Type2CableAttached': 'Type 2',
    'IEC62196Type2Outlet': 'Type 2',
    'IEC62196Type2CCS': 'CCS',
    'IEC62196Type3': 'Type 3',
    'Chademo': 'CHAdeMO',
    'Tesla': 'Tesla',
    'StandardHouseholdCountrySpecific': '230 V',
  };

  static Future<Object?> _get(String path) async {
    if (!LiveTraffic.on) return null;
    try {
      final r = await http.get(Uri.parse('${LiveTraffic.host}$path'),
          headers: LiveTraffic.ua).timeout(const Duration(seconds: 8));
      if (r.statusCode == 200) return jsonDecode(utf8.decode(r.bodyBytes));
      DLog.w('place', 'relay ${r.statusCode}');
    } catch (e) {
      DLog.w('place', 'relay ${e.runtimeType}');
    }
    return null;
  }

  static String _at(double lat, double lon) =>
      '${lat.toStringAsFixed(4)},${lon.toStringAsFixed(4)}';

  /// The strongest plugs first, empty when nobody knows.
  static Future<List<Plugs>> plugs(double lat, double lon) async =>
      readPlugs(await _get('/charge/${_at(lat, lon)}'));

  static List<Plugs> readPlugs(Object? body) {
    final sums = <String, Plugs>{};
    for (final c in body is Map ? body['connectors'] as List? ?? const [] : const []) {
      final a = (c as Map)['availability'] as Map?, now = a?['current'] as Map?;
      if (now == null) continue;
      int n(String k) => (now[k] as num? ?? 0).toInt();
      final free = n('available');
      final total = free + n('occupied') + n('reserved') + n('outOfService');
      if (total == 0) continue;
      var kw = 0.0;
      for (final p in a!['perPowerLevel'] as List? ?? const []) {
        final v = ((p as Map)['powerKW'] as num? ?? 0).toDouble();
        if (v > kw) kw = v;
      }
      final name = _names[c['type']] ?? '';
      final old = sums[name];
      sums[name] = Plugs(name, old != null && old.kw > kw ? old.kw : kw,
          free + (old?.free ?? 0), total + (old?.total ?? 0));
    }
    return sums.values.toList()..sort((a, b) => b.kw.compareTo(a.kw));
  }

  /// Web site and phone of the place called [name] at this spot.
  static Future<({String? site, String? phone})?> contact(
          String name, double lat, double lon) async =>
      readContact(
          await _get('/site/${_at(lat, lon)}?name=${Uri.encodeComponent(name)}'),
          name);

  static Set<String> _words(String s) => s
      .toLowerCase()
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((w) => w.length > 2)
      .toSet();

  static ({String? site, String? phone})? readContact(Object? body, String name) {
    final own = _words(name);
    if (own.isEmpty || body is! List) return null;
    for (final p in body) {
      if (p is! Map) continue;
      final theirs = _words('${p['name']}');
      // Neighbours often share one word, a place shares most of them.
      if (own.intersection(theirs).length * 2 <= own.length) continue;
      var site = p['url'] as String?;
      if (site != null && !site.startsWith('http')) site = 'https://$site';
      return (site: site, phone: p['phone'] as String?);
    }
    return null;
  }
}
