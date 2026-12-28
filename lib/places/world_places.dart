/// Shops, offices, restaurants all over the world with their telephones,
/// sites and addresses, read a map tile at a time out of one open archive.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:vmap/vmap.dart' show PmTiles;

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/geo_math.dart';
import '../core/mvt.dart';
import 'nearby.dart';
import 'place_store.dart';
import 'place_text.dart';
import 'search_text.dart';

class WorldPlace {
  WorldPlace({
    required this.name,
    required this.lat,
    required this.lon,
    required this.kind,
    required this.sure,
    this.street = '',
    this.postcode = '',
    this.town = '',
    this.country = '',
    this.phone = '',
    this.site = '',
    this.brand = '',
  });

  final String name, kind, street, postcode, town, country, phone, site, brand;
  final double lat, lon;

  /// How sure the archive is that the place is there, up to one.
  final double sure;

  /// Made ready off the main thread: thousands are looked through at each letter.
  late final List<String> words = fold('$name $brand').split(' ');

  bool bears(List<String> all) => all.every((w) => words.any((h) => h.startsWith(w)));

  List<Object> toRow() => [
        name, lat, lon, kind, sure, street, postcode, town, country, phone, site, brand, //
      ];

  static WorldPlace ofRow(List r) => WorldPlace(
        name: r[0] as String,
        lat: (r[1] as num).toDouble(),
        lon: (r[2] as num).toDouble(),
        kind: r[3] as String,
        sure: (r[4] as num).toDouble(),
        street: r[5] as String,
        postcode: r[6] as String,
        town: r[7] as String,
        country: r[8] as String,
        phone: r[9] as String,
        site: r[10] as String,
        brand: r[11] as String,
      );

  Map<String, String> get tags => {
        'kind': kind,
        'name': name,
        if (brand.isNotEmpty) 'brand': brand,
        if (phone.isNotEmpty) 'phone': phone,
        if (site.isNotEmpty) 'website': site,
        if (street.isNotEmpty) 'addr:street': street,
        if (postcode.isNotEmpty) 'addr:postcode': postcode,
        if (town.isNotEmpty) 'addr:city': town,
        if (country.isNotEmpty) 'addr:country': country.toLowerCase(),
      };
}

class WorldPlaces {
  WorldPlaces({http.Client? client, this.reader}) : _client = client ?? http.Client();
  static final WorldPlaces I = WorldPlaces();

  static const zoom = 14, _maxTiles = 8, _maxFiles = 80;
  static const _keep = Duration(days: 45);
  static const _home = 'overturemaps-extras-us-west-2.s3.amazonaws.com';

  final http.Client _client;

  /// Stands in for the archive in tests.
  final Future<List<WorldPlace>> Function(int x, int y)? reader;

  final Map<(int, int), List<WorldPlace>> _tiles = {};
  final Map<(int, int), Future<List<WorldPlace>?>> _asked = {};
  DateTime? _pause;
  int _running = 0;
  final List<Completer<void>> _line = [];

