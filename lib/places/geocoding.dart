/// Place search and addresses: Photon, Wikipedia, open registers, Nominatim.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/strings.dart';
import '../offline/address_book.dart';
import '../offline/place_index.dart';
import 'address.dart';
import 'place_media.dart';
import 'place_sources.dart';
import 'search_text.dart';
import 'wiki_places.dart';

class Geocoding {
  Geocoding({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  static const _ua = {'User-Agent': 'Navigo/3.0 (Android; navigator app)'};

  late final WikiPlaces _wiki = WikiPlaces(_client);

  late final PlaceSources _open = PlaceSources(_client);

  Future<List<LuxPlace>> suggest(
    String query, {
    LuxCam? near,
    String? language,
    bool submitted = false,
  }) =>
      live(query, near: near, language: language, submitted: submitted).last;

  /// Asks every source at once: first the quick answer, then the full one.
  /// Nominatim forbids type-ahead, so it is asked only when the user has
  /// finished ([submitted]) and nothing else was found.
  Stream<List<LuxPlace>> live(
    String query, {
    LuxCam? near,
    String? language,
    bool submitted = false,
  }) async* {
    final q = query.trim();
    if (q.length < 2) {
      yield const [];
      return;
    }
    final lang = (language ?? 'en').toLowerCase().split(RegExp('[-_]')).first;
    final russian = cyrillic.hasMatch(q);
    final wikiLang = russian ? 'ru' : lang;
    // Photon itself knows names in English, French and German.
    final foreign = _photonLang(lang) == 'default' || russian;
    final france =
        near == null ? lang == 'fr' : PlaceSources.inFrance(near.lat, near.lon);
    final words = tokens(q);
    final wordy = q.length >= 3 && !RegExp(r'^\d').hasMatch(q);

    Future<List<LuxPlace>> photon(String text, LuxCam? at) => _photonOff
        ? Future.value(<LuxPlace>[])
        : _photon(text, near: at, language: language)
            .timeout(Duration(milliseconds: submitted ? 6000 : 2800))
            .catchError((Object e) {
          DLog.w('search', 'photon $e');
          // Asking on while it refuses only makes the refusal longer.
          _photonPause = DateTime.now().add(const Duration(minutes: 2));
          return <LuxPlace>[];
        });

    // What is on the device needs no network and comes first.
    final own = await Future.wait([
      if (!russian && q.length > 2) AddressBook.I.find(q, near: near),
      if (q.length > 2) PlaceIndex.find(q, near: near),
    ]);
    final kept = [for (final l in own) ...l];
    if (kept.isNotEmpty) {
      yield order(kept, words, anchor: near, near: near);
    }
    final townF = _where(q, wikiLang, france || !russian);
    final basic = Future.wait([
      photon(q, near),
      if (foreign) _wiki.find(q, wikiLang) else Future.value(<LuxPlace>[]),
    ]).then((r) => blend(r[0], r[1], q, near: near));
    final open = Future.wait([
      if (france && !russian && q.length > 2) _open.addresses(q, near: near),
      if (france && !russian && wordy) _open.services(q),
      if (france && !russian && wordy) _open.companies(q),
    ]);

    // Whichever answers first is shown at once, the rest joins it.
    final first = await Future.any([
      basic,
      open.then((l) => order([...kept, for (final s in l) ...s], words,
          anchor: near, near: near)),
    ]);
    if (first.length > kept.length) yield first;
    final quick = await basic;
    if (first.isEmpty && kept.isEmpty && quick.isNotEmpty) yield quick;

    final town = await townF;
    final inTown = town == null
        ? const <List<Found>>[]
        : await Future.wait([
            photon(town.what, _cam(town.at)).then(_ranked),
            if (russian || foreign)
              _open.articles(town.what, wikiLang, around: town.at),
            if (!russian && PlaceSources.inFrance(town.at.lat, town.at.lon)) ...[
              _open.services(town.what),
              _open.companies(town.what),
              _open.addresses(town.what, near: _cam(town.at)),
            ],
          ]);
    final text = russian && wordy && (town != null || quick.length < 3)
        ? await _open.articles(q, 'ru')
        : const <Found>[];
    var all = order(
      [
        ..._ranked(quick),
        ...kept,
        for (final l in await open) ...l,
        for (final l in inTown) ...l,
        ...text,
      ],
      words,
      what: town == null ? null : tokens(town.what),
      anchor: town == null ? near : _cam(town.at),
      near: near,
    );
    if (all.isEmpty && russian) {
      all = await photon(toLatin(q), near);
    }
    if ((all.isEmpty || _photonOff) && submitted) {
      try {
        final more = await PlaceMedia.politely(
            () => search(q, near: near, language: language));
        all = order([..._ranked(all), ..._ranked(more)], words,
            anchor: near, near: near);
      } catch (e) {
        DLog.w('search', 'nominatim $e');
      }
    }
    DLog.w('search', 'found quick=${quick.length} all=${all.length} '
        'town=${town != null}');
    yield all;
  }

  static DateTime? _photonPause;
  static bool get _photonOff =>
      _photonPause?.isAfter(DateTime.now()) ?? false;

  static LuxCam _cam(LuxPlace p) => LuxCam(lat: p.lat, lon: p.lon, zoom: 12);

  static List<Found> _ranked(List<LuxPlace> l) => [
        for (final (i, p) in l.indexed)
          Found(p, prior: _major[p.category] ?? 0, rank: i),
      ];

  static final Map<String, LuxPlace> _knownTowns = {};

  /// "ofpra paris": the town in the text and what is wanted there.
  Future<({String what, LuxPlace at})?> _where(
      String q, String lang, bool french) async {
    final all = splits(q);
    if (all.isEmpty) return null;
    Future<LuxPlace?> ask(String name) async {
      if (french && !cyrillic.hasMatch(name)) {
        final t = await _open.town(name);
        if (t != null) return t;
      }
      final want = fold(name);
      final l = await _wiki.find(name, lang);
      // The best known bearer of the name decides: the Louvre is a museum
      // although a village is called so too.
      final top = l.where((p) => fold(p.name) == want).firstOrNull;
      return top?.category == 'city' ? top : null;
    }

    Future<LuxPlace?> look(String name) async {
      final key = '$lang|${fold(name)}';
      if (_knownTowns.containsKey(key)) return _knownTowns[key];
      final t = await ask(name);
      if (t != null) _knownTowns[key] = t;
      return t;
    }

    final found = <LuxPlace?>[];
    for (final s in all.take(3)) {
      if (french && !cyrillic.hasMatch(q)) break;
      // Wikipedia limits how much is asked at once: one name after another.
      found.add(await look(s.where));
      if (found.last != null) break;
    }
    if (found.isEmpty) {
      found.addAll(
          await Future.wait([for (final s in all.take(3)) look(s.where)]));
    }
    for (final (i, t) in found.indexed) {
      if (t != null) return (what: all[i].what, at: t);
    }
    return null;
  }

  /// The town meant by [name], for "pharmacy lyon".
  Future<LuxPlace?> town(String name, {LuxCam? near, String? language}) async {
    final list = await suggest(name, near: near, language: language);
    return list.where((p) => _towns.contains(p.category)).firstOrNull ??
        list.firstOrNull;
  }

  /// One list out of all sources: matching words first, then what is near
  /// [anchor], then what people usually mean.
  static List<LuxPlace> order(
    List<Found> all,
    List<String> words, {
    List<String>? what,
    LuxCam? anchor,
    LuxCam? near,
  }) {
    final latin = !words.any(cyrillic.hasMatch);
    double score(Found f) {
      final p = f.place;
      final name = '${p.name} ${f.also}';
      var named = hits(what ?? words, name);
      // A server matched across scripts, letters cannot tell how well.
      if (named == 0 && !latin && !cyrillic.hasMatch(name)) named = 0.6;
      final whole = hits(words, '$name ${p.subtitle}');
      final km =
          anchor == null ? null : _km(anchor.lat, anchor.lon, p.lat, p.lon);
      var s = 1.3 * named + 0.7 * whole + f.prior - f.rank * 0.03;
      s += _nearBoost(km) * (what == null ? 0.8 : 1.1);
      if (fold(p.name) == (what ?? words).join(' ')) s += 0.4;
      // "Gare de Lyon" is not a station in Lyon.
      if (what != null && hits(words, p.name) == 1) s += 0.6;
      if (named == 0 && what != null) s -= 2;
      return s;
    }

    // Asked for in a town: the same name elsewhere is only in the way.
    double off(Found f) =>
        _km(anchor!.lat, anchor.lon, f.place.lat, f.place.lon);
    if (what != null && anchor != null && all.any((f) => off(f) < 40)) {
      all = [
        for (final f in all)
          if (off(f) < 60 || hits(words, f.place.name) == 1) f,
      ];
    }
    final scored = [for (final f in all) (score(f), f.place)]
      ..sort((a, b) => b.$1.compareTo(a.$1));
    final out = <LuxPlace>[];
    for (final (s, p) in scored) {
      if (s < 0.75 && out.length >= (s < 0 ? 1 : 3)) break;
      final name = fold(p.name);
      final twin = out.any((o) {
        final km = _km(o.lat, o.lon, p.lat, p.lon);
        final other = fold(o.name);
        if (other == name) return km < (p.category == 'street' ? 3 : 0.4);
        return km < 0.25 && (other.contains(name) || name.contains(other));
      });
      if (twin) continue;
      out.add(LuxPlace(
        name: p.name,
        subtitle: p.subtitle,
        lat: p.lat,
        lon: p.lon,
        kind: p.kind,
        category: p.category,
        distanceKm: near == null ? null : _km(near.lat, near.lon, p.lat, p.lon),
      ));
      if (out.length >= 14) break;
    }
    return out;
  }

  /// Gives the hits their names in the app language and adds what Photon
  /// does not have.
  static List<LuxPlace> blend(List<LuxPlace> main, List<LuxPlace> wiki, String q,
      {LuxCam? near}) {
    final out = [...main];
    final needle = fold(q);
    var top = 0;
    for (final w in wiki) {
      final city = w.category == 'city';
      final i = out.indexWhere((p) =>
          _km(p.lat, p.lon, w.lat, w.lon) < (city ? 12 : 0.4) &&
          (!city || _towns.contains(p.category)));
      if (i >= 0) {
        final p = out[i];
        if (cyrillic.hasMatch(w.name) == cyrillic.hasMatch(p.name)) continue;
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
      if (fold(w.name) == needle && city) {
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
      'lang': cyrillic.hasMatch(q) ? 'default' : _photonLang(language),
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
    final needle = fold(q);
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
      final n = fold(name);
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
      if (PlaceSources.inFrance(lat, lon)) _reverseFrance,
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
