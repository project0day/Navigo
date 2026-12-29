import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/places/search_text.dart';

void main() {
  test('coordinates in many forms', () {
    void near((double, double)? got, double a, double b) {
      expect(got, isNotNull);
      expect(got!.$1, closeTo(a, 1e-4));
      expect(got.$2, closeTo(b, 1e-4));
    }

    near(coordsIn('48.8584, 2.2945'), 48.8584, 2.2945);
    near(coordsIn('48.8584 2.2945'), 48.8584, 2.2945);
    near(coordsIn('48,8584 2,2945'), 48.8584, 2.2945);
    near(coordsIn('48,8584; 2,2945'), 48.8584, 2.2945);
    near(coordsIn('-33.8568, 151.2153'), -33.8568, 151.2153);
    near(coordsIn('N 52.5163 E 13.3777'), 52.5163, 13.3777);
    near(coordsIn('40.6892 N, 74.0445 W'), 40.6892, -74.0445);
    near(coordsIn('48°51\'30.2"N 2°17\'40.2"E'), 48.858389, 2.294500);
    near(coordsIn('55°45′N 37°37′E'), 55.75, 37.616667);
    near(coordsIn('geo:52.52,13.405'), 52.52, 13.405);
    near(coordsIn('https://maps.example.org/place/@48.8584,2.2945,17z'), 48.8584, 2.2945);
    expect(coordsIn('201 rue carnot'), isNull);
    expect(coordsIn('12 5'), isNull);
    expect(coordsIn('95.5, 2.5'), isNull);
    expect(coordsIn('pharmacie'), isNull);
  });
}
