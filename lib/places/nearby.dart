/// Places of one kind around a point, nearest first.
library;

import '../core/app_state.dart';
import '../core/geo_math.dart';
import '../route/overpass.dart';
import 'pack_places.dart';
import 'place_text.dart';
import 'station_facts.dart';

/// Category key and the OSM filter behind it.
const Map<String, String> kNearby = {
  'fuel': '["amenity"="fuel"]',
  'parking': '["amenity"="parking"]["access"!~"private|no|permit"]',
  'toilets': '["amenity"="toilets"]["access"!~"private|no|customers"]',
  'supermarket': '["shop"="supermarket"]',
  'cafe': '["amenity"="cafe"]',
  'restaurant': '["amenity"~"^(restaurant|fast_food)\$"]',
  'pharmacy': '["amenity"="pharmacy"]',
  'charging': '["amenity"="charging_station"]',
  'bank': '["amenity"~"^(bank|atm)\$"]',
  'hotel': '["tourism"~"^(hotel|hostel|motel|guest_house)\$"]',
  'hospital': '["amenity"~"^(hospital|clinic)\$"]',
  'bakery': '["shop"="bakery"]',
  'bar': '["amenity"~"^(bar|pub)\$"]',
  'cinema': '["amenity"="cinema"]',
  'post': '["amenity"="post_office"]',
  'police': '["amenity"="police"]',
  'school': '["amenity"="school"]',
  'library': '["amenity"="library"]',
  'beauty': '["shop"~"^(hairdresser|beauty)\$"]',
  'car_repair': '["shop"~"^(car_repair|tyres)\$"]',
  'car_wash': '["amenity"="car_wash"]',
  'dentist': '["amenity"="dentist"]',
  'doctors': '["amenity"~"^(doctors|clinic)\$"]',
  'veterinary': '["amenity"="veterinary"]',
  'mall': '["shop"~"^(mall|department_store)\$"]',
  'sport': '["leisure"~"^(fitness_centre|sports_centre)\$"]',
  'pool': '["leisure"="swimming_pool"]["access"!~"private|no|customers"]["name"]',
  'museum': '["tourism"~"^(museum|gallery)\$"]',
  'theatre': '["amenity"="theatre"]',
  'park': '["leisure"="park"]["name"]',
  'laundry': '["shop"="laundry"]',
  'clothes': '["shop"="clothes"]',
  'station': '["railway"="station"]["station"!~"subway|light_rail"]',
};

/// Those with a button of their own; the rest are found by their word.
const kNearbyChips = [
  'fuel', 'parking', 'toilets', 'supermarket', 'cafe', 'restaurant',
  'pharmacy', 'charging', 'bank', 'hotel', 'hospital',
];

/// Found in live feeds, not on the map.
const kRentChips = ['bikes', 'scooters', 'carshare'];

class Nearby {
  final Overpass _api = Overpass();

  /// Tags of places found lately: hours, phone, pictures.
  static final Map<String, Map<String, String>> _tags = {};

  static String _key(double lat, double lon) =>
      '${lat.toStringAsFixed(6)},${lon.toStringAsFixed(6)}';

  static void keep(double lat, double lon, Map<String, String> tags) {
    if (_tags.length > 900) _tags.clear();
    _tags[_key(lat, lon)] = tags;
  }

  static Map<String, String> tagsOf(LuxPlace p) => _tags[_key(p.lat, p.lon)] ?? const {};

  /// Widens the circle until there is something to choose from. Null means
  /// the servers did not answer.
  Future<List<LuxPlace>?> find(String key, double lat, double lon) async {
    List<LuxPlace>? found;
    for (final radius in const [2500, 12000, 40000]) {
      final body = await PackPlaces.near(key, [(lat, lon)], radius + 0.0) ??
          await _api.query(
        '[out:json][timeout:20];nwr${kNearby[key]}'
        '(around:$radius,${lat.toStringAsFixed(4)},${lon.toStringAsFixed(4)});'
        'out tags center 150;',
        minGap: const Duration(seconds: 1),
      );
      if (body is! Map) return found;
      found = parse(body, key, lat, lon);
      if (found.length >= 4) break;
    }
    return found;
  }

  /// Everything of one kind within [metres], for its names.
  Future<List<LuxPlace>?> all(
      String key, double lat, double lon, int metres) async {
    final body = await PackPlaces.near(key, [(lat, lon)], metres + 0.0) ??
        await _api.query(
      '[out:json][timeout:20];nwr${kNearby[key]}'
      '(around:$metres,${lat.toStringAsFixed(4)},${lon.toStringAsFixed(4)});'
      'out tags center 400;',
      minGap: const Duration(seconds: 1),
    );
    return body is Map ? parse(body, key, lat, lon, max: 400) : null;
  }

  static List<LuxPlace> parse(Map body, String key, double lat, double lon,
      {int max = 30}) {
    final out = <LuxPlace>[];
    for (final e in (body['elements'] as List? ?? const []).cast<Map>()) {
      final at = e['center'] as Map? ?? e;
      if (at['lat'] is! num) continue;
      final tags = (e['tags'] as Map? ?? const {});
      final a = (at['lat'] as num).toDouble(), b = (at['lon'] as num).toDouble();
      final street = [tags['addr:street'], tags['addr:housenumber']]
          .whereType<String>()
          .join(' ');
      final name = tags['name'] ?? tags['brand'] ?? tags['operator'];
      keep(a, b, {for (final t in tags.entries) '${t.key}': '${t.value}'});
      out.add(LuxPlace(
        name: name is String && name.isNotEmpty ? name : pt(key),
        subtitle: [
          ...stationFacts(key, {
            for (final t in tags.entries) '${t.key}': '${t.value}',
          }),
          if (street.isNotEmpty) street,
        ].join(' · '),
        lat: a,
        lon: b,
        category: key,
        distanceKm: distanceM(lat, lon, a, b) / 1000,
      ));
    }
    out.sort((a, b) => a.distanceKm!.compareTo(b.distanceKm!));
    return out.take(max).toList();
  }
}
