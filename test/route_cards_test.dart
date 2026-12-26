import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/places/opening_hours.dart';
import 'package:navigo/route/transit_model.dart';
import 'package:navigo/route/transit_service.dart';
import 'package:navigo/ui/search_page.dart';
import 'package:navigo/ui/go_buttons.dart';
import 'package:navigo/ui/route_panel.dart';
import 'package:navigo/ui/transit_page.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _at = DateTime.now().add(const Duration(minutes: 5));

TransitLeg _leg(TransitMode m, int from, int to,
        {String line = '', String a = '', String b = ''}) =>
    TransitLeg(
      mode: m, line: line, headsign: line.isEmpty ? '' : 'La Défense',
      fromName: a, toName: b, color: '#F2C931', textColor: '#000000',
      depart: _at.add(Duration(minutes: from)),
      arrive: _at.add(Duration(minutes: to)),
      durationSec: (to - from) * 60, distanceM: (to - from) * 80,
      fromLat: 48.86, fromLon: 2.33, toLat: 48.861, toLon: 2.32,
      points: const [[48.86, 2.33], [48.861, 2.32]], stops: const [],
    );

TransitItinerary _trip(int late) => TransitItinerary(
      depart: _at,
      arrive: _at.add(Duration(minutes: 36 + late)),
      durationSec: (36 + late) * 60, transfers: 0,
      legs: [
        _leg(TransitMode.walk, 0, 8, b: 'Palais Royal - Musée du Louvre'),
        _leg(TransitMode.subway, 10, 25 + late,
            line: '1', a: 'Palais Royal - Musée du Louvre', b: 'Franklin D. Roosevelt'),
        _leg(TransitMode.walk, 25 + late, 36 + late),
      ],
    );

