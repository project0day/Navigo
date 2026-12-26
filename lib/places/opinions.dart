/// What others say about a place: open reviews (Mangrove, CC BY 4.0) and the
/// food inspections France publishes.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/dlog.dart';
import '../core/geo_math.dart';
import 'place_store.dart';
import 'wiki.dart';

class Review {
  const Review({
    required this.stars,
    required this.at,
    this.text = '',
    this.author = '',
    this.photos = const [],
  });

  /// One to five.
  final double stars;
  final DateTime at;
  final String text, author;
  final List<String> photos;

  Map<String, dynamic> toJson() => {
        's': stars,
        't': at.millisecondsSinceEpoch,
        'o': text,
        'a': author,
        'p': photos,
      };

  static Review fromJson(Map<String, dynamic> j) => Review(
        stars: (j['s'] as num).toDouble(),
        at: DateTime.fromMillisecondsSinceEpoch(j['t'] as int),
        text: j['o'] as String,
        author: j['a'] as String,
        photos: (j['p'] as List).cast<String>(),
      );
}

enum Hygiene { excellent, good, improve, urgent }

class Opinions {
  const Opinions({this.reviews = const [], this.hygiene, this.checked});

  final List<Review> reviews;
  final Hygiene? hygiene;
  final DateTime? checked;

  bool get isEmpty => reviews.isEmpty && hygiene == null;

  double get stars =>
      reviews.fold(0.0, (s, r) => s + r.stars) / reviews.length;

  Map<String, dynamic> toJson() => {
        'r': [for (final r in reviews) r.toJson()],
        'h': hygiene?.name,
        'c': checked?.millisecondsSinceEpoch,
      };

  static Opinions fromJson(Map<String, dynamic> j) => Opinions(
        reviews: [
          for (final r in (j['r'] as List).cast<Map<String, dynamic>>())
            Review.fromJson(r),
        ],
        hygiene: Hygiene.values.asNameMap()[j['h']],
        checked: j['c'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(j['c'] as int),
      );
}

class OpinionService {
  OpinionService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _food = {
    'restaurant', 'fast_food', 'cafe', 'bar', 'bakery', 'ice_cream',
    'supermarket',
  };

  Future<Opinions> of(double lat, double lon, String name, String kind) async {
    final key = 'o|${lat.toStringAsFixed(5)}|${lon.toStringAsFixed(5)}|$name';
    final kept = PlaceStore.get(key, age: const Duration(days: 3));
    if (kept is Map<String, dynamic>) return Opinions.fromJson(kept);
    final france = lat > 41.2 && lat < 51.2 && lon > -5.3 && lon < 9.8;
    final (reviews, check) = await (
      _reviews(lat, lon, name),
      france && _food.contains(kind)
          ? _inspection(lat, lon, name)
          : Future.value((ok: true, found: null)),
    ).wait;
    final out = Opinions(
      reviews: reviews ?? const [],
      hygiene: check.found?.$1,
      checked: check.found?.$2,
    );
    if (reviews != null && check.ok) PlaceStore.put(key, out.toJson());
    return out;
  }

  Future<Object?> _json(Uri url) async {
    try {
      final res = await _client.get(url, headers: const {
        'User-Agent': 'nav/1.0',
      }).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) return jsonDecode(utf8.decode(res.bodyBytes));
      DLog.w('place', 'opinions ${url.host} http ${res.statusCode}');
    } catch (e) {
      DLog.w('place', 'opinions ${url.host} ${e.runtimeType}');
    }
    return null;
  }

  Future<List<Review>?> _reviews(double lat, double lon, String name) async {
    const d = 0.0012;
    final j = await _json(Uri.https('api.mangrove.reviews', '/geo', {
      'xmin': (lon - d * 1.4).toStringAsFixed(5),
      'xmax': (lon + d * 1.4).toStringAsFixed(5),
      'ymin': (lat - d).toStringAsFixed(5),
      'ymax': (lat + d).toStringAsFixed(5),
    }));
    return j is Map ? parseReviews(j, lat, lon, name) : null;
  }

  static List<Review> parseReviews(
      Map body, double lat, double lon, String name) {
    final out = <Review>[];
    for (final r in (body['reviews'] as List? ?? const []).whereType<Map>()) {
      final p = r['payload'];
      if (p is! Map) continue;
      final about = Uri.tryParse('${p['sub']}');
      final q = about?.queryParameters['q'] ?? '';
      if (!_same(name, q)) continue;
      final at = r['geo'] is Map ? r['geo']['coordinates'] : null;
      if (at is! Map || at['lat'] is! num || at['lon'] is! num) continue;
      if (distanceM(lat, lon, (at['lat'] as num).toDouble(),
              (at['lon'] as num).toDouble()) >
          120) {
        continue;
      }
      final rating = p['rating'], when = p['iat'];
      if (rating is! num || when is! num) continue;
      final meta = p['metadata'] is Map ? p['metadata'] as Map : const {};
      out.add(Review(
        stars: (rating / 20).clamp(1.0, 5.0).toDouble(),
        at: DateTime.fromMillisecondsSinceEpoch(when.toInt() * 1000),
        text: '${p['opinion'] ?? ''}'.trim(),
        author: '${meta['nickname'] ?? ''}'.trim(),
        photos: [
          for (final i in (p['images'] is List ? p['images'] as List : const []))
            if (i is Map && '${i['src']}'.startsWith('https://')) '${i['src']}',
        ],
      ));
    }
    out.sort((a, b) {
      final said = (b.text.isEmpty ? 0 : 1) - (a.text.isEmpty ? 0 : 1);
      return said != 0 ? said : b.at.compareTo(a.at);
    });
    return out;
  }

  static bool _same(String a, String b) =>
      WikiService.nameMatches(a, b) && WikiService.nameMatches(b, a);

  Future<({bool ok, (Hygiene, DateTime)? found})> _inspection(
      double lat, double lon, String name) async {
    final p = "geom'POINT(${lon.toStringAsFixed(5)} ${lat.toStringAsFixed(5)})'";
    final j = await _json(Uri.https(
      'dgal.opendatasoft.com',
      '/api/explore/v2.1/catalog/datasets/export_alimconfiance/records',
      {
        'select': 'app_libelle_etablissement,enseigne,synthese_eval_sanit,'
            'date_inspection',
        'where': 'within_distance(geores, $p, 90m)',
        'order_by': 'date_inspection desc',
        'limit': '60',
      },
    ));
    return j is Map
        ? (ok: true, found: parseInspection(j, name))
        : (ok: false, found: null);
  }

  /// The latest inspection of this very place.
  static (Hygiene, DateTime)? parseInspection(Map body, String name) {
    (Hygiene, DateTime)? best;
    for (final r in (body['results'] as List? ?? const []).whereType<Map>()) {
      final names = [r['app_libelle_etablissement'], r['enseigne']];
      if (!names.whereType<String>().any((n) => _same(name, n))) continue;
      final at = DateTime.tryParse('${r['date_inspection']}');
      final said = '${r['synthese_eval_sanit']}'.toLowerCase();
      final h = said.startsWith('tr')
          ? Hygiene.excellent
          : said.startsWith('satis')
              ? Hygiene.good
              : said.contains('urgente')
                  ? Hygiene.urgent
                  : said.contains('liorer')
                      ? Hygiene.improve
                      : null;
      if (at == null || h == null) continue;
      if (best == null || at.isAfter(best.$2)) best = (h, at);
    }
    return best;
  }
}
