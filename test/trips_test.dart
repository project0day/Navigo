import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/core/desk.dart';
import 'package:navigo/core/journal.dart';
import 'package:navigo/core/strings.dart';
import 'package:navigo/core/trip_log.dart';
import 'package:navigo/route/elevation.dart';
import 'package:navigo/route/route_service.dart';
import 'package:navigo/route/transit_model.dart';
import 'package:navigo/ui/climb_view.dart';
import 'package:navigo/ui/transit_page.dart';
import 'package:navigo/ui/trips_page.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppState st;
  setUp(() async {
    SharedPreferences.setMockInitialValues({'lux.lang': 'ru'});
    S.current = const Locale('ru');
    st = AppState();
    await pumpEventQueue();
  });

  Future<void> put(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: st,
      child: MaterialApp(home: Scaffold(body: w)),
    ));
    await t.pump(const Duration(milliseconds: 500));
    expect(t.takeException(), isNull);
  }

  test('climbs ignore small waves', () {
    final c = Climb.of(
        [(0, 100), (100, 102), (200, 100), (300, 130), (400, 128), (500, 90)]);
    expect((c.up, c.down), (30, 40));
    final line = [for (var i = 0; i <= 5000; i++) [45 + i * 1e-4, 4.0]];
    expect(Elevation.thin(line).length, inInclusiveRange(238, 243));
  });

  test('a flatter way is offered only when it saves a climb', () async {
    Map<String, Object> reply(String path, String body) {
      if (path == '/height') {
        final hilly = !body.contains('4.02');
        return {
          'range_height': [[0, 100], [500, hilly ? 190 : 110], [1000, 100]],
        };
      }
      expect(body, contains('"use_hills":0'));
      return {
        'trip': {
          'legs': [
            {'shape': r'_c`|@_ajsF_ibE_ibE', 'maneuvers': const <Object>[]},
          ],
          'summary': {'length': 1.4, 'time': 400},
        },
      };
    }

    final client = MockClient((q) async =>
        http.Response(jsonEncode(reply(q.url.path, q.body)), 200));
    Elevation.I = Elevation(client: client);
    addTearDown(() => Elevation.I = Elevation());
    const base = LuxRoute(
      line: [[45, 4], [45.01, 4]], meters: 1000, seconds: 300, steps: []);
    final r = await RouteService(client: client)
        .withFlat([base], TravelMode.bike, const []);
    expect(r.first, base);
    expect(r.length, lessThanOrEqualTo(2));
  });

  test('links of the launcher and the widget', () {
    const p = LuxPlace(name: 'x', lat: 45.75, lon: 4.85);
    final (to, mode) = Desk.read(Desk.link(p, 'Дом & сад', TravelMode.foot))!;
    expect((to.name, to.lat, to.lon, mode),
        ('Дом & сад', 45.75, 4.85, TravelMode.foot));
    expect(Desk.read('geo:45,4'), isNull);
    expect(Desk.read('navigo:to?lat=95&lon=4'), isNull);
  });

  test('trips are kept and summed by month', () async {
    st.logTrip(120, 600);
    st.logTrip(12000, 900);
    await st.setMode(TravelMode.transit);
    st.logTrip(9000, 900);
    expect(st.tripLog, hasLength(1));
    final again = AppState();
    await pumpEventQueue();
    expect(again.tripLog.single.meters, 12000);
    final now = DateTime(2026, 2, 10);
    final m = TripMonth.last([
      TripRec(DateTime(2025, 12, 31), 5000, 60, TravelMode.car),
      TripRec(DateTime(2026, 2, 1), 7000, 60, TravelMode.bike),
      TripRec(DateTime(2026, 2, 2), 1000, 60, TravelMode.car),
    ], now);
    expect([for (final x in m) x.month], [9, 10, 11, 12, 1, 2]);
    expect((m[3].meters(), m[5].meters(), m[5].meters(TravelMode.car)),
        (5000, 8000, 1000));
  });

  testWidgets('my trips', (t) async {
    final now = DateTime.now();
    Journal.I.trips.add(Trip(
      id: '1', start: now, end: now, meters: 350000, seconds: 14400,
      moving: 13000, top: 33, mode: TravelMode.car, to: 'Lyon',
      countries: {'FR': 350000},
    ));
    addTearDown(Journal.I.trips.clear);
    await put(t, const TripsPage(price: 1.7));
    expect(find.text('350 км'), findsWidgets);
    await t.scrollUntilVisible(find.text('≈ 23 л · 39 €'), 400, scrollable: find.byType(Scrollable).first);
    await t.scrollUntilVisible(find.text('Lyon'), 400, scrollable: find.byType(Scrollable).first);
    expect(t.takeException(), isNull);
  });

  testWidgets('hills of a route', (t) async {
    Elevation.I = Elevation(
      client: MockClient((_) async => http.Response(
          jsonEncode({
            'range_height': [[0, 100], [500, 1190], [1000, 100]],
          }),
          200)),
    );
    addTearDown(() => Elevation.I = Elevation());
    await put(t, ClimbView(state: st, line: const [[45, 4], [45.01, 4]]));
    expect(find.text('1090 м'), findsNWidgets(2));
    await t.drag(find.byType(CustomPaint).last, const Offset(30, 0));
    expect(t.takeException(), isNull);
  });

  testWidgets('a reminder to leave', (t) async {
    final at = DateTime.now().add(const Duration(hours: 5));
    TransitLeg leg(TransitMode m) => TransitLeg(
          mode: m, fromName: 'A', toName: 'B', fromLat: 45, fromLon: 4,
          toLat: 45.1, toLon: 4, depart: at, arrive: at, durationSec: 60,
          distanceM: 100, points: const [[45, 4], [45.1, 4]], line: '42',
        );
    final plan = TransitItinerary(
      depart: at, arrive: at.add(const Duration(minutes: 30)),
      durationSec: 1800, transfers: 0,
      legs: [
        leg(TransitMode.values.firstWhere((m) => !leg(m).isWalk)),
      ],
    );
    expect(Desk.canRemind(plan), isTrue);
    st.setDestination(const LuxPlace(name: 'B', lat: 45.1, lon: 4));
    await st.setMode(TravelMode.transit);
    st.showTransitOptions([plan]);
    await put(t, TransitPreviewCard(
      state: st, onStart: () {}, onClose: () {}, onPick: (_) {},
      onModeChanged: (_) {}, canStart: true, onWhen: (_) {}, onSort: (_) {},
      onEdit: () {},
    ));
    expect(find.textContaining('Напомнить в'), findsOneWidget);
  });
}