void main() {
  late AppState st;
  setUp(() async {
    SharedPreferences.setMockInitialValues({'lux.lang': 'ru'});
    st = AppState();
    await pumpEventQueue();
    st.mode = TravelMode.transit;
    st.setDestination(const LuxPlace(name: 'Трокадеро', lat: 48.862, lon: 2.287));
    st.beginRouting(
        from: const LuxPlace(name: 'Лувр', lat: 48.8606, lon: 2.3376));
    st.showTransitOptions([_trip(0), _trip(6)]);
  });

  Future<void> show(WidgetTester t, Widget card) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: st,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: const Color(0xFFDCE6EC),
          body: Align(alignment: Alignment.bottomCenter, child: card),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 500));
    expect(t.takeException(), isNull);
  }

  testWidgets('guidance is offered at the start of the trip only', (t) async {
    var started = 0;
    Widget card(bool here) => TransitPreviewCard(
      state: st, canStart: here, onStart: () => started++, onClose: () {},
      onPick: (_) {}, onModeChanged: (_) {}, onEdit: () {}, onWhen: (_) {},
      onSort: (_) {},
    );
    await show(t, card(false));
    expect(find.text('Лувр'), findsOneWidget);
    expect(find.text('В путь'), findsNothing);
    expect(find.text('По шагам'), findsOneWidget);
    await show(t, card(true));
    await t.tap(find.text('В путь'));
    expect(started, 1);
  });

  testWidgets('a car route far away can be looked through', (t) async {
    st.mode = TravelMode.car;
    st.showPreview(meters: 9000, seconds: 1500,
        line: const [[48.86, 2.33], [48.861, 2.32]], origin: st.routeOrigin);
    var steps = 0, planned = 0;
    await show(t, RoutePreviewCard(
      state: st, canStart: false, onStart: () {}, onClose: () {},
      onModeChanged: (_) => planned++, onEdit: () {}, onSteps: () => steps++,
    ));
    expect(find.text('Поехали'), findsNothing);
    await t.tap(find.text('По шагам'));
    expect(steps, 1);
    await t.tap(find.byIcon(Symbols.toll_rounded));
    expect((planned, st.avoidTolls), (1, true));
  });

  testWidgets('a shop that shuts before the arrival', (t) async {
    st.mode = TravelMode.car;
    st.showPreview(meters: 9000, seconds: 1500,
        line: const [[48.86, 2.33], [48.861, 2.32]], origin: st.routeOrigin);
    final now = DateTime.now();
    String hm(int min) =>
        OpeningHours.clock(now.add(Duration(minutes: min)));
    Widget card() => RoutePreviewCard(
      state: st, canStart: true, onStart: () {}, onClose: () {},
      onModeChanged: (_) {}, onEdit: () {}, onSteps: () {},
    );
    st.setDestHours(OpeningHours.parse('Mo-Su ${hm(-60)}-${hm(10)}'));
    await show(t, card());
    expect(find.byIcon(Symbols.schedule_rounded), findsOneWidget);
    st.setDestHours(OpeningHours.parse('Mo-Su ${hm(-60)}-${hm(180)}'));
    await show(t, card());
    expect(find.byIcon(Symbols.schedule_rounded), findsNothing);
  });

  testWidgets('to a place and from it', (t) async {
    const shop = LuxPlace(name: 'Shop', lat: 48.86, lon: 2.34);
    final done = <String>[];
    Widget buttons({LuxPlace? from}) => GoButtons(
        place: shop, from: from,
        onTo: () => done.add('to'), onFrom: () => done.add('from'));
    await show(t, Column(mainAxisSize: MainAxisSize.min, children: [
      FromChip(
          from: st.routeOrigin!,
          onSearch: () => done.add('search'), onClear: () => done.add('clear')),
      const SizedBox(height: 30),
      buttons(),
      const SizedBox(height: 30),
      buttons(from: st.routeOrigin),
    ]));
    await t.tap(find.text('Сюда').first);
    await t.tap(find.text('Отсюда').first);
    await t.tap(find.byIcon(Symbols.close_rounded));
    expect(done, ['to', 'from', 'clear']);
    expect(find.text('Начало: Лувр'), findsNWidgets(2));
    final wide = [
      for (final s in ['Сюда', 'Отсюда'])
        t.getSize(find.ancestor(
            of: find.text(s).first, matching: find.byType(InkWell)).first),
    ];
    expect(wide[0], wide[1]);
  });

  test('so close that walking is the answer', () {
    final trips = TransitService().readTrips({
      'itineraries': [],
      'direct': [
        {
          'duration': 540, 'transfers': 0,
          'legs': [
            {
              'mode': 'WALK', 'duration': 540, 'distance': 640,
              'startTime': '2030-01-01T10:00:00Z', 'endTime': '2030-01-01T10:09:00Z',
              'from': {'name': 'START', 'lat': 38.5, 'lon': -120.2},
              'to': {'name': 'END', 'lat': 43.252, 'lon': -126.453},
              'legGeometry': {'points': '_p~iF~ps|U_ulLnnqC_mqNvxq`@', 'precision': 5},
            },
          ],
        },
      ],
    }, 'Shop', const TransitWhen());
    expect(trips.single.legs.single.isWalk, isTrue);
    expect(trips.single.durationSec, 540);
  });

  testWidgets('a past trip is chosen in the search', (t) async {
    st.home = const LuxPlace(name: 'H', lat: 5, lon: 5, kind: 'home');
    for (final (i, m) in TravelMode.values.indexed) {
      st.addTrip(PastTrip(
        from: i.isEven ? const LuxPlace(name: 'Трокадеро', lat: 1, lon: 1) : null,
        to: LuxPlace(name: 'Офра $i', lat: 2.0 + i, lon: 2),
        mode: m,
        at: DateTime.now().subtract(Duration(days: 3 - i)),
      ));
    }
    PastTrip? got;
    await show(
        t,
        Builder(
            builder: (c) => TextButton(
                onPressed: () => openPlaceSearch(c, onTrip: (p) => got = p),
                child: const Text('go'))));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('Откуда: Трокадеро'), findsNWidgets(2));
    await t.tap(find.text('Офра 2'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(got!.mode, TravelMode.foot);
    expect(find.text('Офра 2'), findsNothing);
  });
}
