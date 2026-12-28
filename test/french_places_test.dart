import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/map/carto/carto_style.dart' show chipNear;
import 'package:navigo/offline/place_index.dart';
import 'package:navigo/places/french_places.dart';
import 'package:navigo/places/geocoding.dart';
import 'package:navigo/places/nearby.dart';
import 'package:navigo/places/place_facts.dart';
import 'package:navigo/places/place_text.dart';

const _at = LuxCam(lat: 45.7640, lon: 4.8357, zoom: 13);

Map<String, Object?> _r(String type, String name, double lat, double lon,
        {String? brand, String? hours, String? phone, String town = 'Lyon 2e Arrondissement'}) =>
    {
      'type': type, 'name': name, 'brand': brand, 'opening_hours': hours, 'phone': phone,
      'meta_name_com': town, 'meta_geo_point': {'lon': lon, 'lat': lat},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a table row becomes a place with hours, phone and town', () {
    final l = FrenchPlaces.parse({
      'results': [
        _r('pharmacy', 'Pharmacie B', 45.7700, 4.8357),
        _r('pharmacy', 'Pharmacie A', 45.7645, 4.8357, hours: 'Mo-Sa 08:30-19:30', phone: '+33 4 00 00 00 00'),
        _r('pharmacy', 'Pharmacie A', 45.76452, 4.8357),
      ],
    }, _at.lat, _at.lon, key: 'pharmacy');
    expect([for (final p in l) p.name], ['Pharmacie A', 'Pharmacie B']);
    expect(l.first.subtitle, 'Lyon 2e');
    expect(Nearby.tagsOf(l.first)['phone'], '+33 4 00 00 00 00');
    expect(PlaceFacts.line(l.first), 'Lyon 2e');
    Nearby.keep(l.first.lat, l.first.lon,
        {...Nearby.tagsOf(l.first), 'addr:street': 'Rue de la Barre', 'addr:housenumber': '12'});
    expect(PlaceFacts.line(l.first), '12 Rue de la Barre, Lyon 2e');
  });

  test('bare names from the map take on what the table knows', () {
    const bare = LuxPlace(name: 'Pharmacie A', lat: 45.7646, lon: 4.8357, category: 'pharmacy', distanceKm: 0.06);
    const other = LuxPlace(name: 'Pharmacie Z', lat: 45.7660, lon: 4.8357, category: 'pharmacy', distanceKm: 0.2);
    const full = LuxPlace(name: 'Pharmacie A', lat: 45.7645, lon: 4.8357, category: 'pharmacy', distanceKm: 0.05);
    final l = PlaceFacts.merge([bare, other], [full]);
    expect(l, [full, other]);
  });

  test('a chosen shop wears its own chip and says what it is', () {
    for (final (cls, chip) in [
      ('furniture', 'a-shop'), ('doityourself', 'a-shop'), ('electronics', 'a-shop'),
      ('pharmacy', 'a-pharmacy'), ('supermarket', 'a-grocery'), ('interior_decoration', 'a-shop'),
      ('hospital', 'a-hospital'), ('fast_food', 'a-burger'),
    ]) {
      expect(chipNear(cls), chip, reason: cls);
    }
    expect(categoryKey('stationery'), 'shop');
    final p = PlaceIndex.read([
      {'name': 'IKEA', 'type': 'furniture', 'kind': 'poi', 'town': 'Lyon', 'lat': 45.7, 'lon': 4.8},
    ], null).single.place;
    expect(p.cls, 'furniture');
    expect(PlaceFacts.label(p), isNot(anyOf(isNull, 'furniture', pt('shop'))));
    expect(PlaceFacts.line(p), 'Lyon');
    // One kept in the history by an older version.
    const old = LuxPlace(name: 'IKEA', subtitle: 'Lyon', lat: 45.7, lon: 4.8, kind: 'poi', category: 'furniture');
    expect(chipNear(old.cls!), 'a-shop');
  });

  Geocoding geo() => Geocoding(client: MockClient((r) async {
        if (r.url.host == 'public.opendatasoft.com' && r.url.path.contains('shop')) {
          return http.Response.bytes(
              utf8.encode(jsonEncode({
                'results': [
                  _r('furniture', 'IKEA', 45.7185, 4.8900, brand: 'IKEA', hours: 'Mo-Sa 10:00-20:00', town: 'Vénissieux'),
                  _r('furniture', 'IKEA', 45.4500, 4.3900, brand: 'IKEA', town: 'Saint-Étienne'),
                  _r('fast_food', 'IKEA Restaurant', 45.4501, 4.3901, brand: 'IKEA', town: 'Saint-Étienne'),
                ],
              })),
              200);
        }
        return http.Response('{}', r.url.host == 'photon.komoot.io' ? 503 : 404);
      }));

  test('"икеа" is found while the search server refuses, and goes to the map', () async {
    final g = geo();
    final l = await g.suggest('икеа', near: _at, language: 'ru', submitted: true);
    expect(l.first.name, 'IKEA');
    expect(l.first.category, 'furniture');
    expect(l.first.subtitle, 'Vénissieux');
    final all = await g.alike('икеа', l, near: _at);
    expect([for (final p in all) p.subtitle], ['Vénissieux', 'Saint-Étienne']);
  });

  test('a street or a town is not a list of places', () async {
    const street = LuxPlace(name: 'Rue de la République', lat: 45.76, lon: 4.83, category: 'street');
    const town = LuxPlace(name: 'Lyon', lat: 45.76, lon: 4.83, category: 'city');
    expect(await geo().alike('rue de la république', [street], near: _at), isEmpty);
    expect(await geo().alike('lyon', [town], near: _at), isEmpty);
  });
}
