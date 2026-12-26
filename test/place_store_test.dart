import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:navigo/map/carto/carto_style.dart';
import 'package:navigo/places/place_media.dart';
import 'package:navigo/places/place_store.dart';
import 'package:navigo/places/wiki.dart';

void main() {
  late Directory dir;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('store');
    await PlaceStore.open(dir);
  });
  tearDown(() {
    PlaceStore.close();
    dir.deleteSync(recursive: true);
  });

  test('a place asked for once is not asked for again', () async {
    var asked = 0;
    var down = true;
    final media = PlaceMedia(client: MockClient((_) async {
      asked++;
      if (down) return http.Response('', 503);
      return http.Response(
        jsonEncode({
          'name': 'Boulangerie',
          'osm_type': 'node',
          'osm_id': 7,
          'address': {'road': 'Rue Haute', 'house_number': '3', 'city': 'Lyon'},
          'extratags': {'opening_hours': 'Mo-Sa 07:00-19:00', 'phone': '1'},
        }),
        200,
      );
    }));
    Future<PlaceDetails> ask() =>
        media.details(45.1, 4.8, tappedName: 'Boulangerie', locale: 'fr');

    expect((await ask()).address, isEmpty);
    down = false;
    final first = await ask();
    expect(asked, 2);
    final again = await ask();
    expect(asked, 2);
    expect(again.toJson(), first.toJson());
    expect(again.openingHours, 'Mo-Sa 07:00-19:00');
    expect(again.tags['phone'], '1');
  });

  test('old answers are dropped', () {
    PlaceStore.put('a', ['x']);
    expect(PlaceStore.get('a'), ['x']);
    expect(PlaceStore.get('a', age: const Duration(seconds: -1)), isNull);
    expect(PlaceStore.get('b'), isNull);
  });

  test('an article survives the trip', () {
    const w = PlaceWiki(extract: 'e', population: 5, photos: ['u']);
    PlaceStore.put('w', w.toJson());
    final j = PlaceStore.get('w')! as Map<String, dynamic>;
    expect(PlaceWiki.fromJson(j).toJson(), w.toJson());
  });

  test('satellite pictures from space and from planes meet', () {
    final s = jsonDecode(buildCartoStyle(dark: true, satellite: true)) as Map;
    final src = s['sources'] as Map;
    expect(src['sat-far']['maxzoom'] + 1, src['sat-near']['minzoom']);
    final ids = [for (final l in s['layers'] as List) l['id']];
    expect(ids.indexOf('sat-far') + 1, ids.indexOf('sat-near'));
  });
}
