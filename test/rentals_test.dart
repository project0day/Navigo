import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/carto/carto_style.dart' show chipNear;
import 'package:navigo/places/chargers.dart';
import 'package:navigo/places/nearby.dart';
import 'package:navigo/places/rentals.dart';
import 'package:navigo/places/search_text.dart';
import 'package:navigo/ui/kind_art.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Map<String, Object> d(String k, List<Object> l) => {'data': {k: l}};
  const lat = 45.76, lon = 4.83;

  test('stations tell bikes, electric ones and free docks', () {
    final l = Rentals.spots(
      d('vehicle_types', [
        {'vehicle_type_id': 'm', 'form_factor': 'bicycle', 'propulsion_type': 'human'},
        {'vehicle_type_id': 'e', 'form_factor': 'bicycle', 'propulsion_type': 'electric_assist'},
      ]),
      d('stations', [
        {'station_id': '1', 'name': '1024 - PLACE BELLECOUR', 'lat': lat, 'lon': lon},
        {'station_id': '2', 'name': 'Far', 'lat': 45.9, 'lon': lon},
        {'station_id': '3', 'name': 'Empty', 'lat': lat, 'lon': lon + 0.001},
      ]),
      d('stations', [
        {'station_id': '1', 'is_installed': true, 'is_renting': true, 'num_docks_available': 4,
          'vehicle_types_available': [{'vehicle_type_id': 'm', 'count': 2}, {'vehicle_type_id': 'e', 'count': 3}]},
        {'station_id': '3', 'is_installed': 1, 'is_renting': 1, 'num_docks_available': 0, 'num_bikes_available': 0},
      ]),
      null, 'b', true, lat, lon);
    expect(l, hasLength(1));
    expect((l.single.name, l.single.free, l.single.electric, l.single.docks), ('Place Bellecour', 5, 3, 4));
  });

  test('scooters standing together are one pile, taken ones are left out', () {
    Map<String, Object> v(double a, {bool gone = false, int m = 9000, String t = 's'}) => {
          'lat': a, 'lon': lon, 'is_disabled': gone, 'is_reserved': false,
          'current_range_meters': m, 'vehicle_type_id': t,
        };
    final l = Rentals.spots(
      d('vehicle_types', [
        {'vehicle_type_id': 's', 'form_factor': 'scooter_standing', 'propulsion_type': 'electric'},
        {'vehicle_type_id': 'b', 'form_factor': 'bicycle', 'propulsion_type': 'electric'},
      ]),
      d('stations', [
        {'station_id': 'v', 'name': 'SPOT', 'lat': lat, 'lon': lon, 'is_virtual_station': true},
      ]),
      d('stations', [{'station_id': 'v', 'num_bikes_available': 9}]),
      d('bikes', [v(lat), v(lat + 0.00001, m: 21000), v(lat, gone: true), v(lat, t: 'b'), v(lat + 0.01)]),
      's', false, lat, lon);
    expect([for (final s in l) s.free], [2, 1]);
    expect(l.first.km, 21);
  });

  test('plugs of one station come together', () {
    Map<String, Object> r(String plug, num kw) => {
          'nom_enseigne': 'Izivia', 'nom_station': 'Gare', 'adresse_station': '1 Rue X  69002 Lyon',
          'consolidated_latitude': lat, 'consolidated_longitude': lon, 'horaires': '24/7',
          'kw': kw, 'n': 2, plug: '1',
        };
    final p = Chargers.parse({'results': [r('prise_type_2', 22), r('prise_type_combo_ccs', 150000)]}, lat, lon).single;
    final facts = Nearby.tagsOf(p)['facts']!;
    expect(facts, allOf(contains('150'), contains('4'), contains('CCS'), contains('Type 2')));
  });

  test('the words lead there, and each kind has its picture and chip', () {
    for (final (q, k) in [
      ('велосипед', 'bikes'), ('самокат', 'scooters'), ('каршеринг', 'carshare'), ('vélo', 'bikes'),
      ('trottinette', 'scooters'), ('autopartage', 'carshare'), ('зарядка', 'charging'),
    ]) {
      expect(kindIn(q)?.kind, k, reason: q);
      expect(chipNear(k), isNot('a-poi'));
      expect(chipNear(k), isNotNull);
      expect(File('assets/places/${artOf(k)}.webp').existsSync(), isTrue);
      expect(artOf(k), isNot('place'));
    }
  });

  test('every feed in the list has a usable frame', () {
    final l = RentalFeed.read(File('assets/rentals.json').readAsStringSync());
    expect(l.length, greaterThan(300));
    final lyon = l.where((f) => f.covers(45.764, 4.8357)).map((f) => f.name).join(' ');
    expect(lyon, allOf(contains('Vélov'), contains('Dott')));
    final paris = l.where((f) => f.covers(48.8566, 2.3522)).map((f) => f.name).join(' ');
    expect(paris, allOf(contains("Vélib'"), contains('Lime'), contains('Dott')));
  });
}
