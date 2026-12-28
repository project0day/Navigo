/// Cities and landmarks by their name in the app language, from Wikipedia.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/app_state.dart';
import 'search_text.dart';

class WikiPlaces {
  WikiPlaces(this._client);
  final http.Client _client;

  final Map<String, List<LuxPlace>> _cache = {};
  final Map<String, String> _signs = {};

  /// What the place asked for is called on the spot, after [find].
  String? signOf(String q, String lang) => _signs['$lang|${q.toLowerCase()}'];
  DateTime? _pause;

  /// Never throws: these hits only improve the main results.
  Future<List<LuxPlace>> find(String q, String lang, {String? signs}) async {
    if (q.length < 3 || (_pause?.isAfter(DateTime.now()) ?? false)) {
      return const [];
    }
    final key = '$lang|${q.toLowerCase()}';
    final known = _cache[key];
    if (known != null) return known;
    try {
      final res = await _client.get(
        Uri.https('$lang.wikipedia.org', '/w/api.php', {
          'action': 'query',
          'format': 'json',
          'formatversion': '2',
          'generator': 'prefixsearch',
          'gpssearch': q,
          'gpslimit': '10',
          'redirects': '1',
          'prop': 'coordinates|description|langlinks',
          'lllang': signs ?? 'en',
          'lllimit': '20',
          'colimit': '10',
          'coprop': 'type',
        }),
        headers: const {'User-Agent': 'nav/1.0'},
      ).timeout(const Duration(milliseconds: 2500));
      if (res.statusCode == 429) {
        _pause = DateTime.now().add(const Duration(seconds: 30));
      }
      if (res.statusCode != 200) return const [];
      if (_cache.length > 200) _cache.clear();
      final body =
          jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final sign = signIn(body, q);
      if (sign != null) _signs[key] = sign;
      return _cache[key] = parse(body, q);
    } catch (_) {
      return const [];
    }
  }

  /// The name in the other language, or the title when it is in Latin
  /// letters, of the article [q] stands for. Towns are found without it.
  static String? signIn(Map<String, dynamic> body, String q) {
    final want = fold(q);
    final query = body['query'] as Map?;
    final pages = (query?['pages'] as List? ?? const []).cast<Map>();
    final from = {
      for (final r in (query?['redirects'] as List? ?? const []).cast<Map>())
        '${r['to']}': fold('${r['from']}'),
    };
    String bare(Object? t) => '$t'.replaceAll(RegExp(r'\s*\(.*\)$'), '');
    Map? best;
    for (final p in pages) {
      final title = '${p['title']}';
      final known = fold(bare(title)) == want || from[title] == want;
      if (known) {
        best = p;
        break;
      }
      if (want.length >= 5 && p['index'] == 1 &&
          fold(title).startsWith(want)) {
        best = p;
      }
    }
    if (best == null) return null;
    final at = (best['coordinates'] as List?)?.firstOrNull as Map?;
    if (at?['type'] == 'city') return null;
    final there = (best['langlinks'] as List?)?.firstOrNull as Map?;
    final name = bare(there?['title'] ?? best['title']);
    return cyrillic.hasMatch(name) || name.length < 2 ? null : name;
  }

  static List<LuxPlace> parse(Map<String, dynamic> body, String q) {
    final pages = [
      ...((body['query'] as Map?)?['pages'] as List? ?? const [])
          .cast<Map<String, dynamic>>(),
    ]..sort((a, b) => (a['index'] as int).compareTo(b['index'] as int));
    final out = <LuxPlace>[];
    for (final p in pages) {
      final c = (p['coordinates'] as List?)?.firstOrNull as Map?;
      if (c == null) continue;
      final title = '${p['title']}'.replaceAll(RegExp(r'\s*\(.*\)$'), '');
      final type = c['type'] as String?;
      // Battles and treaties have coordinates too, but no type.
      if (type == null && q.length < title.length * 0.6) continue;
      final about = '${p['description'] ?? ''}';
      out.add(LuxPlace(
        name: title,
        subtitle: about,
        lat: (c['lat'] as num).toDouble(),
        lon: (c['lon'] as num).toDouble(),
        category: switch (type) {
          'city' when isTown(about) => 'city',
          'airport' => 'airport',
          'railwaystation' => 'station',
          _ => 'attraction',
        },
      ));
    }
    return out;
  }
}
