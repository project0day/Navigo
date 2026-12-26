import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:navigo/offline/address_book.dart';

const _head = 'id;id_fantoir;numero;rep;nom_voie;code_postal;code_insee;'
    'nom_commune;lon;lat';

String _row(String n, String rep, String street, double lon, double lat,
        [String code = '23000', String city = 'Guéret']) =>
    'x;x;$n;$rep;$street;$code;23096;$city;$lon;$lat';

void main() {
  test('a register is packed and searched without a network', () async {
    final dir = Directory.systemTemp.createTempSync('book');
    addTearDown(() => dir.deleteSync(recursive: true));
    final body = gzip.encode(utf8.encode([
      _head,
      _row('2', '', "Rue de l'Église", 1.87, 46.17),
      _row('12', '', "Rue de l'Église", 1.871, 46.171),
      _row('12', 'bis', "Rue de l'Église", 1.8712, 46.1712),
      _row('5', '', 'Avenue Pasteur', 1.88, 46.16),
      _row('7', '', 'Avenue Pasteur', 2.0, 46.0, '23200', 'Aubusson'),
    ].join('\n')));
    final book = AddressBook(
        dir: dir, client: MockClient((_) async => http.Response.bytes(body, 200)));
    await book.download('23', 'Creuse');
    expect(book.installed['23']!.$1, 'Creuse');
    expect(book.busy, isEmpty);

    // As after a restart, with no network at all.
    final again = AddressBook(
        dir: dir, client: MockClient((_) async => throw Exception('offline')));
    final hit = (await again.find('12 rue eglise gueret')).single.place;
    expect(hit.name, "12 Rue de l'Église");
    expect(hit.lat, closeTo(46.171, 1e-5));
    expect(hit.lon, closeTo(1.871, 1e-5));
    expect((await again.find('12 bis rue eglise')).single.place.name,
        "12 bis Rue de l'Église");
    expect((await again.find('pasteur 23200')).single.place.subtitle,
        '23200 Aubusson');
    expect(await again.find('gueret'), isEmpty);
    expect(await again.find('rue victor hugo'), isEmpty);
    await again.remove('23');
    expect(dir.listSync(), isEmpty);
  });
}
