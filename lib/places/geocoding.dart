/// Place search and addresses: Photon, Wikipedia, Nominatim.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/strings.dart';
import 'address.dart';
import 'place_media.dart';
import 'wiki_places.dart';

class Geocoding {
  Geocoding({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  static const _ua = {'User-Agent': 'Navigo/3.0 (Android; navigator app)'};

  late final WikiPlaces _wiki = WikiPlaces(_client);

  /// Photon and Wikipedia while typing. Nominatim forbids type-ahead, so it
  /// is asked only when the user has finished ([submitted]).
  Future<List<LuxPlace>> suggest(
    String query, {
    LuxCam? near,
    String? language,
    bool submitted = false,
  }) async {
    final q = query.trim();
    if (q.length < 2) return [];
    final lang = (language ?? 'en').toLowerCase().split(RegExp('[-_]')).first;
    // Photon itself knows names in English, French and German.
    final foreign = _photonLang(lang) == 'default' || _cyrillic.hasMatch(q);
    final wiki = foreign
        ? _wiki.find(q, _cyrillic.hasMatch(q) ? 'ru' : lang)
        : Future.value(const <LuxPlace>[]);
    var main = <LuxPlace>[];
    try {
      main = await _photon(q, near: near, language: language);
    } catch (e) {
      DLog.w('search', 'photon $e');
    }
    if (main.isEmpty && submitted) {
      try {
        main = await search(q, near: near, language: language);
      } catch (e) {
        DLog.w('search', 'nominatim $e');
      }
    }
    return blend(main, await wiki, q, near: near);
  }

  /// Gives the hits their names in the app language and adds what Photon
  /// does not have.
  static List<LuxPlace> blend(List<LuxPlace> main, List<LuxPlace> wiki, String q,
      {LuxCam? near}) {
    final out = [...main];
    final needle = _fold(q);
    var top = 0;
    for (final w in wiki) {
      final city = w.category == 'city';
      final i = out.indexWhere((p) =>
          _km(p.lat, p.lon, w.lat, w.lon) < (city ? 12 : 0.4) &&
          (!city || _towns.contains(p.category)));
      if (i >= 0) {
        final p = out[i];
        if (_cyrillic.hasMatch(w.name) == _cyrillic.hasMatch(p.name)) continue;
        out[i] = LuxPlace(
          name: w.name,
          subtitle: {p.name, p.subtitle}.where((e) => e.isNotEmpty).join(', '),
          lat: p.lat,
          lon: p.lon,
          kind: p.kind,
          distanceKm: p.distanceKm,
          category: p.category,
        );
        continue;
      }
      final hit = LuxPlace(
        name: w.name,
        subtitle: w.subtitle,
        lat: w.lat,
        lon: w.lon,
        category: w.category,
        distanceKm:
            near == null ? null : _km(near.lat, near.lon, w.lat, w.lon),
      );
      if (_fold(w.name) == needle && city) {
        out.insert(top++, hit);
      } else {
        out.add(hit);
      }
    }
    return out.take(12).toList();
  }

  static const _towns = {
    'city', 'town', 'village', 'capital', 'municipality', 'administrative',
  };

  static const _junk = {
    'platform', 'vending_machine', 'footway', 'bicycle_parking', 'bench',
    'waste_basket', 'entrance', 'stop_position', 'stop_area', 'cycleway',
    'path', 'steps', 'service', 'parking_entrance', 'charging_point',
    'post_box', 'telephone', 'atm', 'recycling', 'shelter', 'gas',
    'motorcycle_parking', 'parking_space', 'construction',
  };

  static const _major = {
    'train_station': 0.9, 'station': 0.7, 'aerodrome': 0.9, 'airport': 0.9,
    'theatre': 0.6, 'museum': 0.6, 'attraction': 0.5, 'castle': 0.5,
    'cathedral': 0.5, 'university': 0.5, 'hospital': 0.5, 'stadium': 0.5,
    'mall': 0.55, 'department_store': 0.5, 'supermarket': 0.5,
    'city': 0.8, 'town': 0.7, 'village': 0.5, 'suburb': 0.4,
    'park': 0.3, 'zoo': 0.5, 'cinema': 0.35, 'library': 0.3,
    'townhall': 0.35, 'place_of_worship': 0.25, 'monument': 0.35,
    'tram_stop': -0.15, 'bus_stop': -0.3, 'fuel': -0.1,
    'bicycle_rental': -0.3, 'yes': -0.25, 'retail': -0.25,
    'locality': -0.3, 'hamlet': -0.2, 'playground': -0.3, 'artwork': -0.2,
    'toilets': -0.4, 'tower': 0.4, 'capital': 0.9,
  };

  static const _keys = {
    'amenity', 'shop', 'tourism', 'leisure', 'historic', 'railway',
    'aeroway', 'office', 'craft', 'healthcare', 'place', 'highway',
    'building', 'natural', 'public_transport', 'landuse', 'man_made',
  };

  Future<List<LuxPlace>> _photon(
    String q, {
    LuxCam? near,
    String? language,
  }) async {
    final params = <String, String>{
      'q': q,
      'limit': '24',
      'lang': _cyrillic.hasMatch(q) ? 'default' : _photonLang(language),
      if (near != null) 'lat': near.lat.toStringAsFixed(5),
      if (near != null) 'lon': near.lon.toStringAsFixed(5),
      if (near != null) 'zoom': '12',
    };
    final res = await _client
        .get(Uri.https('photon.komoot.io', 'api', params), headers: _ua)
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) throw Exception('photon HTTP ${res.statusCode}');
    final feats = (jsonDecode(res.body) as Map<String, dynamic>)['features'];
    if (feats is! List) return [];
    final hits = <_Hit>[];
    final needle = _fold(q);
    for (var i = 0; i < feats.length; i++) {
      final f = feats[i] as Map<String, dynamic>;
      final p = f['properties'];
      final geom = f['geometry'];
      if (p is! Map || geom is! Map) continue;
      final coords = geom['coordinates'];
      if (coords is! List || coords.length < 2) continue;
      final lon = (coords[0] as num).toDouble();
      final lat = (coords[1] as num).toDouble();
      String s(String k) => (p[k] as String?)?.trim() ?? '';
      final key = s('osm_key'), value = s('osm_value');
      if (_junk.contains(value) && key != 'place') continue;
      if (key == 'building' && s('name').isEmpty) continue;
      final street = [
        s('street'),
        s('housenumber'),
      ].where((e) => e.isNotEmpty).join(' ');
      final name = [
        s('name'),
        street,
        s('city'),
        s('state'),
        s('country'),
      ].firstWhere((e) => e.isNotEmpty, orElse: () => '');
      if (name.isEmpty) continue;
      final sub = [
        street,
        s('city').isNotEmpty ? s('city') : s('county'),
        if (near == null || _km(near.lat, near.lon, lat, lon) > 150)
          s('country'),
      ].where((e) => e.isNotEmpty && e != name).toSet().join(', ');
      final km = near == null ? null : _km(near.lat, near.lon, lat, lon);
      final cat = key == 'highway'
          ? 'street'
          : (_keys.contains(key) ? value : null);
      final n = _fold(name);
      final w = _major[value] ?? 0;
      var near0 = _nearBoost(km);
      if (w >= 0.5 && near0 < 0.2) near0 = 0.2;
      var score = -i * 0.03 + w + near0;
      if (n == needle) score += 0.15;
      if (n.startsWith(needle)) score += 0.1;
      hits.add(_Hit(
        score,
        i,
        LuxPlace(
          name: name,
          subtitle: sub,
          lat: lat,
          lon: lon,
          kind: 'place',
          distanceKm: km,
          category: cat,
        ),
      ));
    }
    hits.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.rank.compareTo(b.rank);
    });
    final out = <LuxPlace>[];
    for (final h in hits) {
      final p = h.place;
      final dup = out.any((o) =>
          o.name.toLowerCase() == p.name.toLowerCase() &&
          (o.category == p.category ||
              (o.category == 'street' && p.category == 'street') ||
              const {'tram_stop', 'bus_stop', 'station'}.contains(p.category)) &&
          _km(o.lat, o.lon, p.lat, p.lon) < (p.category == 'street' ? 3 : 0.4));
      if (dup) continue;
      out.add(p);
      if (out.length >= 10) break;
    }
    return out;
  }

  static double _nearBoost(double? km) => switch (km) {
    null => 0,
    <= 5 => 0.8,
    <= 25 => 0.6,
    <= 100 => 0.35,
    <= 400 => 0.1,
    _ => -0.3,
  };

  static const _accents = {
    'à': 'a', 'â': 'a', 'ä': 'a', 'á': 'a', 'ã': 'a', 'ç': 'c', 'é': 'e',
    'è': 'e', 'ê': 'e', 'ë': 'e', 'î': 'i', 'ï': 'i', 'í': 'i', 'ô': 'o',
    'ö': 'o', 'ó': 'o', 'õ': 'o', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ú': 'u',
    'ÿ': 'y', 'ñ': 'n', 'œ': 'oe', 'æ': 'ae', 'ß': 'ss', 'ё': 'е',
    '-': ' ', "'": ' ', '’': ' ',
  };

  static String _fold(String s) {
    final b = StringBuffer();
    for (final ch in s.toLowerCase().split('')) {
      b.write(_accents[ch] ?? ch);
    }
    return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static final _cyrillic = RegExp(r'[\u0400-\u04FF]');

  static String _photonLang(String? tag) {
    final code = (tag ?? 'en').toLowerCase();
    if (code.startsWith('fr')) return 'fr';
    if (code.startsWith('de')) return 'de';
    if (code.startsWith('en')) return 'en';
    return 'default';
  }

  Future<List<LuxPlace>> search(
    String query, {
    LuxCam? near,
    String? language,
  }) async {
    if (query.trim().length < 2) return [];
    final params = <String, String>{
      'q': query.trim(),
      'format': 'jsonv2',
      'limit': '12',
      'addressdetails': '1',
      if (language != null && language.isNotEmpty) 'accept-language': language,
      if (near != null) 'viewbox': _viewbox(near),
      if (near != null) 'bounded': '0',
    };
    final url = Uri.https('nominatim.openstreetmap.org', 'search', params);
    final res = await _client
        .get(url, headers: _ua)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    final list = jsonDecode(res.body) as List;
    final scored = <_Hit>[];
    for (var i = 0; i < list.length; i++) {
      final j = list[i] as Map<String, dynamic>;
      final lat = double.parse(j['lat'] as String);
      final lon = double.parse(j['lon'] as String);
      final parts = (j['display_name'] as String).split(',');
      final name = parts.first.trim();
      final sub = parts.length > 2
          ? parts.sublist(1, parts.length - 1).join(',').trim()
          : '';
      final km = near == null ? null : _km(near.lat, near.lon, lat, lon);
      final place = LuxPlace(
        name: name,
        subtitle: sub,
        lat: lat,
        lon: lon,
        kind: 'place',
        distanceKm: km,
      );
      final importance = (j['importance'] as num?)?.toDouble() ?? 0;
      scored.add(_Hit(importance + _proximityBoost(km), i, place));
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.rank.compareTo(b.rank);
    });
    return scored.map((h) => h.place).toList();
  }

  /// ±1.5° ≈ 160 km around the anchor — the «local region» Nominatim leans
  /// the ranking towards.
  static String _viewbox(LuxCam c) {
    const d = 1.5;
    return '${c.lon - d},${c.lat + d},${c.lon + d},${c.lat - d}';
  }

  /// POI-level matches all carry an importance of ~0.0001, so any boost here
  /// orders them purely by distance; a town or landmark (0.3-1.0+) still
  /// outranks a minor local namesake.
  static double _proximityBoost(double? km) => switch (km) {
    null => 0,
    <= 5 => 0.45,
    <= 25 => 0.30,
    <= 100 => 0.18,
    <= 400 => 0.08,
    _ => 0,
  };

  static double _km(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLon = (lon2 - lon1) * math.pi / 180;
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  /// The address of a point, from whichever service answers. The name is the
  /// street and number, the subtitle the town and the coordinates.
  Future<LuxPlace> reverse(double lat, double lon, {String? language}) async {
    final ways = [
      if (lat > 41.3 && lat < 51.2 && lon > -5.3 && lon < 9.7) _reverseFrance,
      (double a, double b) => PlaceMedia.politely(
          () => _reverseNominatim(a, b, language ?? S.current.languageCode)),
      _reversePhoton,
    ];
    Object error = 'no address';
    for (final way in ways) {
      try {
        final p = await way(lat, lon);
        if (p != null) return p;
      } catch (e) {
        DLog.w('search', 'reverse $e');
        error = e;
      }
    }
    throw Exception(error);
  }

  static LuxPlace? _pin(String name, Address a, double lat, double lon) {
    final title = [name, a.street, a.city]
        .firstWhere((e) => e.isNotEmpty, orElse: () => '');
    if (title.isEmpty) return null;
    return LuxPlace(
      name: title,
      subtitle: [
        if (a.street.isNotEmpty && a.street != title) a.street,
        if (a.town.isNotEmpty && a.city != title) a.town,
        Address.point(lat, lon),
      ].join(' · '),
      lat: lat,
      lon: lon,
    );
  }

  Future<Map<String, dynamic>> _json(Uri url, int ms) async {
    final res =
        await _client.get(url, headers: _ua).timeout(Duration(milliseconds: ms));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  /// The national address base, only for points within reach of a house.
  Future<LuxPlace?> _reverseFrance(double lat, double lon) async {
    final j = await _json(
      Uri.https('data.geopf.fr', 'geocodage/reverse', {
        'lat': '$lat',
        'lon': '$lon',
        'limit': '1',
        'index': 'address',
      }),
      2000,
    );
    return parseFrance(j, lat, lon);
  }

  static LuxPlace? parseFrance(Map<String, dynamic> j, double lat, double lon) {
    final feats = j['features'];
    if (feats is! List || feats.isEmpty) return null;
    final p = (feats.first as Map)['properties'] as Map;
    if (((p['distance'] as num?) ?? 999) > 120) return null;
    String s(String k) => (p[k] as String?)?.trim() ?? '';
    return _pin(
      '',
      Address(street: s('name'), city: s('city'), postcode: s('postcode')),
      lat,
      lon,
    );
  }

  Future<LuxPlace?> _reverseNominatim(
      double lat, double lon, String language) async {
    final j = await _json(
      Uri.https('nominatim.openstreetmap.org', 'reverse', {
        'lat': '$lat',
        'lon': '$lon',
        'format': 'jsonv2',
        'zoom': '18',
        'addressdetails': '1',
        'accept-language': language,
      }),
      2500,
    );
    return parseNominatim(j, lat, lon);
  }

  static LuxPlace? parseNominatim(
      Map<String, dynamic> j, double lat, double lon) {
    final a = Address.osm(j['address'] as Map? ?? const {});
    final name = (j['name'] as String?)?.trim() ?? '';
    // The name of a road is already in the street line.
    return _pin(a.street.contains(name) ? '' : name, a, lat, lon);
  }

  Future<LuxPlace?> _reversePhoton(double lat, double lon) async {
    final j = await _json(
      Uri.https('photon.komoot.io', 'reverse', {'lat': '$lat', 'lon': '$lon'}),
      2000,
    );
    final feats = j['features'];
    if (feats is! List || feats.isEmpty) return null;
    final p = (feats.first as Map)['properties'] as Map;
    String s(String k) => (p[k] as String?)?.trim() ?? '';
    final road = s('osm_key') == 'highway' && s('street').isEmpty
        ? s('name')
        : s('street');
    return _pin(
      s('name') == road ? '' : s('name'),
      Address(
        street: Address.line(road, s('housenumber'), country: s('countrycode')),
        city: s('city'),
        postcode: s('postcode'),
      ),
      lat,
      lon,
    );
  }
}

/// One result with its local-relevance score; [rank] keeps the server order
/// as the tie-break so the sort stays deterministic.
class _Hit {
  const _Hit(this.score, this.rank, this.place);
  final double score;
  final int rank;
  final LuxPlace place;
}
