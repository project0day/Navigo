import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/places/nearby.dart';
import 'package:navigo/places/world_places.dart';

Map<String, Object> raw(String name, {double sure = 0.95, String kind = 'cafe', String? status, String? phone}) => {
      '@name': name,
      'confidence': sure,
      'basic_category': kind,
      'taxonomy': '{"primary":"$kind"}',
      'addresses': '[{"country":"FR","freeform":"28 Rue Paul Bert","locality":"Lyon","postcode":"69003"}]',
      'operating_status': ?status,
      if (phone != null) 'phones': '["$phone"]',
      'websites': '["example.org"]',
    };

void main() {
  const lat = 45.7578, lon = 4.8351;

  test('a place is read with its street, telephone and site', () {
    final p = WorldPlaces.parse(raw('Le Zinc', phone: '+33478723027'), lat, lon)!;
    expect(p.kind, 'cafe');
    expect(p.street, '28 Rue Paul Bert');
    expect(p.town, 'Lyon');
    expect(p.phone, '+33 4 78 72 30 27');
    expect(p.site, 'https://example.org');
    final again = WorldPlaces.unpack(WorldPlaces.pack([p])).single;
    expect(again.toRow(), p.toRow());
  });

  test('closed and doubtful places are left out', () {
    expect(WorldPlaces.parse(raw('A', status: 'permanently_closed'), lat, lon), isNull);
    expect(WorldPlaces.parse(raw('A', sure: 0.3), lat, lon), isNull);
    expect(WorldPlaces.parse(raw('A', sure: 0.5, kind: 'attorney_or_law_firm'), lat, lon), isNull);
    expect(WorldPlaces.parse(raw('A', sure: 0.5), lat, lon), isNotNull);
  });

  test('broken fields do not lose the place', () {
    final p = WorldPlaces.parse({...raw('A'), 'phones': '[', 'addresses': '[null]', 'taxonomy': '3'}, lat, lon);
    expect(p?.phone, '');
    expect(p?.street, '');
  });

  test('one general word does not make two places the same', () {
    expect(WorldPlaces.alike('Pharmacie', 'Pharmacie Voltaire'), isFalse);
    expect(WorldPlaces.alike('Pharmacie Voltaire', 'Voltaire'), isTrue);
    expect(WorldPlaces.alike('Pharmacie Voltaire', 'Pharmacie Reboul'), isFalse);
    expect(WorldPlaces.alike('Café Bellecour', 'CAFE BELLECOUR LYON'), isTrue);
  });

  test('the newest edition is taken', () {
    expect(
        WorldPlaces.edition('<Prefix>tiles/</Prefix><Prefix>tiles/2026-12-16.0/</Prefix>'
            '<Prefix>tiles/2026-11-18.0/</Prefix>'),
        '2026-12-16.0');
    expect(WorldPlaces.edition('<Error/>'), isNull);
  });

  test('a listed place gets what it lacks and keeps what it has', () async {
    final w = WorldPlaces(reader: (x, y) async =>
        [WorldPlaces.parse(raw('Le Zinc', phone: '+33478723027'), lat, lon)!]);
    const p = LuxPlace(name: 'Zinc', lat: lat + 0.0002, lon: lon, category: 'cafe');
    Nearby.keep(p.lat, p.lon, {'website': 'https://own.example', 'addr:street': 'Rue X'});
    expect(await w.fill(p), isTrue);
    final t = Nearby.tagsOf(p);
    expect(t['phone'], '+33 4 78 72 30 27');
    expect(t['website'], 'https://own.example');
    expect(t['addr:street'], 'Rue X');
    expect(t['name'], isNull);
    expect(await w.fill(p), isFalse);
  });

  test('lists take only sure places, the search needs every word', () async {
    var asked = 0;
    final w = WorldPlaces(reader: (x, y) async {
      asked++;
      return asked > 1
          ? []
          : [
              WorldPlaces.parse(raw('Le Zinc'), lat, lon)!,
              WorldPlaces.parse(raw('Café Rouge', sure: 0.72), lat, lon + 0.004)!,
              WorldPlaces.parse(raw('Pain', kind: 'bakery'), lat, lon + 0.002)!,
            ];
    });
    expect([for (final p in (await w.near('cafe', lat, lon))!) p.name], ['Le Zinc']);
    expect(asked, 4);
    expect(w.named('cafe rouge', lat, lon).single.name, 'Café Rouge');
    expect(w.named('rouge bleu', lat, lon), isEmpty);
    expect(await w.near('toilets', lat, lon), isNull);
    expect(asked, 4);
  });

  test('a server that fails is left alone and breaks nothing', () async {
    final w = WorldPlaces(reader: (x, y) async => throw 'no');
    expect(await w.near('cafe', lat, lon), isNull);
    expect(await w.at('Le Zinc', lat, lon), isNull);
  });
}
