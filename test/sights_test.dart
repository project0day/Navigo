import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/sights.dart';

void main() {
  Map<String, dynamic> row(String id, String? name, String img) => {
        'i': {'value': 'http://www.wikidata.org/entity/$id'},
        if (name != null) 'l': {'value': name},
        'img': {'value': 'http://commons.wikimedia.org/wiki/Special:FilePath/$img'},
      };

  test('the famous come first, those without a name are left out', () {
    final l = Sights.parse([
      row('Q2', 'музей', 'A%20b.jpg'),
      row('Q1', 'Tower', 'Caf%C3%A9.jpg'),
      row('Q3', null, 'x.jpg'),
    ], {'Q1': (190, 48.0, 2.0), 'Q2': (20, 48.1, 2.1), 'Q3': (50, 48.2, 2.2)});
    expect([for (final s in l) (s.id, s.name, s.file)],
        [('Q1', 'Tower', 'Café.jpg'), ('Q2', 'Музей', 'A_b.jpg')]);
    expect(Sight.read(l.first.toJson()).lat, 48.0);
  });

  test('fame decides how early a sight shows, a small town has its own', () {
    Sight s(int fame) => Sight('Q', 'n', 0, 0, fame, 'f');
    expect(s(190).from(20), 11);
    expect(s(30).from(20), 14);
    expect(s(7).from(20), 16);
    expect(s(7).from(1), 12);
  });

  test('the address of a picture', () {
    expect(
        Sights.thumb('Example.jpg'),
        'https://upload.wikimedia.org/wikipedia/commons/thumb/'
        'a/a9/Example.jpg/250px-Example.jpg');
  });
}
