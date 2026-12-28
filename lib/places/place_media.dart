library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../route/overpass.dart';
import 'address.dart';
import 'pack_places.dart';
import '../core/app_state.dart';
import 'french_places.dart';
import 'nearby.dart';
import 'place_facts.dart';
import 'place_store.dart';
import 'wiki.dart';

class PlaceDetails {
  const PlaceDetails({
    this.address = '',
    this.street = '',
    this.name,
    this.openingHours,
    this.country,
    this.phone,
    this.website,
    this.cuisine,
    this.wheelchair,
    this.osmType,
    this.osmId,
    this.wikidata,
    this.imageTag,
    this.commonsTag,
    this.wikiTag,
    this.addrType,
    this.identityStripped = false,
    this.tags = const {},
  });

  /// Every OSM tag of the object (amenities, menu, e-mail…).
  final Map<String, String> tags;

  final String address;

  /// Street and house number.
  final String street;

  final String? name;
  final String? openingHours;

  /// Two small letters, for public holidays.
  final String? country;
  final String? phone;
  final String? website;

  final String? cuisine;
  final String? wheelchair;

  final String? osmType;
  final int? osmId;

  final String? wikidata;

  final String? imageTag;

  final String? commonsTag;

  final String? wikiTag;

  final String? addrType;

  /// v6.1: true when the Nominatim object did NOT match the tapped name —
  /// all personal fields were dropped (they belonged to another object).
  final bool identityStripped;

  Map<String, dynamic> toJson() => {
        'address': address,
        'street': street,
        'name': name,
        'openingHours': openingHours,
        'country': country,
        'phone': phone,
        'website': website,
        'cuisine': cuisine,
        'wheelchair': wheelchair,
        'osmType': osmType,
        'osmId': osmId,
        'wikidata': wikidata,
        'imageTag': imageTag,
        'commonsTag': commonsTag,
        'wikiTag': wikiTag,
        'addrType': addrType,
        'identityStripped': identityStripped,
        'tags': tags,
      };

  static PlaceDetails fromJson(Map<String, dynamic> j) => PlaceDetails(
        address: j['address'] as String? ?? '',
        street: j['street'] as String? ?? '',
        name: j['name'] as String?,
        openingHours: j['openingHours'] as String?,
        country: j['country'] as String?,
        phone: j['phone'] as String?,
        website: j['website'] as String?,
        cuisine: j['cuisine'] as String?,
        wheelchair: j['wheelchair'] as String?,
        osmType: j['osmType'] as String?,
        osmId: j['osmId'] as int?,
        wikidata: j['wikidata'] as String?,
        imageTag: j['imageTag'] as String?,
        commonsTag: j['commonsTag'] as String?,
        wikiTag: j['wikiTag'] as String?,
        addrType: j['addrType'] as String?,
        identityStripped: j['identityStripped'] == true,
        tags: ((j['tags'] as Map?) ?? const {}).cast<String, String>(),
      );

  /// The point answered with something else than the place itself.
  bool get isNeighbour => identityStripped || (name ?? '').isEmpty;

  bool get hasAny =>
      address.isNotEmpty ||
      (name != null && name!.isNotEmpty) ||
      openingHours != null ||
      phone != null ||
      website != null ||
      cuisine != null ||
      wheelchair != null;
}

class PlaceBundle {
  const PlaceBundle({required this.details, this.wiki});
  final PlaceDetails details;
  final PlaceWiki? wiki;
}

/// v6.1: progressive load — the card shows each block the moment ITS
/// future resolves, instead of waiting for the whole bundle.
class SplitBundle {
  const SplitBundle({required this.details, required this.wiki});

  /// Address / hours / phone / website — usually first (one Nominatim
  /// call).
  final Future<PlaceDetails> details;

  /// Wikipedia block + photos — lands when the enrichment chain is done.
  final Future<PlaceWiki?> wiki;
}

class PlaceMedia {
  PlaceMedia({http.Client? client, Overpass? overpass, WikiService? wiki})
      : _client = client ?? http.Client(),
        _overpass = overpass ?? Overpass(),
        _wiki = wiki ?? WikiService(client: client);

  static const _ua = {
    // Same compliant UA as WikiService — Wikimedia 403s generic clients.
    'User-Agent':
        'nav/1.0',
  };

  final http.Client _client;
  final Overpass _overpass;
  final WikiService _wiki;

  /// v6.1: session cache — re-tapping the same place costs ZERO network.
  static final Map<String, PlaceBundle> _cache = {};
  static final Map<String, PlaceDetails> _named = {};

  static final _pmxFile = RegExp(
      r'^(https://[^/]*panoramax[^/]*)/(?:main-pictures|images)/(.+)\.jpe?g$');
  static final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

