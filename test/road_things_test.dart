import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/places/doors.dart';
import 'package:navigo/route/road_signs.dart';
import 'package:navigo/route/route_track.dart';
import 'package:navigo/ui/ruler_card.dart';
import 'package:navigo/ui/when_sheet.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Map<String, Object> node(int id, double lat, double lon, Map<String, String> t) =>
      {'type': 'node', 'id': id, 'lat': lat, 'lon': lon, 'tags': t};
  Map<String, Object> way(List<int> ids, List<(double, double)> g) => {
        'type': 'way',
        'nodes': ids,
        'geometry': [for (final (a, b) in g) {'lat': a, 'lon': b}],
      };

  test('the door of the own building, the main one first', () {
    final house = way([1, 2, 3, 4, 1],
        [(48, 2), (48, 2.001), (48.001, 2.001), (48.001, 2), (48, 2)]);
    final other = way([7, 8, 9, 7], [(48.0011, 2), (48.0011, 2.001), (48.002, 2), (48.0011, 2)]);
    final yes = node(1, 48, 2, {'entrance': 'yes'});
    final main = node(3, 48.001, 2.001, {'entrance': 'main'});
    final foreign = node(7, 48.0011, 2, {'entrance': 'main'});
    expect(Doors.pick([house, other, yes, main, foreign], 48.0004, 2.0004), (48.001, 2.001));
    expect(Doors.pick([house, yes, foreign], 48.0004, 2.0004), (48.0, 2.0));
    expect(Doors.pick([house, node(1, 48, 2, {'entrance': 'service'})], 48.0004, 2.0004), isNull);
    expect(Doors.pick([other, foreign], 48.0004, 2.0004), isNull);
  });

  test('lights once per junction, stop signs only when they face the car', () {
    final track = RouteTrack([[48.0, 2.0], [48.0, 2.02]]);
    final list = RoadSigns.read([
      node(1, 48.0, 2.005, {'highway': 'traffic_signals'}),
      node(2, 48.0, 2.0053, {'highway': 'traffic_signals'}),
      node(3, 48.0005, 2.007, {'highway': 'traffic_signals'}),
      node(11, 48.0, 2.0098, {'highway': 'stop'}),
      node(21, 48.0, 2.0152, {'highway': 'stop'}),
      node(31, 48.0, 2.018, {'highway': 'stop', 'direction': 'backward'}),
      way([10, 11, 12], [(48, 2.008), (48, 2.0098), (48, 2.01)]),
      way([20, 21, 22], [(48, 2.015), (48, 2.0152), (48, 2.017)]),
      way([32, 31, 33], [(48, 2.0195), (48, 2.018), (48, 2.0175)]),
    ], track, 0, track.length);
    expect([for (final r in list) (r.lon, r.stop)],
        [(2.005, false), (2.0098, true), (2.018, true)]);
  });

  test('hours to leave at, also over midnight', () {
    final l = whenHours(DateTime(2026, 12, 31, 20, 40), tomorrow: false);
    expect(l, hasLength(12));
    expect(l[1], DateTime(2026, 12, 31, 21));
    expect(l[4], DateTime(2027, 1, 1));
    final m = whenHours(DateTime(2026, 12, 31, 20, 40), tomorrow: true);
    expect((m.first, m.last), (DateTime(2027, 1, 1, 6), DateTime(2027, 1, 1, 21)));
  });

  test('the ruler adds up its parts', () {
    expect(rulerLength([[48, 2]]), 0);
    expect(rulerLength([[48, 2], [48.01, 2], [48, 2]]), closeTo(2224, 6));
  });

  testWidgets('the best hour is named and any bar can be chosen', (t) async {
    SharedPreferences.setMockInitialValues({});
    final st = AppState();
    var n = 0;
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: st,
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: WhenView(ask: (_) async => (n++ == 5 ? 1200.0 : 2400.0)),
          ),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 320));
    for (var i = 0; i < 14; i++) {
      await t.pump(const Duration(milliseconds: 330));
    }
    await t.pumpAndSettle();
    expect(n, 12);
    expect(find.text(st.formatDuration(1200)), findsOneWidget);
    await t.tap(find.text('40').first);
    await t.pump();
    expect(find.text(st.formatDuration(2400)), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
