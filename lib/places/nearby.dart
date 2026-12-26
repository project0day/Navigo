/// Places of one kind around a point, nearest first.
library;

import '../core/app_state.dart';
import '../core/geo_math.dart';
import '../route/overpass.dart';
import 'place_text.dart';

/// Category key and the OSM filter behind it.
const Map<String, String> kNearby = {
  'fuel': '["amenity"="fuel"]',
  'parking': '["amenity"="parking"]["access"!~"private|no|permit"]',
  'supermarket': '["shop"="supermarket"]',
  'cafe': '["amenity"="cafe"]',
  'restaurant': '["amenity"~"^(restaurant|fast_food)\$"]',
  'pharmacy': '["amenity"="pharmacy"]',
  'charging': '["amenity"="charging_station"]',
  'bank': '["amenity"~"^(bank|atm)\$"]',
  'hotel': '["tourism"~"^(hotel|hostel|motel|guest_house)\$"]',
  'hospital': '["amenity"~"^(hospital|clinic)\$"]',
};

class Nearby {
  final Overpass _api = Overpass();

  /// Widens the circle until there is something to choose from. Null means
  /// the servers did not answer.
  Future<List<LuxPlace>?> find(String key, double lat, double lon) async {
    List<LuxPlace>? found;
    for (final radius in const [2500, 12000, 40000]) {
      final body = await _api.query(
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

  static List<LuxPlace> parse(Map body, String key, double lat, double lon) {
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
      out.add(LuxPlace(
        name: name is String && name.isNotEmpty ? name : pt(key),
        subtitle: street,
        lat: a,
        lon: b,
        category: key,
        distanceKm: distanceM(lat, lon, a, b) / 1000,
      ));
    }
    out.sort((a, b) => a.distanceKm!.compareTo(b.distanceKm!));
    return out.take(30).toList();
  }
}