  /// Pictures people tied to this very object on the map.
  static List<String> picturesOf(Map<String, String> tags) {
    final out = <String>{};
    for (final e in tags.entries) {
      final what = e.key.split(':').first;
      for (final v in e.value.split(';').map((v) => v.trim())) {
        if (what == 'panoramax' && _uuid.hasMatch(v)) {
          out.add('https://api.panoramax.xyz/api/pictures/$v/sd.jpg');
        }
        if (what != 'image' || !v.startsWith('http')) continue;
        final m = _pmxFile.firstMatch(v);
        if (m == null) {
          out.add(v);
        } else if (m[1]!.contains('storage')) {
          out.add('${m[1]}/derivates/${m[2]}/sd.jpg');
        } else {
          final id = m[2]!.split('/');
          out.add('${m[1]}/api/pictures/${id.take(4).join()}-${id.last}/sd.jpg');
        }
      }
    }
    return out.toList();
  }

  static Future<void> _nomQueue = Future<void>.value();
  static DateTime _lastNom = DateTime.fromMillisecondsSinceEpoch(0);

  /// Nominatim allows one request a second.
  static Future<T> politely<T>(Future<T> Function() run) {
    final task = _nomQueue.then((_) async {
      final wait =
          const Duration(milliseconds: 1050) - DateTime.now().difference(_lastNom);
      if (wait > Duration.zero) {
        await Future<void>.delayed(wait);
      }
      _lastNom = DateTime.now();
      return run();
    });
    // The chain must survive failures of individual tasks.
    _nomQueue = task.then((_) {}, onError: (_) {});
    return task;
  }

  SplitBundle bundleSplit({
    required double lat,
    required double lon,
    required String name,
    String? category,
    String locale = 'ru',
    void Function(List<String> urls, int rank)? onPhotos,
    void Function(PlaceWiki w)? onWiki,
  }) {
    final key =
        '${lat.toStringAsFixed(5)}|${lon.toStringAsFixed(5)}|'
        '${name.trim().toLowerCase()}|$locale';
    final hit = _cache[key];
    if (hit != null) {
      return SplitBundle(
        details: Future<PlaceDetails>.value(hit.details),
        wiki: Future<PlaceWiki?>.value(hit.wiki),
      );
    }
    PlaceWiki? kept(int days) {
      final j = PlaceStore.get('w3|$key', age: Duration(days: days));
      return j is Map<String, dynamic> ? PlaceWiki.fromJson(j) : null;
    }

    // Few pictures may only mean a bad connection: asked again soon.
    final full = kept(30);
    final known = full != null && full.photos.length > 2 ? full : kept(2);
    if (known != null) {
      onWiki?.call(known);
      if (known.photos.isNotEmpty) onPhotos?.call(known.photos, 0);
    }
    // The tile class of the TAP — «city» means the user tapped a city
    // label (translations of settlement names must not be stripped).
    final tappedCityLike = WikiService.settled(category);
    if (known == null && onWiki != null && name.trim().length >= 3) {
      _wiki
          .quickPage(
            lat: lat,
            lon: lon,
            name: name,
            category: category,
            locale: locale,
          )
          .then((w) {
        if (w != null) onWiki(w);
      }).catchError((_) {});
    }
    final early = known == null && name.trim().length >= 4
        ? _wiki.commonsNear(lat, lon, name.trim(), category: category)
        : null;
    final detF = details(
      lat,
      lon,
      tappedName: name,
      tappedCityLike: tappedCityLike,
      locale: locale,
    );
    final wikiF = known != null ? Future<PlaceWiki?>.value(known) : detF
        .then((det) => _enrichFor(
              lat: lat,
              lon: lon,
              tappedName: name,
              category: category,
              det: det,
              locale: locale,
              commonsEarly: early,
              onPhotos: onPhotos,
            ))
        .catchError((_) => null);
    // Store for instant re-taps (bounded).
    Future.wait<dynamic>([detF, wikiF]).then((r) {
      final det = r[0] as PlaceDetails;
      final wiki = r[1] as PlaceWiki?;
      if (known == null && wiki != null && wiki.hasAny) {
        PlaceStore.put('w3|$key', wiki.toJson());
      }
      // No answer is not an answer: it is asked for again.
      if (det.address.isEmpty) return;
      if (_cache.length > 48) _cache.clear();
      _cache[key] = PlaceBundle(details: det, wiki: wiki);
    }).catchError((_) {});
    return SplitBundle(details: detF, wiki: wikiF);
  }

  /// Legacy wrapper (await-everything) — kept for compatibility.
  Future<PlaceBundle?> bundle({
    required double lat,
    required double lon,
    required String name,
    String? category,
    String locale = 'ru',
  }) async {
    final s = bundleSplit(
      lat: lat,
      lon: lon,
      name: name,
      category: category,
      locale: locale,
    );
    final det = await s.details;
    final wiki = await s.wiki;
    if (wiki == null && !det.hasAny) return null;
    return PlaceBundle(details: det, wiki: wiki);
  }

