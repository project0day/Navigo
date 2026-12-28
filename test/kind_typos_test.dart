import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/places/search_text.dart';

void main() {
  test('half words and slips find the kind', () {
    for (final q in ['pharm', 'Pharmacie', 'pharmacies', 'farmacie', 'апт', 'аптеки', 'aptheke']) {
      expect(kindIn(q)?.kind, 'pharmacy', reason: q);
    }
    expect(kindIn('restau')?.kind, 'restaurant');
    expect(kindIn('pharmacie lafayette')?.where, 'lafayette');
    expect(kindIn('louvre'), isNull);
    expect(kindIn('paris'), isNull);
    expect(typos('farmacie', 'pharmacie'), 2);
  });
}
