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
  DateTime? _pause;

  /// Never throws: these hits only improve the main results.
  Future<List<LuxPlace>> find(String q, String lang) async {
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
          'prop': 'coordinates|description',
          'colimit': '10',
          'coprop': 'type',
        }),
        headers: const {'User-Agent': 'Navigo/6.9 (Android; navigator app)'},
      ).timeout(const Duration(milliseconds: 2500));
      if (res.statusCode == 429) {
        _pause = DateTime.now().add(const Duration(seconds: 30));
      }
      if (res.statusCode != 200) return const [];
      if (_cache.length > 200) _cache.clear();
      return _cache[key] =
          parse(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>, q);
    } catch (_) {
      return const [];
    }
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