  Future<PlaceWiki?> _enrichFor({
    required double lat,
    required double lon,
    required String tappedName,
    required String? category,
    required PlaceDetails det,
    required String locale,
    Future<List<String>>? commonsEarly,
    void Function(List<String> urls, int rank)? onPhotos,
  }) async {
    final strip = det.identityStripped;
    // v6.1: the identity rule — see the file header. When Nominatim
    // returned a DIFFERENT object, its personal fields were already
    // stripped in [details]; the enrichment works with the TAPPED name.
    final effName = strip
        ? tappedName
        : (det.name?.isNotEmpty ?? false)
            ? det.name!
            : tappedName;
    try {
      return await _wiki.enrich(
        lat: lat,
        lon: lon,
        name: effName,
        category: category,
        wikidata: strip ? null : det.wikidata,
        imageTag: strip ? null : det.imageTag,
        commonsTag: strip ? null : det.commonsTag,
        wikiTag: strip ? null : det.wikiTag,
        addrType: strip ? null : det.addrType,
        locale: locale,
        commonsEarly: effName == tappedName ? commonsEarly : null,
        onPhotos: onPhotos,
      );
    } catch (_) {
      return null;
    }
  }

  Future<PlaceDetails> details(
    double lat,
    double lon, {
    String? tappedName,
    bool tappedCityLike = false,
    String locale = 'ru',
  }) async {
    if (!tappedCityLike) {
      if (await _packed(lat, lon, tappedName ?? '') case final own?) return own;
      if (await _listed(lat, lon, tappedName ?? '') case final own?) return own;
    }
    final key = 'd|${lat.toStringAsFixed(5)}|${lon.toStringAsFixed(5)}|'
        '${(tappedName ?? '').trim().toLowerCase()}|$tappedCityLike|$locale';
    final hit = PlaceStore.get(key);
    if (hit is Map<String, dynamic>) {
      return PlaceDetails.fromJson(hit);
    }
    // v6.2: behind the 1 req/s gate — rapid multi-tap can no longer trip
    // Nominatim throttling.
    return politely<PlaceDetails>(() async {
      final d = await _detailsUncached(lat, lon,
          tappedName: tappedName,
          tappedCityLike: tappedCityLike,
          locale: locale);
      if (d.address.isNotEmpty) PlaceStore.put(key, d.toJson());
      return d;
    });
  }

  /// The place from the pack of the region, without a server.
  static Future<PlaceDetails?> _packed(double lat, double lon, String name) async {
    final own = await PackPlaces.named(lat, lon, name, WikiService.nameMatches);
    if (own == null) return null;
    return _tagged(own.$1);
  }

  /// The place as a list showed it, or as the open tables have it.
  static Future<PlaceDetails?> _listed(double lat, double lon, String name) async {
    if (name.trim().isEmpty) return null;
    var p = LuxPlace(name: name, lat: lat, lon: lon);
    if (Nearby.tagsOf(p)['name'] == null) {
      final got = await FrenchPlaces.I.at(name, lat, lon);
      if (got == null) return null;
      p = got;
    }
    await PlaceFacts.address(p);
    final t = Nearby.tagsOf(p);
    // Without a street the other sources may still know better.
    return t['addr:street'] == null ? null : _tagged(t);
  }

  static PlaceDetails _tagged(Map<String, String> t) => _read({
      'name': t['name'] ?? t['brand'],
      'osm_type': ?t['osm:type'],
      'osm_id': ?int.tryParse(t['osm:id'] ?? ''),
      'addresstype': 'amenity',
      'address': {
        'country_code': t['addr:country'] ?? 'fr',
        'road': ?t['addr:street'],
        'house_number': ?t['addr:housenumber'],
        'postcode': ?t['addr:postcode'],
        'city': ?t['addr:city'],
      },
      'extratags': t,
    });

