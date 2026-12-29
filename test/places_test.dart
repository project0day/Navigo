import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/core/shared_place.dart';
import 'package:navigo/offline/road_tiles.dart';
import 'package:navigo/places/geocoding.dart';
import 'package:navigo/places/nearby.dart';
import 'package:navigo/places/place_sources.dart';
import 'package:navigo/places/search_text.dart';
import 'package:navigo/places/wiki_places.dart';
import 'package:navigo/route/transit_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('links from other apps', () {
    void point(String raw, double lat, double lon,
        {String text = '', bool nav = false}) {
      final p = SharedPlace.parse(raw);
      expect(p, isNotNull, reason: raw);
      expect((p!.lat, p.lon, p.text, p.navigate), (lat, lon, text, nav),
          reason: raw);
    }

    point('geo:48.85,2.35', 48.85, 2.35);
    point('geo:48.85,2.35?z=12', 48.85, 2.35);
    point('geo:48.85,2.35;u=35', 48.85, 2.35);
    point('geo:0,0?q=48.85,2.35(Caf%C3%A9+Noir)', 48.85, 2.35, text: 'Café Noir');
    point('geo:48.85,2.35?q=Louvre', 48.85, 2.35, text: 'Louvre');
    point('google.navigation:q=48.85,2.35&mode=d', 48.85, 2.35, nav: true);
    point('https://www.google.com/maps/place/X/@48.1,2.1,17z/data=!3d48.85!4d2.35',
        48.85, 2.35, text: 'X');
    point('Louvre\nhttps://maps.google.com/?q=48.85,2.35', 48.85, 2.35,
        text: 'Louvre');
    point('https://www.openstreetmap.org/?mlat=48.85&mlon=2.35#map=15/1/1',
        48.85, 2.35);
    point('48.85, 2.35', 48.85, 2.35);

    final q = SharedPlace.parse('geo:0,0?q=10+rue+de+Rivoli%2C+Paris')!;
    expect((q.hasPoint, q.text), (false, '10 rue de Rivoli, Paris'));
    expect(SharedPlace.parse('geo:0,0'), isNull);
    expect(SharedPlace.parse('geo:95.0,2.0'), isNull);
    expect(SharedPlace.parse('100% broken %zz')!.text, '100% broken %zz');
    expect(SharedPlace.shortLink('Hi https://maps.app.goo.gl/abc')!.path, '/abc');
    expect(SharedPlace.shortLink('https://example.com/abc'), isNull);
  });

  test('road squares', () {
    expect(roadTileName(44.8, -0.6), 'W5_N40');
    expect(roadTileName(55.7, 37.5), 'E35_N55');
    expect(roadTileName(-33.9, 151.2), 'E150_S35');
    expect(roadTileName(-0.1, -5), 'W5_S5');
    expect(roadTilesFor(44, -1, 46, 1),
        {'W5_N40', 'E0_N40', 'W5_N45', 'E0_N45'});
    expect(roadTilesFor(40, 0, 45, 5), {'E0_N40'});
  });

  test('names from Wikipedia', () {
    final wiki = WikiPlaces.parse({
      'query': {
        'pages': [
          {'index': 2, 'title': 'Берлинская операция', 'coordinates': [{'lat': 52.51, 'lon': 13.37}]},
          {'index': 1, 'title': 'Берлин', 'description': 'столица',
            'coordinates': [{'lat': 52.516, 'lon': 13.383, 'type': 'city'}]},
          {'index': 3, 'title': 'Берлин (телесериал)'},
        ],
      },
    }, 'Берлин');
    expect(wiki.map((p) => p.name), ['Берлин']);

    const berlin = LuxPlace(
        name: 'Berlin', subtitle: 'Deutschland', lat: 52.51, lon: 13.38, category: 'city');
    const street = LuxPlace(name: 'Улица Берлин', lat: 50, lon: 30, category: 'street');
    final both = Geocoding.blend([street, berlin], wiki, 'берлин');
    expect(both.map((p) => p.name), ['Улица Берлин', 'Берлин']);
    expect(both.last.subtitle, 'Berlin, Deutschland');
    expect(Geocoding.blend([street], wiki, 'берлин').first.name, 'Берлин');
    expect(Geocoding.blend([], const [], 'x'), isEmpty);
  });

  test('what and where in one line', () {
    expect(splits('ofpra paris').first, (what: 'ofpra', where: 'paris'));
    expect(splits('Париж Лувр')[1], (what: 'Лувр', where: 'Париж'));
    expect(splits('201 rue carnot'), isEmpty);
    expect(splits('ofpra'), isEmpty);
    expect(splits('gare de lyon').any((s) => s.where == 'lyon'), isFalse);
    expect(splits('кафе в Париж').first, (what: 'кафе', where: 'Париж'));
    final ph = kindIn('аптека')!;
    expect((ph.kind, ph.where, ph.exact, ph.wants.isEmpty), ('pharmacy', '', true, true));
    expect(kindIn('аптека рядом')!.exact, isTrue);
    final ly = kindIn('pharmacie à Lyon')!;
    expect((ly.kind, ly.where, ly.exact), ('pharmacy', 'lyon', false));
    expect(kindIn('louvre'), isNull);
    expect(nice('201 RUE CARNOT 94120 FONTENAY-SOUS-BOIS'),
        '201 Rue Carnot 94120 Fontenay-Sous-Bois');
    expect(nice('4 PLACE DE LA GARE'), '4 Place de la Gare');
  });

  test('public services and businesses', () {
    final s = PlaceSources.readServices({
      'results': [
        {
          'nom': 'Office français', 'sigle': 'OFPRA',
          'adresse': '[{"numero_voie":"201 rue Carnot","code_postal":"94120",'
              '"nom_commune":"Fontenay","longitude":"2.47","latitude":"48.85"}]',
        },
        {'nom': 'No point', 'sigle': '', 'adresse': '[{"latitude":""}]'},
        {'nom': 'No address', 'adresse': null},
      ],
    });
    expect(s.map((f) => f.place.name), ['OFPRA · Office français']);
    expect(s.first.place.subtitle, '201 rue Carnot, 94120 Fontenay');

    Map shop(String state, String lat) => {
          'adresse': '1 RUE A $lat', 'etat_administratif': state,
          'latitude': lat, 'longitude': '-0.6', 'liste_enseignes': ['DECATHLON'],
        };
    final c = PlaceSources.readCompanies({
      'results': [
        {
          'nom_complet': 'DECATHLON FRANCE', 'sigle': null,
          'siege': shop('A', '50.1'),
          'matching_etablissements': [shop('A', '44.8'), shop('F', '44.9')],
        },
        {'nom_complet': 'SCI DECATHLON', 'siege': shop('A', '45.0')},
      ],
    }, 'decathlon merignac');
    expect(c.map((f) => f.place.lat), [44.8, 50.1]);
    expect(c.first.place.name, 'Decathlon');

    // In a town only what is there stays, the nearer first.
    const at = LuxCam(lat: 44.84, lon: -0.65, zoom: 12);
    final o = Geocoding.order(c, ['decathlon', 'merignac'],
        what: ['decathlon'], anchor: at);
    expect(o.map((p) => p.lat), [44.8]);
  });

  test('past trips are kept once each', () async {
    SharedPreferences.setMockInitialValues({});
    final a = AppState();
    await pumpEventQueue();
    const x = LuxPlace(name: 'X', lat: 1, lon: 2);
    const y = LuxPlace(name: 'Y', lat: 3, lon: 4);
    PastTrip trip(LuxPlace? from, TravelMode m, int day) =>
        PastTrip(from: from, to: y, mode: m, at: DateTime(2026, 1, day));
    a.addTrip(trip(x, TravelMode.car, 1));
    a.addTrip(trip(null, TravelMode.car, 2));
    a.addTrip(trip(x, TravelMode.transit, 3));
    a.addTrip(trip(x, TravelMode.car, 4));
    expect(a.trips.map((t) => t.at.day), [4, 3, 2]);
    await a.renamePoint(y, 'Z', '');
    final b = AppState();
    await pumpEventQueue();
    expect(b.trips.map((t) => t.at.day), [4, 3, 2]);
    expect(b.trips.first.from!.name, 'X');
    expect(b.trips.last.from, isNull);
    expect(b.trips.every((t) => t.to.name == 'Z'), isTrue);
    await b.clearRecents();
    expect(b.trips, isEmpty);
  });

  test('a copy of the places', () async {
    SharedPreferences.setMockInitialValues({});
    final a = AppState(), b = AppState();
    await pumpEventQueue();
    const p = LuxPlace(name: 'A', lat: 1, lon: 2, kind: 'home');
    a.home = p;
    a.favorites.add(const LuxPlace(name: 'F', lat: 3, lon: 4, icon: 'heart'));
    final copy = await a.exportPlaces();
    expect(await b.importPlaces(copy), 2);
    expect(await b.importPlaces(copy), 2);
    expect(b.home!.name, 'A');
    expect(b.favorites.single.icon, 'heart');
    await expectLater(b.importPlaces('{"x":1}'), throwsFormatException);
    await expectLater(b.importPlaces('no'), throwsFormatException);
  });

  test('order of transit trips', () {
    TransitItinerary trip(int from, int to, int changes) => TransitItinerary(
          depart: DateTime(2030, 1, 1, 10, from),
          arrive: DateTime(2030, 1, 1, 10, to),
          durationSec: (to - from) * 60, transfers: changes, legs: const [],
        );
    final early = trip(0, 30, 2), late = trip(10, 40, 0);
    const now = TransitWhen();
    expect(sortTrips([late, early], TransitSort.fast, now).first, early);
    expect(sortTrips([early, late], TransitSort.changes, now).first, late);
    expect(
        sortTrips([early, late], TransitSort.fast,
            TransitWhen(DateTime(2030), true)).first,
        late);
  });

  test('names in map links', () {
    expect(
        SharedPlace.parse(
            'https://www.google.com/maps/place/Tour+Eiffel/@48.85,2.29,17z')!.text,
        'Tour Eiffel');
    expect(
        SharedPlace.parse(
            'https://www.google.com/maps/search/?api=1&query=ofpra+paris')!.text,
        'ofpra paris');
  });

  test('nearby places come nearest first', () {
    final r = Nearby.parse({
      'elements': [
        {'type': 'node', 'lat': 48.86, 'lon': 2.35, 'tags': {'name': 'Far'}},
        {'type': 'way', 'center': {'lat': 48.851, 'lon': 2.35}, 'tags': {'brand': 'Near', 'addr:street': 'Rue A'}},
        {'type': 'relation', 'tags': {'name': 'No point'}},
      ],
    }, 'fuel', 48.85, 2.35);
    expect(r.map((p) => p.name), ['Near', 'Far']);
    expect(r.first.subtitle, 'Rue A');
  });

  test('addresses of map points', () {
    final fr = Geocoding.parseFrance({
      'features': [
        {
          'properties': {
            'name': '10 Rue de Rivoli', 'city': 'Paris', 'postcode': '75004',
            'distance': 12,
          },
        },
      ],
    }, 48.8555, 2.36041)!;
    expect(fr.name, '10 Rue de Rivoli');
    expect(fr.subtitle, '75004 Paris · 48.85550, 2.36041');
    expect(Geocoding.parseFrance({'features': []}, 1, 2), isNull);

    LuxPlace osm(Map<String, dynamic> a, [String name = '']) =>
        Geocoding.parseNominatim({'address': a, 'name': name}, 55.7, 37.5)!;
    expect(
        osm({
          'road': 'Тверская улица', 'house_number': '7', 'city': 'Москва',
          'country_code': 'ru',
        }).name,
        'Тверская улица, 7');
    expect(
        osm({
          'road': 'Hauptstraße', 'house_number': '5', 'town': 'Kehl',
          'country_code': 'de',
        }, 'Hauptstraße').name,
        'Hauptstraße 5');
    final shop = osm({
      'road': 'Rue X', 'house_number': '3', 'village': 'Y',
      'country_code': 'fr',
    }, 'Boulangerie');
    expect((shop.name, shop.subtitle),
        ('Boulangerie', '3 Rue X · Y · 55.70000, 37.50000'));
    expect(Geocoding.parseNominatim({}, 1, 2), isNull);
  });
}