  static (double, double) _at(double lat, double lon) {
    const n = 1 << zoom;
    final r = lat * math.pi / 180;
    return (
      (lon + 180) / 360 * n,
      (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n,
    );
  }

  /// The tile of the point; [wide] adds the three it lies closest to.
  static List<(int, int)> tilesAt(double lat, double lon, {bool wide = false}) {
    const n = 1 << zoom;
    final (fx, fy) = _at(lat, lon);
    final x = fx.floor(), y = fy.floor();
    final dx = fx - x < 0.5 ? -1 : 1, dy = fy - y < 0.5 ? -1 : 1;
    return [
      for (final (a, b) in [(x, y), if (wide) ...[(x + dx, y), (x, y + dy), (x + dx, y + dy)]])
        if (b >= 0 && b < n) (a % n, b),
    ];
  }

  /// Has the places around a point at hand, for the search by name.
  Future<void> gather(double lat, double lon) => _around(lat, lon);

  Future<List<WorldPlace>?> _around(double lat, double lon, {bool wide = false}) async {
    final parts = await Future.wait([
      for (final t in tilesAt(lat, lon, wide: wide)) _tile(t),
    ]);
    return parts.every((p) => p == null) ? null : [for (final p in parts) ...?p];
  }

  Future<List<WorldPlace>?> _tile((int, int) t) {
    if (_tiles.remove(t) case final hit?) {
      _tiles[t] = hit;
      return Future.value(hit);
    }
    return _asked[t] ??= _load(t).whenComplete(() {
      _asked.remove(t);
    });
  }

  Future<List<WorldPlace>?> _load((int, int) t) async {
    if (_running >= 2) {
      final turn = Completer<void>();
      _line.add(turn);
      await turn.future;
    } else {
      _running++;
    }
    try {
      final List<WorldPlace> got;
      if (reader case final read?) {
        got = await read(t.$1, t.$2);
      } else {
        final dir = '${(await getApplicationCacheDirectory()).path}/world';
        final file = '$dir/${t.$1}_${t.$2}';
        final kept = await _kept(file);
        if (kept != null) {
          got = kept;
        } else {
          if (_pause?.isAfter(DateTime.now()) ?? false) return null;
          final url = await _archive();
          final (x, y) = t;
          final clock = Stopwatch()..start();
          got = await Isolate.run(() => _fetch(url, x, y, file))
              .timeout(const Duration(seconds: 25));
          DLog.w('search', 'world tile=${got.length} ${clock.elapsedMilliseconds}ms');
          unawaited(_prune(dir));
        }
      }
      _tiles[t] = got;
      if (_tiles.length > _maxTiles) _tiles.remove(_tiles.keys.first);
      return got;
    } catch (e) {
      DLog.w('search', 'world ${e.runtimeType}');
      _pause = DateTime.now().add(const Duration(minutes: 1));
      // The archive may have moved on to a newer edition.
      _url = null;
      _fresh = true;
      return null;
    } finally {
      if (_line.isNotEmpty) {
        _line.removeAt(0).complete();
      } else {
        _running--;
      }
    }
  }

  String? _url;
  bool _fresh = false;

  /// Only the last two editions stay on the server.
  Future<String> _archive() async {
    if (_url case final u?) return u;
    const key = 'world|edition';
    var name = _fresh ? null : PlaceStore.get(key) as String?;
    if (name == null) {
      final r = await _client.get(
          Uri.https(_home, '/', {'list-type': '2', 'prefix': 'tiles/', 'delimiter': '/'}),
          headers: const {'User-Agent': 'nav/1.0'}).timeout(const Duration(seconds: 6));
      name = edition(r.body);
      if (r.statusCode != 200 || name == null) throw const FormatException('edition');
      PlaceStore.put(key, name);
      _fresh = false;
    }
    return _url = 'pmtiles://https://$_home/tiles/$name/places.pmtiles';
  }

  static String? edition(String listing) {
    final all = [
      for (final m in RegExp(r'<Prefix>tiles/(\d{4}-\d\d-\d\d\.\d+)/</Prefix>').allMatches(listing))
        m[1]!,
    ]..sort();
    return all.lastOrNull;
  }

  static Future<List<WorldPlace>?> _kept(String path) async {
    try {
      final f = File(path);
      if (!await f.exists() || DateTime.now().difference(await f.lastModified()) > _keep) {
        return null;
      }
      return await Isolate.run(() => unpack(File(path).readAsBytesSync()));
    } catch (_) {
      return null;
    }
  }

  static Future<List<WorldPlace>> _fetch(String url, int x, int y, String path) async {
    final from = PmTiles(url, userAgent: 'nav/1.0');
    try {
      final raw = await from.tile(zoom, x, y);
      final out = raw.isEmpty ? <WorldPlace>[] : read(raw, x, y);
      final half = File('$path.part');
      half.parent.createSync(recursive: true);
      half.writeAsBytesSync(pack(out));
      half.renameSync(path);
      return out;
    } finally {
      from.close();
    }
  }

  static Uint8List pack(List<WorldPlace> l) => Uint8List.fromList(
      gzip.encode(utf8.encode(jsonEncode([for (final p in l) p.toRow()]))));

  static List<WorldPlace> unpack(Uint8List b) => [
        for (final r in jsonDecode(utf8.decode(gzip.decode(b))) as List) WorldPlace.ofRow(r as List)..words,
      ];

  static Future<void> _prune(String dir) async {
    try {
      final all = [
        await for (final f in Directory(dir).list())
          if (f is File) (f, (await f.stat()).modified),
      ]..sort((a, b) => a.$2.compareTo(b.$2));
      for (final (f, _) in all.take(math.max(0, all.length - _maxFiles))) {
        await f.delete();
      }
    } catch (_) {}
  }

  static List<WorldPlace> read(Uint8List tile, int x, int y) {
    final out = <WorldPlace>[];
    for (final f in readPoints(tile, 'place')) {
      final (lat, lon) = f.place(zoom, x, y);
      if (parse(f.props, lat, lon) case final p?) out.add(p..words);
    }
    return out;
  }

  /// Null for what is closed, or too doubtful to be shown.
  static WorldPlace? parse(Map<String, Object> t, double lat, double lon) {
    final name = '${t['@name'] ?? ''}'.trim();
    if (name.isEmpty || '${t['operating_status']}'.endsWith('_closed')) return null;
    final sure = (t['confidence'] as num?)?.toDouble() ?? 0;
    if (sure < 0.5) return null;
    Object? json(String k) {
      try {
        return t[k] is String ? jsonDecode(t[k] as String) : null;
      } catch (_) {
        return null;
      }
    }

    String first(String k) => switch (json(k)) {
          [final String s, ...] => s.trim(),
          _ => '',
        };
    final phone = first('phones');
    var site = first('websites');
    if (site.isNotEmpty && !site.startsWith('http')) site = 'https://$site';
    final tax = json('taxonomy');
    var kind = kindOf('${t['basic_category'] ?? ''}', tax is Map ? '${tax['primary'] ?? ''}' : '');
    if (kind == 'pharmacy' && _drugstore.hasMatch(name)) kind = 'cosmetics';
    // Half sure mostly means an entry of a company register.
    if (sure < 0.6 && (kind == 'office' || phone.isEmpty && site.isEmpty)) return null;
    final at = switch (json('addresses')) { [final Map m, ...] => m, _ => const {} };
    String part(String k) => at[k] is String ? (at[k] as String).trim() : '';
    final brand = json('brand');
    final names = brand is Map ? brand['names'] : null;
    return WorldPlace(
      name: name,
      lat: lat,
      lon: lon,
      kind: kind,
      sure: sure,
      street: part('freeform'),
      postcode: part('postcode'),
      town: part('locality'),
      country: part('country'),
      phone: spaced(phone),
      site: site,
      brand: names is Map && names['primary'] is String ? names['primary'] as String : '',
    );
  }

  /// They sell shampoo, not medicines.
  static final _drugstore = RegExp('drogerie|rossmann|parapharm|parashop', caseSensitive: false);

  static String spaced(String phone) {
    final m = RegExp(r'^\+33(\d)(\d\d)(\d\d)(\d\d)(\d\d)$').firstMatch(phone);
    return m == null ? phone : '+33 ${m[1]} ${m[2]} ${m[3]} ${m[4]} ${m[5]}';
  }

  /// Kinds the lists of places nearby can take from here.
  static const _listed = {
    'supermarket', 'cafe', 'restaurant', 'pharmacy', 'bank', 'hotel', 'hospital',
    'bakery', 'bar', 'cinema', 'library', 'beauty', 'car_repair', 'dentist',
    'doctors', 'veterinary', 'mall', 'sport', 'museum', 'theatre', 'laundry',
    'clothes', 'car_wash', 'fuel',
  };

  static bool _is(String kind, String key) =>
      kind == key ||
      key == 'restaurant' && kind == 'fast_food' ||
      kind != 'car_wash' && categoryKey(kind) == key;

  /// Places of one kind, nearest first; null when there was no answer.
  Future<List<LuxPlace>?> near(String key, double lat, double lon, {int max = 40}) async {
    if (!_listed.contains(key)) return null;
    final all = await _around(lat, lon, wide: true);
    if (all == null) return null;
    return _rows([for (final p in all) if (p.sure >= 0.8 && _is(p.kind, key)) p], lat, lon, max);
  }

  /// Places that bear a name, among those already read.
  List<LuxPlace> named(String name, double lat, double lon, {int max = 12, double km = 15}) {
    final words = tokens(name);
    if (words.isEmpty) return const [];
    return _rows([
      for (final l in _tiles.values)
        for (final p in l)
          if (p.sure >= 0.7 &&
              p.bears(words) &&
              distanceM(lat, lon, p.lat, p.lon) < km * 1000)
            p,
    ], lat, lon, max);
  }

  static List<LuxPlace> _rows(List<WorldPlace> all, double lat, double lon, int max) {
    final near = [for (final p in all) (distanceM(lat, lon, p.lat, p.lon), p)]
      ..sort((a, b) => a.$1.compareTo(b.$1));
    final out = <LuxPlace>[];
    for (final (d, p) in near) {
      if (out.length == max) break;
      if (out.any((o) =>
          distanceM(o.lat, o.lon, p.lat, p.lon) < 120 && alike(o.name, p.name))) {
        continue;
      }
      final before = Nearby.tagsOf(LuxPlace(name: p.name, lat: p.lat, lon: p.lon));
      Nearby.keep(p.lat, p.lon, {...before, ...p.tags});
      out.add(LuxPlace(
        name: p.name,
        subtitle: [p.street, p.town].where((s) => s.isNotEmpty).join(', '),
        lat: p.lat,
        lon: p.lon,
        category: p.kind,
        distanceKm: d / 1000,
      ));
    }
    return out;
  }

  /// Words that say what a place is, not which one.
  static const _common = {
    'pharmacie', 'pharmacy', 'apotheke', 'farmacia', 'restaurant', 'ristorante',
    'hotel', 'cafe', 'bar', 'brasserie', 'boulangerie', 'patisserie', 'bakery',
    'backerei', 'coiffure', 'salon', 'garage', 'banque', 'bank', 'cabinet',
    'docteur', 'dr', 'pizzeria', 'supermarche', 'tabac', 'cinema', 'theatre',
    'musee', 'museum', 'librairie', 'ecole', 'institut', 'centre', 'center',
    'station', 'parking', 'clinique', 'hopital', 'laverie', 'pressing', 'shop',
    'store', 'boutique', 'magasin', 'bistro', 'bistrot', 'creperie', 'kebab',
  };

  /// The same sign, written a little differently.
  static bool alike(String a, String b) {
    if (fold(a) == fold(b)) return true;
    final x = tokens(a).toSet(), y = tokens(b).toSet();
    final (few, many) = x.length <= y.length ? (x, y) : (y, x);
    return few.any((w) => w.length > 2 && !_common.contains(w)) && few.every(many.contains);
  }

  static WorldPlace? match(List<WorldPlace> all, String name, double lat, double lon) {
    WorldPlace? best;
    var least = 120.0;
    for (final p in all) {
      final d = distanceM(lat, lon, p.lat, p.lon);
      if (d < least && (alike(p.name, name) || p.brand.isNotEmpty && alike(p.brand, name))) {
        best = p;
        least = d;
      }
    }
    return best;
  }

  /// The place of this name at this spot.
  Future<WorldPlace?> at(String name, double lat, double lon) async {
    if (name.trim().isEmpty) return null;
    final all = await _around(lat, lon);
    return all == null ? null : match(all, name, lat, lon);
  }

  /// Adds the telephone, the site and the street a listed place lacks.
  /// True when it got better.
  Future<bool> fill(LuxPlace p) async {
    bool lacks(Map<String, String> t) =>
        (t['phone'] ?? t['contact:phone']) == null ||
        (t['website'] ?? t['contact:website']) == null;
    if (!lacks(Nearby.tagsOf(p)) || Nearby.tagsOf(p)['facts'] != null) return false;
    final got = await at(p.name, p.lat, p.lon);
    if (got == null) return false;
    final own = Nearby.tagsOf(p), more = got.tags;
    // A street half known is not mixed with another one.
    final placed = own['addr:street'] != null;
    final add = {
      for (final e in more.entries)
        if (own[e.key] == null &&
            !const {'name', 'kind', 'brand'}.contains(e.key) &&
            !(placed && e.key.startsWith('addr:')) &&
            !(e.key == 'phone' && own['contact:phone'] != null) &&
            !(e.key == 'website' && own['contact:website'] != null))
          e.key: e.value,
    };
    if (add.isEmpty) return false;
    Nearby.keep(p.lat, p.lon, {...own, ...add});
    return true;
  }

  static const _kinds = {
    'pharmacy': 'pharmacy', 'pharmacy_and_drug_store': 'cosmetics', 'hospital': 'hospital',
    'dental_clinic': 'dentist', 'doctors_office': 'doctors', 'family_practice': 'doctors',
    'primary_care_or_general_clinic': 'doctors', 'specialized_health_care': 'doctors',
    'fast_food_restaurant': 'fast_food', 'casual_eatery': 'restaurant', 'restaurant': 'restaurant',
    'cafe': 'cafe', 'coffee_shop': 'cafe', 'bakery': 'bakery', 'ice_cream_shop': 'ice_cream',
    'bar': 'bar', 'lounge': 'bar', 'brewery': 'bar', 'pub': 'pub',
    'grocery_store': 'supermarket', 'supermarket': 'supermarket', 'convenience_store': 'convenience',
    'bank': 'bank', 'bank_or_credit_union': 'bank', 'atm': 'atm',
    'hotel': 'hotel', 'hostel': 'hostel', 'motel': 'motel', 'bed_and_breakfast': 'guest_house',
    'hair_salon': 'hairdresser', 'barber': 'hairdresser', 'beauty_salon': 'beauty',
    'nail_salon': 'beauty', 'spa': 'beauty', 'gym': 'fitness_centre', 'fitness_studio': 'fitness_centre',
    'yoga_studio': 'fitness_centre', 'movie_theater': 'cinema', 'theatre_venue': 'theatre',
    'museum': 'museum', 'art_gallery': 'gallery', 'library': 'library',
    'clothing_store': 'clothes', 'fashion_and_apparel_store': 'clothes', 'shoe_store': 'shoes',
    'jewelry_store': 'jewelry', 'furniture_store': 'furniture', 'bookstore': 'books',
    'electronics_store': 'electronics', 'mobile_phone_store': 'mobile_phone',
    'eyewear_store': 'optician', 'cosmetics_and_fragrance_store': 'cosmetics',
    'beauty_supply_store': 'cosmetics', 'hardware_store': 'hardware',
    'building_supply_store': 'doityourself', 'sporting_goods_store': 'sports',
    'florist': 'florist', 'butcher_shop': 'butcher', 'tobacco_shop': 'tobacco',
    'department_store': 'department_store', 'shopping_mall': 'mall',
    'parking': 'parking', 'parking_garage': 'parking', 'gas_station': 'fuel',
    'ev_charging_station': 'charging_station', 'automotive_repair': 'car_repair',
    'car_wash': 'car_wash', 'police_station': 'police', 'post_office': 'post_office',
    'school': 'school', 'elementary_school': 'school', 'middle_school': 'school',
    'high_school': 'school', 'preschool': 'kindergarten', 'college_university': 'university',
    'laundry_service': 'laundry', 'laundromat': 'laundry', 'dry_cleaning': 'dry_cleaning',
    'veterinarian': 'veterinary', 'park': 'park', 'train_station': 'station',
    'swimming_pool': 'swimming_pool', 'christian_place_of_worship': 'place_of_worship',
  };

  /// The narrow name of the kind is asked first, then the broad one.
  static String kindOf(String broad, String narrow) {
    if (_kinds[narrow] ?? _kinds[broad] case final k?) return k;
    if (narrow.endsWith('_restaurant')) return 'restaurant';
    if (narrow.endsWith('_bar') && broad == 'bar') return 'bar';
    if (broad.endsWith('_store') || narrow.endsWith('_store') || broad == 'shopping') return 'shop';
    return 'office';
  }
}
