/// Open registers behind the search box: French addresses, places, public
/// services and businesses, and Wikipedia for names in other scripts.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/app_state.dart';
import '../core/dlog.dart';
import 'search_text.dart';

/// A search result with what is needed to rank it.
class Found {
  const Found(this.place, {this.also = '', this.prior = 0, this.rank = 0});
  final LuxPlace place;

  /// Other names of the place: an abbreviation, a legal name.
  final String also;
  final double prior;
  final int rank;
}

class PlaceSources {
  PlaceSources(this._client);
  final http.Client _client;

  static const _ua = {'User-Agent': 'Navigo/6.9 (Android; navigator app)'};
  static const _wait = Duration(milliseconds: 2600);

  static bool inFrance(double lat, double lon) =>
      lat > 41.3 && lat < 51.2 && lon > -5.3 && lon < 9.7;

  final Map<String, List<Found>> _cache = {};

  /// Never throws: each source only adds to the others.
  Future<List<Found>> _ask(
    Uri url,
    List<Found> Function(Map<String, dynamic> body) read,
  ) async {
    final key = '$url';
    final known = _cache[key];
    if (known != null) return known;
    try {
      var res = await _client.get(url, headers: _ua).timeout(_wait);
      if (res.statusCode == 429) {
        await Future<void>.delayed(const Duration(milliseconds: 900));
        res = await _client.get(url, headers: _ua).timeout(_wait);
      }
      if (res.statusCode != 200) {
        DLog.w('search', '${url.host} HTTP ${res.statusCode}');
        return const [];
      }
      if (_cache.length > 300) _cache.clear();
      return _cache[key] =
          read(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
    } catch (e) {
      DLog.w('search', '${url.host} ${e.runtimeType}');
      return const [];
    }
  }

  // ── Addresses and named places ──────────────────────────────────────

  Future<List<Found>> addresses(String q, {LuxCam? near}) => _ask(
        Uri.https('data.geopf.fr', 'geocodage/search', {
          'q': q,
          'index': 'address,poi',
          'limit': '10',
          'autocomplete': '1',
          if (near != null) 'lat': near.lat.toStringAsFixed(4),
          if (near != null) 'lon': near.lon.toStringAsFixed(4),
        }),
        readAddresses,
      );

  static String _first(Object? v) =>
      (v is List ? (v.isEmpty ? '' : '${v.first}') : '${v ?? ''}').trim();

  static List<Found> readAddresses(Map<String, dynamic> body) {
    final out = <Found>[];
    for (final f in (body['features'] as List? ?? const []).cast<Map>()) {
      final p = f['properties'] as Map;
      final c = (f['geometry'] as Map?)?['coordinates'];
      if (c is! List || c.length < 2 || c.first is! num) continue;
      final score = (p['score'] as num?)?.toDouble() ?? 0;
      final city = _first(p['city']), code = _first(p['postcode']);
      final poi = p['_type'] == 'poi';
      final type = _first(p['type']);
      String? category;
      if (poi) {
        final kinds = (p['category'] as List? ?? const []).join(' ');
        if (RegExp("lieu-dit|zone d'habitation|quartier").hasMatch(kinds)) {
          continue;
        }
        category = _poiKind(kinds);
      } else {
        if (score < 0.4) continue;
        category = switch (type) {
          'municipality' => 'city',
          'street' || 'locality' => 'street',
          _ => null,
        };
      }
      final name = _first(poi ? p['toponym'] ?? p['name'] : p['name']);
      if (name.isEmpty) continue;
      out.add(Found(
        LuxPlace(
          name: name,
          subtitle: type == 'municipality'
              ? _first(p['context'])
              : [if (!poi) code, city].where((e) => e.isNotEmpty).join(' '),
          lat: (c[1] as num).toDouble(),
          lon: (c[0] as num).toDouble(),
          category: category,
        ),
        prior: poi ? 0.15 : (type == 'housenumber' ? 0.5 : score * 0.3),
        rank: out.length,
      ));
    }
    return out;
  }

  static String? _poiKind(String kinds) {
    const map = {
      'tramway': 'tram_stop',
      'métro': 'subway',
      'gare voyageurs': 'train_station',
      'aéroport': 'aerodrome',
      'parking': 'parking',
      'mairie': 'townhall',
      'musée': 'museum',
      'hôpital': 'hospital',
      'établissement hospitalier': 'hospital',
      'université': 'university',
      'enseignement supérieur': 'university',
      'école': 'school',
      'collège': 'school',
      'lycée': 'school',
      'stade': 'stadium',
      'parc': 'park',
      'monument': 'attraction',
    };
    for (final e in map.entries) {
      if (kinds.contains(e.key)) return e.value;
    }
    return null;
  }

  /// A French town of exactly that name.
  Future<LuxPlace?> town(String name) async {
    final list = await _ask(
      Uri.https('data.geopf.fr', 'geocodage/search',
          {'q': name, 'index': 'address', 'type': 'municipality', 'limit': '3'}),
      readAddresses,
    );
    final want = fold(name);
    for (final f in list) {
      if (fold(f.place.name) == want) return f.place;
    }
    return null;
  }

  // ── Public services ─────────────────────────────────────────────────

  Future<List<Found>> services(String q) => _ask(
        Uri.https(
          'api-lannuaire.service-public.fr',
          'api/explore/v2.1/catalog/datasets/api-lannuaire-administration/records',
          {
            'where': 'search("${q.replaceAll(RegExp(r'["\\]'), ' ')}")',
            'limit': '8',
            'select': 'nom,sigle,adresse',
          },
        ),
        readServices,
      );

  static List<Found> readServices(Map<String, dynamic> body) {
    final out = <Found>[];
    for (final r in (body['results'] as List? ?? const []).cast<Map>()) {
      final raw = r['adresse'];
      final all = raw is String ? jsonDecode(raw) : raw;
      final a = (all as List? ?? const []).cast<Map>().where((a) {
        return double.tryParse('${a['latitude']}') != null;
      }).firstOrNull;
      final name = '${r['nom'] ?? ''}'.trim();
      if (a == null || name.isEmpty) continue;
      final short = '${r['sigle'] ?? ''}'.trim();
      out.add(Found(
        LuxPlace(
          name: short.isEmpty || name.contains(short) ? name : '$short · $name',
          subtitle: [
            '${a['numero_voie'] ?? ''}'.trim(),
            '${a['code_postal'] ?? ''} ${a['nom_commune'] ?? ''}'.trim(),
          ].where((e) => e.isNotEmpty).join(', '),
          lat: double.parse('${a['latitude']}'),
          lon: double.parse('${a['longitude']}'),
          category: 'townhall',
        ),
        also: short,
        prior: 0.35,
        rank: out.length,
      ));
    }
    return out;
  }

  // ── Businesses and organisations ────────────────────────────────────

  Future<List<Found>> companies(String q) => _ask(
        Uri.https('recherche-entreprises.api.gouv.fr', 'search', {
          'q': q,
          'per_page': '6',
          'minimal': 'true',
          'include': 'siege,matching_etablissements',
          'etat_administratif': 'A',
        }),
        (b) => readCompanies(b, q),
      );

  static List<Found> readCompanies(Map<String, dynamic> body, String q) {
    final words = tokens(q);
    final out = <Found>[];
    final seen = <String>{};
    for (final r in (body['results'] as List? ?? const []).cast<Map>()) {
      final legal = '${r['nom_complet'] ?? ''}';
      // Property holdings are named after streets and sights.
      if (RegExp(r'^(SCI|SCCV|SNC|GFA)\b').hasMatch(legal)) continue;
      final short = '${r['sigle'] ?? ''}';
      final places = [
        for (final m in (r['matching_etablissements'] as List? ?? const []))
          m as Map,
        if (r['siege'] is Map) r['siege'] as Map,
      ];
      var kept = 0;
      for (final e in places) {
        final lat = double.tryParse('${e['latitude']}');
        final lon = double.tryParse('${e['longitude']}');
        if (lat == null || lon == null || e['etat_administratif'] != 'A') {
          continue;
        }
        final signs = e['liste_enseignes'];
        final sign = signs is List && signs.isNotEmpty
            ? '${signs.first}'
            : '${e['nom_commercial'] ?? ''}';
        final shown = sign.isNotEmpty
            ? sign
            : legal.replaceAll(RegExp(r'\s*\(.*\)\s*$'), '');
        // The words must name the business, not only its address.
        if (hits(words, '$shown $legal $short') == 0) continue;
        final address = '${e['adresse'] ?? ''}';
        if (!seen.add(fold('$shown|$address'))) continue;
        out.add(Found(
          LuxPlace(
            name: short.isNotEmpty && fold(shown) != fold(short)
                ? '$short · ${nice(shown)}'
                : nice(shown),
            subtitle: nice(address),
            lat: lat,
            lon: lon,
            category: 'office',
          ),
          also: '$legal $short',
          rank: out.length,
        ));
        if (++kept >= 3) break;
      }
    }
    return out;
  }

  // ── Wikipedia ───────────────────────────────────────────────────────

  /// Full text, so that "Trocadero Paris" finds things in and around it.
  Future<List<Found>> articles(String q, String lang, {LuxPlace? around}) =>
      _ask(
        Uri.https('$lang.wikipedia.org', '/w/api.php', {
          'action': 'query',
          'format': 'json',
          'formatversion': '2',
          'generator': 'search',
          'gsrsearch': around == null
              ? q
              : '$q nearcoord:30km,${around.lat.toStringAsFixed(3)},'
                  '${around.lon.toStringAsFixed(3)}',
          'gsrlimit': '10',
          'prop': 'coordinates|description',
          'colimit': '10',
          'coprop': 'type',
        }),
        (b) => readArticles(b, q),
      );

  static List<Found> readArticles(Map<String, dynamic> body, String q) {
    final pages = [
      ...((body['query'] as Map?)?['pages'] as List? ?? const [])
          .cast<Map<String, dynamic>>(),
    ]..sort((a, b) => (a['index'] as int).compareTo(b['index'] as int));
    final words = tokens(q);
    final out = <Found>[];
    for (final p in pages) {
      final c = (p['coordinates'] as List?)?.firstOrNull as Map?;
      if (c == null) continue;
      final full = '${p['title']}';
      final about = '${p['description'] ?? ''}';
      final type = c['type'] as String?;
      final named = hits(words, full);
      final metro = RegExp('метро|métro|metro|station', caseSensitive: false)
          .hasMatch('$full $about');
      // Battles and expeditions have coordinates too, but no type.
      if (type == null && !metro) continue;
      if (named == 0 && (p['index'] as int) > 2) continue;
      out.add(Found(
        LuxPlace(
          name: full.replaceAll(RegExp(r'\s*\([^)]*\)$'), ''),
          subtitle: about,
          lat: (c['lat'] as num).toDouble(),
          lon: (c['lon'] as num).toDouble(),
          category: switch (type) {
            'city' when isTown(about) => 'city',
            'airport' => 'airport',
            'railwaystation' => 'train_station',
            _ => metro ? 'subway' : 'attraction',
          },
        ),
        also: named == 0 ? q : full,
        prior: named == 0
            ? 0
            : type == 'city'
                ? 0.2
                : (type == null ? 0.25 : 0.45),
        rank: out.length,
      ));
    }
    return out;
  }
}
