import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/places/brand_names.dart';
import 'package:navigo/places/geocoding.dart';
import 'package:navigo/places/search_text.dart';

const _lyon = LuxCam(lat: 45.7578, lon: 4.8320, zoom: 13);

Map<String, Object> _spot(String name, double lat, double lon, String city, String value,
        {String key = 'shop'}) =>
    {
      'properties': {'name': name, 'osm_key': key, 'osm_value': value, 'city': city, 'country': '-'},
      'geometry': {'coordinates': [lon, lat]},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('chains typed in Russian get the name on their sign', () {
    for (final (q, want) in [
      ('Икеа', 'IKEA'), ('икея', 'IKEA'), ('леруа', 'Leroy Merlin'), ('Леруа Мерлен', 'Leroy Merlin'),
      ('Карфур', 'Carrefour'), ('каррефур', 'Carrefour'), ('Макдоналдс', "McDonald's"),
      ('макдональдс', "McDonald's"), ('Лидл', 'Lidl'), ('Декатлон', 'Decathlon'), ('декатл', 'Decathlon'),
      ('дикатлон', 'Decathlon'), ('Ашан', 'Auchan'), ('Старбакс', 'Starbucks'), ('Норауто', 'Norauto'),
    ]) {
      expect(brandOf(q), want, reason: q);
    }
    for (final q in ['Париж', 'Лувр', 'аптека', 'улица Риволи', 'ikea', 'вокзал', 'мост', 'Лион', 'кафе', 'каф\u00e9', 'школа']) {
      expect(brandOf(q), isNull, reason: q);
    }
    expect(signGuess('улица Гамбетта 5', 'fr'), 'rue gambetta 5');
    expect(signLanguage(45.76, 4.83), 'fr');
    expect(signLanguage(52.52, 13.40), 'de');
    expect(signLanguage(48.85, 2.35), 'fr');
  });

  test('everyday Russian words find their kind', () {
    for (final (q, want) in [
      ('кинотеатр', 'cinema'), ('почта', 'post'), ('парк', 'park'), ('парковка', 'parking'), ('парк', 'park'),
      ('торговый центр', 'mall'), ('тц', 'mall'), ('автомойка', 'car_wash'), ('шиномонтаж', 'car_repair'),
      ('пекарня', 'bakery'), ('вокзал', 'station'), ('стоматолог', 'dentist'), ('бассейн', 'pool'),
      ('аптека', 'pharmacy'), ('туалет', 'toilets'), ('парикмахерская', 'beauty'),
    ]) {
      expect(kindIn(q)?.kind, want, reason: q);
      expect(kindIn(q)?.exact, isTrue, reason: q);
    }
  });

  Geocoding geo(List<Uri> asked, {bool wiki = false}) => Geocoding(client: MockClient((r) async {
        asked.add(r.url);
        final q = r.url.queryParameters['q'] ?? '';
        Object body = {'features': <Object>[]};
        if (r.url.host == 'photon.komoot.io') {
          final near = r.url.queryParameters.containsKey('bbox');
          body = {
            'features': [
              if (q == 'IKEA') ...[
                if (!near) _spot('ИКЕА', 55.85, 37.50, 'Москва', 'furniture'),
                if (!near) _spot('IKEA', 48.90, 2.50, 'Paris', 'furniture'),
                _spot('IKEA', 45.7300, 4.9600, 'Saint-Priest', 'furniture'),
              ],
              if (q == 'Икеа') _spot('Икеа', 55.85, 37.50, 'Москва', 'furniture'),
              if (q == 'Basilique de Fourvière')
                _spot('Basilique de Fourvière', 45.7623, 4.8226, 'Lyon', 'attraction', key: 'tourism'),
              if (q == 'Фурвьер') _spot('Фурвьер', 55.0, 37.0, 'Тула', 'clothes'),
            ],
          };
        } else if (r.url.host == 'ru.wikipedia.org') {
          body = {
            'query': {
              'pages': [
                if (r.url.queryParameters['gpssearch'] == 'Фурвьер')
                  {
                    'index': 1,
                    'title': 'Фурвьер',
                    'description': 'базилика',
                    'langlinks': [{'lang': 'fr', 'title': 'Basilique de Fourvière'}],
                  },
              ],
            },
          };
        }
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }));

  setUp(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('navigo/places'), (_) async => <Object>[]));

  test('a shop typed in Russian is the one in this town', () async {
    final asked = <Uri>[];
    final l = await geo(asked).suggest('Икеа', near: _lyon, language: 'ru');
    expect(l.first.name, 'IKEA');
    expect(l.first.subtitle, contains('Saint-Priest'));
    expect(l.every((p) => p.distanceKm! < 150), isTrue, reason: l.map((p) => '${p.name} ${p.distanceKm}').join('; '));
    expect(asked.any((u) => u.queryParameters['q'] == 'Икеа'), isFalse);
  });

  test('a sight typed in Russian is looked for under its own name', () async {
    final l = await geo([]).suggest('Фурвьер', near: _lyon, language: 'ru');
    expect(l.first.name, 'Basilique de Fourvière');
  });
}
