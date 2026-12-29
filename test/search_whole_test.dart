import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/places/search_text.dart';

void main() {
  test('a begun word is not a whole one', () {
    expect(whole(tokens('do'), 'Domaine universitaire'), isFalse);
    expect(whole(tokens('ho'), 'Hôpital Necker'), isFalse);
  });
  test('words typed in full match', () {
    expect(whole(tokens('lidl'), 'Lidl'), isTrue);
    expect(whole(tokens('gare de lyon'), 'Gare de Lyon'), isTrue);
    expect(whole(tokens('hopital'), 'Hôpital Necker'), isTrue);
  });
}
