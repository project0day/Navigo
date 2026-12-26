import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/core/strings.dart';
import 'package:navigo/places/fuel.dart';
import 'package:navigo/places/nearby.dart';
import 'package:navigo/places/station_facts.dart';
import 'package:navigo/ui/fuel_parts.dart';
import 'package:navigo/ui/search_page.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final raw = File('test/fixtures/lyon_fuel.json').readAsStringSync();
  final now = DateTime(2026, 12, 26, 20);

  setUp(() => S.current = const Locale('ru'));

  test('prices of the real feed', () {
    final all = FuelPrices.parse(jsonDecode(raw) as Map, now: now);
    expect(all.length, greaterThan(20));
    for (final s in all) {
      expect(s.prices, isNotEmpty);
      for (final p in s.prices.values) {
        expect(p.eur, inInclusiveRange(0.4, 4));
        expect(now.difference(p.at).inDays, lessThanOrEqualTo(30));
      }
      expect(s.address, isNot(s.address.toUpperCase()));
    }
    final s = all.first;
    expect(FuelPrices.closest(all, s.lat, s.lon), s);
    expect(FuelPrices.closest(all, 48.0, 2.0), isNull);
  });

  test('a stale price is not a price', () {
    Map one(String at, {String? gone}) => {
          'results': [
            {
              'geom': {'lat': 45.7, 'lon': 4.8},
              'adresse': "12 RUE DE L'EGLISE",
              'ville': 'Lyon',
              'gazole_prix': 1.9,
              'gazole_maj': at,
              'e10_prix': 1.8,
              'e10_maj': '2026-12-26T08:05:00+00:00',
              'e10_rupture_type': ?gone,
            },
          ],
        };
    final old = FuelPrices.parse(one('2026-09-01T10:00:00+00:00'), now: now);
    expect(old.single.prices.keys, ['e10']);
    expect(old.single.prices['e10']!.at, DateTime(2026, 12, 26, 8, 5));
    expect(old.single.address, "12 Rue de L'Eglise, Lyon");
    final out = FuelPrices.parse(
        one('2026-12-26T10:00:00+00:00', gone: 'temporaire'),
        now: now);
    expect(out.single.missing, {'e10'});
    expect(out.single.prices.keys, ['gazole']);
  });

  test('asked once, silent abroad', () async {
    var asked = 0;
    final f = FuelPrices(client: MockClient((r) async {
      asked++;
      expect(r.url.queryParameters['where'],
          "within_distance(geom, geom'POINT(4.835 45.760)', 10km)");
      return http.Response.bytes(utf8.encode(raw), 200);
    }));
    await f.near(45.76, 4.8351);
    await f.near(45.7601, 4.8352);
    expect(asked, 1);
    expect(await f.near(55.75, 37.6), isEmpty);
    expect(asked, 1);
  });

  test('chargers and car parks', () async {
    SharedPreferences.setMockInitialValues({});
    expect(
      chargerFacts({
        'socket:type2': '2',
        'socket:type2:output': '22 kW',
        'socket:type2_combo': '1',
        'socket:type2_combo:output': '150000',
        'capacity': '3',
      }),
      ['До 150 кВт', 'Type 2', 'CCS', 'Мест: 3'],
    );
    expect(parkingFacts({'fee': 'no', 'parking': 'underground'}),
        ['Бесплатно', 'Подземная']);
    final list = Nearby.parse({
      'elements': [
        {
          'lat': 45.76, 'lon': 4.83,
          'tags': {'amenity': 'parking', 'fee': 'yes', 'capacity': '120'},
        },
      ],
    }, 'parking', 45.76, 4.83);
    expect(list.single.subtitle, 'Платно · Мест: 120');
  });

  test('the car and the fuel are remembered', () async {
    SharedPreferences.setMockInitialValues({});
    final a = AppState();
    await pumpEventQueue();
    const spot = LuxPlace(name: 'car', lat: 45.7, lon: 4.8, icon: 'car');
    await a.setCar(spot);
    await a.setFuel('gazole');
    final b = AppState();
    await pumpEventQueue();
    expect(b.isCar(spot), isTrue);
    expect(b.fuel, 'gazole');
    await b.setCar(null);
    final c = AppState();
    await pumpEventQueue();
    expect(c.car, isNull);
  });

  testWidgets('the search lists stations by price', (t) async {
    t.view.physicalSize = const Size(1080, 2000);
    t.view.devicePixelRatio = 2.6;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'lux.lang': 'ru'});
    final st = AppState();
    await t.pump();
    // Fresh dates, or the prices would age out of the test.
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final body = raw.replaceAll(RegExp(r'2026-1\d-\d\dT'), '${day}T');
    final web = MockClient((r) async => r.url.host.contains('economie')
        ? http.Response.bytes(utf8.encode(body), 200)
        : http.Response('', 404));
    await http.runWithClient(() async {
      await t.pumpWidget(ChangeNotifierProvider.value(
        value: st,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'Roboto'),
          home: const PlaceSearchPage(
            kind: 'fuel',
            around: LuxPlace(name: 'x', lat: 45.76, lon: 4.835),
          ),
        ),
      ));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      List<double> prices() => [
            for (final w in t.widgetList<Text>(find.textContaining(' €')))
              double.parse(w.data!.split(' ').first),
          ];
      expect(prices().length, greaterThan(5));
      await t.tap(find.text('Дешевле'));
      await t.pump(const Duration(milliseconds: 300));
      final p = prices();
      expect(p, [...p]..sort());
    }, () => web);
    await t.pump(const Duration(seconds: 60));
  });

  testWidgets('a station shows the own fuel first', (t) async {
    final s = FuelStation(
      lat: 45, lon: 4, address: '', allDay: true, missing: const {'e85'},
      prices: {
        'gazole': (eur: 1.94, at: DateTime.now()),
        'sp98': (eur: 2.069, at: DateTime.now()),
      },
    );
    SharedPreferences.setMockInitialValues({'lux.lang': 'ru'});
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AppState(),
      child: MaterialApp(
          home: Scaffold(body: FuelCard(station: s, mine: 'sp98'))),
    ));
    await t.pump();
    expect(t.getTopLeft(find.text('SP98')).dy,
        lessThan(t.getTopLeft(find.text('Дизель')).dy));
    expect(find.text('1.940 €'), findsOneWidget);
    expect(find.text('Нет в наличии'), findsOneWidget);
  });
}
