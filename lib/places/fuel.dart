/// Fuel prices of French stations from the open government feed.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/dlog.dart';
import '../core/geo_math.dart';

/// Field prefix in the feed and the name on the pump.
const Map<String, String> kFuels = {
  'gazole': 'Gazole',
  'e10': 'SP95-E10',
  'sp95': 'SP95',
  'sp98': 'SP98',
  'e85': 'E85',
  'gplc': 'GPL',
};

class FuelStation {
  const FuelStation({
    required this.lat,
    required this.lon,
    required this.address,
    required this.prices,
    this.missing = const {},
    this.allDay = false,
  });

  final double lat, lon;
  final String address;

  /// Euros a litre and when the station said so.
  final Map<String, ({double eur, DateTime at})> prices;

  /// Sold here, but out of stock now.
  final Set<String> missing;

  /// Pays by card day and night.
  final bool allDay;

  static String text(double eur) => '${eur.toStringAsFixed(3)} €';
}

class FuelPrices {
  FuelPrices({http.Client? client}) : _client = client ?? http.Client();
  static final FuelPrices I = FuelPrices();

  static const _fresh = Duration(minutes: 15);

  /// A price nobody confirmed for so long says nothing.
  static const _old = Duration(days: 30);

  final http.Client _client;
  final Map<String, (DateTime, List<FuelStation>)> _known = {};

  static bool covers(double lat, double lon) =>
      lat > 41.2 && lat < 51.2 && lon > -5.3 && lon < 9.8;

  /// Stations around a point, nearest first. Null when the feed is silent.
  Future<List<FuelStation>?> near(double lat, double lon, {int km = 10}) async {
    if (!covers(lat, lon)) return const [];
    final key = '${lat.toStringAsFixed(2)},${lon.toStringAsFixed(2)},$km';
    final hit = _known[key];
    if (hit != null && DateTime.now().difference(hit.$1) < _fresh) return hit.$2;
    final p = "geom'POINT(${lon.toStringAsFixed(3)} ${lat.toStringAsFixed(3)})'";
    final url = Uri.https(
      'data.economie.gouv.fr',
      '/api/explore/v2.1/catalog/datasets/'
          'prix-des-carburants-en-france-flux-instantane-v2/records',
      {
        'where': 'within_distance(geom, $p, ${km}km)',
        'order_by': 'distance(geom, $p)',
        'limit': '100',
      },
    );
    try {
      final res = await _client.get(url, headers: const {
        'User-Agent': 'nav/1.0',
      }).timeout(const Duration(seconds: 9));
      if (res.statusCode != 200) {
        DLog.w('fuel', 'http ${res.statusCode}');
        return hit?.$2;
      }
      final all = parse(jsonDecode(utf8.decode(res.bodyBytes)) as Map);
      all.sort((a, b) => distanceM(lat, lon, a.lat, a.lon)
          .compareTo(distanceM(lat, lon, b.lat, b.lon)));
      if (_known.length > 24) _known.clear();
      _known[key] = (DateTime.now(), all);
      DLog.w('fuel', '${all.length} stations in $km km');
      return all;
    } catch (e) {
      DLog.w('fuel', 'failed ${e.runtimeType}');
      return hit?.$2;
    }
  }

  /// Stations that sell [fuel] close to any of [points], cheapest first.
  Future<List<FuelStation>?> along(List<List<double>> points, String fuel,
      {double km = 2.5}) async {
    points = [for (final p in points) if (covers(p[0], p[1])) p];
    if (points.isEmpty) return const [];
    final near = [
      for (final p in points)
        "within_distance(geom, geom'POINT(${p[1].toStringAsFixed(3)} "
            "${p[0].toStringAsFixed(3)})', ${km}km)",
    ].join(' or ');
    try {
      final res = await _client.get(
        Uri.https(
          'data.economie.gouv.fr',
          '/api/explore/v2.1/catalog/datasets/'
              'prix-des-carburants-en-france-flux-instantane-v2/records',
          {
            'where': '${fuel}_prix is not null and ($near)',
            'order_by': '${fuel}_prix',
            'limit': '60',
          },
        ),
        headers: const {'User-Agent': 'nav/1.0'},
      ).timeout(const Duration(seconds: 9));
      if (res.statusCode != 200) {
        DLog.w('fuel', 'along http ${res.statusCode}');
        return null;
      }
      return parse(jsonDecode(utf8.decode(res.bodyBytes)) as Map);
    } catch (e) {
      DLog.w('fuel', 'along ${e.runtimeType}');
      return null;
    }
  }

  /// The station standing at a point of the map.
  static FuelStation? closest(
    Iterable<FuelStation> all,
    double lat,
    double lon, {
    double within = 150,
  }) {
    FuelStation? best;
    var bestD = within;
    for (final s in all) {
      final d = distanceM(lat, lon, s.lat, s.lon);
      if (d < bestD) {
        best = s;
        bestD = d;
      }
    }
    return best;
  }

  Future<FuelStation?> at(double lat, double lon) async {
    for (final (_, all) in _known.values) {
      final s = closest(all, lat, lon);
      if (s != null) return s;
    }
    final all = await near(lat, lon, km: 2);
    return all == null ? null : closest(all, lat, lon);
  }

  static List<FuelStation> parse(Map body, {DateTime? now}) {
    final today = now ?? DateTime.now();
    final out = <FuelStation>[];
    for (final r in (body['results'] as List? ?? const []).whereType<Map>()) {
      final g = r['geom'];
      if (g is! Map || g['lat'] is! num || g['lon'] is! num) continue;
      final prices = <String, ({double eur, DateTime at})>{};
      final missing = <String>{};
      for (final f in kFuels.keys) {
        if (r['${f}_rupture_type'] == 'temporaire') {
          missing.add(f);
          continue;
        }
        final v = r['${f}_prix'];
        final at = DateTime.tryParse('${r['${f}_maj']}');
        if (v is! num || v <= 0 || at == null) continue;
        // The feed gives local time marked as universal.
        final local =
            DateTime(at.year, at.month, at.day, at.hour, at.minute);
        if (today.difference(local) > _old) continue;
        prices[f] = (eur: v.toDouble(), at: local);
      }
      if (prices.isEmpty) continue;
      out.add(FuelStation(
        lat: (g['lat'] as num).toDouble(),
        lon: (g['lon'] as num).toDouble(),
        address: [_calm('${r['adresse'] ?? ''}'), _calm('${r['ville'] ?? ''}')]
            .where((s) => s.isNotEmpty)
            .join(', '),
        prices: prices,
        missing: missing,
        allDay: r['horaires_automate_24_24'] == 'Oui',
      ));
    }
    return out;
  }

  /// Many addresses are written in capitals.
  static String _calm(String s) {
    s = s.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (s != s.toUpperCase()) return s;
    const small = {'de', 'du', 'des', 'la', 'le', 'les', 'et', 'en', 'sur', 'bis', 'ter'};
    return s.toLowerCase().splitMapJoin(RegExp(r"[^\s\-']+"), onMatch: (m) {
      final w = m[0]!;
      if (m.start > 0 && small.contains(w)) return w;
      return w[0].toUpperCase() + w.substring(1);
    });
  }
}
