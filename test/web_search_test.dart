import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/places/place_facts.dart';

void main() {
  const shop = LuxPlace(name: 'Café & Co', lat: 48.8, lon: 2.3, kind: 'poi', subtitle: 'cafe');

  test('the search holds the name and the address', () {
    final u = PlaceFacts.webSearch(shop, address: '1 rue X, Paris');
    expect(u.host, 'duckduckgo.com');
    expect(u.queryParameters['q'], 'Café & Co 1 rue X, Paris');
  });

  test('private points and plain streets have no search', () {
    expect(PlaceFacts.searchable(shop), isTrue);
    expect(PlaceFacts.searchable(const LuxPlace(name: 'A', lat: 1, lon: 1, kind: 'home', category: 'cafe')), isFalse);
    expect(PlaceFacts.searchable(const LuxPlace(name: 'A', lat: 1, lon: 1, category: 'street')), isFalse);
    expect(PlaceFacts.searchable(const LuxPlace(name: 'A', lat: 1, lon: 1)), isFalse);
  });
}
