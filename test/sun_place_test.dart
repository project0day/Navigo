import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/suncalc.dart';

void main() {
  test('sun over Paris at midsummer noon', () {
    final s = sunPlace(DateTime.utc(2024, 6, 21, 12), 48.8566, 2.3522);
    expect(s.altitude, closeTo(64.5, 1.5));
    expect(s.azimuth, closeTo(185, 8));
  });
  test('sun under Berlin at midnight', () {
    final s = sunPlace(DateTime.utc(2024, 12, 21, 23), 52.52, 13.405);
    expect(s.altitude, lessThan(-40));
  });
  test('morning sun in the east', () {
    final s = sunPlace(DateTime.utc(2024, 3, 20, 7), 48.8566, 2.3522);
    expect(s.azimuth, inInclusiveRange(90, 130));
  });
}