  static PlaceDetails _read(Map<String, dynamic> j) {
    final addr = (j['address'] as Map?)?.cast<String, dynamic>() ?? const {};
    final where = Address.osm(addr);
    final address =
        [where.street, where.town].where((e) => e.isNotEmpty).join(', ');
    final extra =
        (j['extratags'] as Map?)?.cast<String, dynamic>() ?? const {};
    String? pick(String a, String b) {
      final v = (extra[a] ?? extra[b]) as String?;
      return (v == null || v.isEmpty) ? null : v;
    }

    final osmName = (j['name'] as String?)?.trim();
    final addrType = (j['addresstype'] as String?)?.trim() ?? '';
    final cuisineRaw = pick('cuisine', 'cuisine:*');
    return PlaceDetails(
      address: address, street: where.street,
      name: osmName,
      openingHours: pick('opening_hours', 'opening_hours'),
      country: addr['country_code'] as String?,
      phone: pick('phone', 'contact:phone'),
      website: pick('website', 'contact:website'),
      cuisine: (cuisineRaw == null || cuisineRaw.isEmpty)
          ? null
          : cuisineRaw.split(';').first.trim(),
      wheelchair: pick('wheelchair', 'wheelchair:description'),
      osmType: j['osm_type'] as String?,
      osmId: (j['osm_id'] as num?)?.toInt(),
      wikidata: pick('wikidata', 'wikidata'),
      imageTag: pick('image', 'image'),
      commonsTag: pick('wikimedia_commons', 'wikimedia_commons'),
      wikiTag: pick('wikipedia', 'wikipedia'),
      addrType: addrType,
      tags: {
        for (final e in extra.entries)
          if (e.value is String) e.key: e.value as String,
      },
    );
  }

  /// The place itself by name, when the point answered with a neighbour.
  Future<PlaceDetails?> byName(double lat, double lon, String name,
      {String locale = 'ru'}) {
    final key = '${lat.toStringAsFixed(5)}|${lon.toStringAsFixed(5)}|$name';
    final hit = _named[key];
    if (hit != null) return Future.value(hit);
    final stored = PlaceStore.get('n|$key|$locale');
    if (stored is Map<String, dynamic>) {
      return Future.value(_named[key] = PlaceDetails.fromJson(stored));
    }
    return politely<PlaceDetails?>(() async {
      const d = 0.0012;
      final url = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': name,
        'format': 'jsonv2',
        'limit': '3',
        'bounded': '1',
        'viewbox': '${lon - d},${lat + d},${lon + d},${lat - d}',
        'addressdetails': '1',
        'extratags': '1',
        'accept-language': locale,
      });
      try {
        final res = await _client
            .get(url, headers: _ua)
            .timeout(const Duration(seconds: 7));
        if (res.statusCode != 200) return null;
        for (final j in (jsonDecode(res.body) as List).cast<Map>()) {
          final own = (j['name'] as String?)?.trim() ?? '';
          if (own.isEmpty || !WikiService.nameMatches(name, own)) continue;
          final d = _read(j.cast<String, dynamic>());
          PlaceStore.put('n|$key|$locale', d.toJson());
          return _named[key] = d;
        }
      } catch (_) {}
      return null;
    });
  }

  Future<PlaceDetails> _detailsUncached(
    double lat,
    double lon, {
    String? tappedName,
    bool tappedCityLike = false,
    String locale = 'ru',
  }) async {
    final url = Uri.parse(
      'https://nominatim.openstreetmap.org/reverse'
      '?lat=$lat&lon=$lon&format=jsonv2&zoom=18'
      '&addressdetails=1&extratags=1'
      '&accept-language=$locale',
    );
    try {
      final res = await _client
          .get(url, headers: _ua)
          .timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return const PlaceDetails();
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final addr = (j['address'] as Map?)?.cast<String, dynamic>() ?? const {};
      final where = Address.osm(addr);
      final address =
          [where.street, where.town].where((e) => e.isNotEmpty).join(', ');

      final osmName = (j['name'] as String?)?.trim();
      final tap = tappedName?.trim() ?? '';

      final addrType = (j['addresstype'] as String?)?.trim() ?? '';
      final cityLike = const [
        'city', 'town', 'village', 'municipality', 'borough', 'suburb',
        'quarter', 'hamlet', 'neighbourhood', 'isolated_dwelling',
      ].any(addrType.toLowerCase().contains);
      final mismatch = tap.isNotEmpty &&
          osmName != null &&
          osmName.isNotEmpty &&
          !WikiService.nameMatches(tap, osmName) &&
          !(cityLike && tappedCityLike);
      if (mismatch) {
        return PlaceDetails(address: address, street: where.street, identityStripped: true);
      }

      return _read(j);
    } catch (_) {
      return const PlaceDetails();
    }
  }

  Future<Map<String, dynamic>?> osmTags(String osmType, int osmId) async {
    final prefix = switch (osmType) {
      'relation' => 'r',
      'node' => 'n',
      _ => 'w',
    };
    final j = await _overpass.query(
      '[out:json][timeout:20];$prefix($osmId);out tags;',
      minGap: Duration.zero,
    );
    try {
      final elements = (j as Map?)?['elements'] as List?;
      if (elements == null || elements.isEmpty) return null;
      final el = elements.first as Map<String, dynamic>;
      final tags = el['tags'] as Map<String, dynamic>?;
      return tags;
    } catch (_) {
      return null;
    }
  }
}
