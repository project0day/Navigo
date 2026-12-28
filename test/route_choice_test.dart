import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/map_catalog.dart';
import 'package:navigo/map/style_pack.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/core/strings.dart';
import 'package:navigo/core/lux_theme.dart';
import 'package:navigo/places/along.dart';
import 'package:navigo/route/nav_session.dart';
import 'package:navigo/route/route_choice.dart';
import 'package:navigo/route/route_service.dart';
import 'package:navigo/route/route_track.dart';
import 'package:navigo/route/speed_limits.dart';
import 'package:navigo/ui/along_sheet.dart';
import 'package:navigo/ui/route_panel.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

LuxRoute way(double km, double min, double toll) => LuxRoute(
      line: const [[45, 4], [45, 5]],
      meters: km * 1000,
      seconds: min * 60,
      steps: const [],
      hasToll: toll > 0,
      tollM: toll * 1000,
    );

String show(List<LuxRoute> l) => [
      for (final r in l) '${r.kind.name} ${(r.meters / 1000).round()}',
    ].join(', ');

/// North along a meridian, a point every 100 m.
final straight = [
  for (var i = 0; i <= 60; i++) [45 + i * 100 / 111194.9, 4.0],
];

void main() {
  test('fast, toll-free and short ways', () {
    expect(
        show(chooseCarRoutes([
          way(385, 240, 356), way(463, 400, 0), way(500, 425, 0),
          way(406, 419, 0), way(394, 423, 0),
        ])),
        'fast 385, free 463, freeShort 394');
    expect(
        show(chooseCarRoutes(
            [way(314, 211, 269), way(363, 396, 0), way(358, 395, 0)])),
        'fast 314, free 358');
    // Longer and slower than another one without tolls: never shown.
    expect(
        show(chooseCarRoutes(
            [way(245, 168, 226), way(318, 317, 0), way(285, 306, 0)])),
        'fast 245, free 285');
    expect(show(chooseCarRoutes([way(109, 94, 97), way(114, 108, 69)])),
        'fast 109, lessToll 114');
    expect(show(chooseCarRoutes([way(10, 20, 0), way(9, 21, 0)])),
        'fast 10, short 9');
    expect(
        show(chooseCarRoutes([way(109, 94, 97), way(130, 159, 0)],
            freeOnly: true)),
        'fast 130');
  });

  test('tolls and lanes of the engine', () {
    final r = RouteService.parseValhalla({
      'trip': {
        'legs': [
          {
            'shape': r'_c`|@_c`|@_ibE_ibE',
            'maneuvers': [
              {'type': 1, 'length': 1.0, 'time': 60, 'begin_shape_index': 0},
              {
                'type': 20, 'length': 5.0, 'time': 200, 'toll': true,
                'begin_shape_index': 1,
                'lanes': [
                  {'directions': 2},
                  {'directions': 48, 'active': 32},
                ],
              },
            ],
          },
        ],
        'summary': {'length': 6.0, 'time': 260, 'has_toll': true},
      },
    }).first;
    expect(r.tollM, 5000);
    expect([for (final l in r.steps[1].lanes) (l.dirs.length, l.valid)],
        [(1, false), (2, true)]);
  });

  test('tunnels are joined, short bridges are not tunnels', () {
    Map edge(double km, bool t) => {'length': km, 'tunnel': t, 'way_id': 1};
    final p = SpeedLimits.parseTrace({
      'edges': [
        edge(.5, false), edge(.3, true), edge(.05, false), edge(.4, true),
        edge(.5, false), edge(.04, true), edge(.21, false),
      ],
    }, 0, 2000);
    expect(SpeedLimits.joinTunnels(p), hasLength(1));
    final t = SpeedLimits.joinTunnels(p).first;
    expect((t.$1.round(), t.$2.round()), (500, 1250));
  });

  test('through a tunnel without satellites', () {
    var asked = 0;
    final nav = NavSession(
      LuxRoute(line: straight, meters: 6000, seconds: 300, steps: const [
        RouteStep(name: '', maneuver: 'depart|', meters: 6000, seconds: 300,
            lat: 45, lon: 4),
      ]),
      TravelMode.car,
      NavCallbacks(onProgress: () {}, onPrompt: (_) {},
          onReroute: () => asked++, onArrive: () {}),
    );
    final t0 = DateTime(2026);
    DateTime at(int s) => t0.add(Duration(seconds: s));
    NavFix fix(int s, double m) => NavFix(
        lat: 45 + m / 111194.9, lon: 4, time: at(s), speed: 20, heading: 0);
    for (var i = 0; i <= 10; i++) {
      nav.onLocation(fix(i, 20.0 * i));
    }
    for (var i = 11; i <= 60; i++) {
      nav.coast(at(i), 3000);
    }
    expect(nav.s, closeTo(1200, 25));
    // It stood in a jam: far behind the guess, still on the route.
    nav.onLocation(fix(61, 700));
    expect(nav.s, closeTo(700, 5));
    expect((nav.offRoute, asked), (false, 0));
    for (var i = 62; i < 400; i++) {
      nav.coast(at(i), 3000);
    }
    expect(nav.s, closeTo(3000, 1));
  });

  test('stops by the road', () {
    final track = RouteTrack(straight);
    LuxPlace p(double m, double side) =>
        LuxPlace(name: '$m', lat: 45 + m / 111194.9, lon: 4 + side / 78600);
    final got = AlongRoute.pick(
        [p(3000, 100), p(200, 0), p(5000, 900), p(1500, -50)], track, 500, 6000,
        wide: 400);
    expect([for (final g in got) g.place.name], ['1500.0', '3000.0']);
    expect(
        RouteService.readDetours({
          'durations': [
            [0, 100, 300], [90, 0, 260], [0, 0, 0],
          ],
        }, 1),
        [60]);
    RoadStop pump(double eur, double min) =>
        RoadStop(p(1000, 0), 1000, extra: min * 60, price: eur);
    // Two cents are not worth a quarter of an hour.
    expect(AlongRoute.order([pump(1.68, 15), pump(1.70, 1)]).first.price, 1.70);
  });

  group('cards', () {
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
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: Align(alignment: Alignment.bottomCenter, child: w),
          ),
        ),
      ));
      await t.pump(const Duration(milliseconds: 500));
      expect(t.takeException(), isNull);
    }

    testWidgets('tolls are told apart', (t) async {
      st.setDestination(const LuxPlace(name: 'Нант', lat: 47.2, lon: -1.55));
      final all = chooseCarRoutes(
          [way(385, 240, 356), way(463, 400, 0), way(394, 423, 0)]);
      st.showPreview(
        meters: 385000, seconds: 14400, line: all.first.line,
        alts: [
          for (final r in all)
            RouteAlt(meters: r.meters, seconds: r.seconds, line: r.line,
                kind: r.kind, tollM: r.tollM, hasToll: r.hasToll),
        ],
      );
      await put(t, RoutePreviewCard(
        state: st, onStart: () {}, onClose: () {}, onModeChanged: (_) {},
        onEdit: () {}, onSteps: () {}, onPickAlt: st.selectAlt,
      ));
      expect(find.textContaining('Платно 356'), findsOneWidget);
      expect(find.text('Бесплатно'), findsNWidgets(2));
      await t.tap(find.text('Бесплатный'));
      expect(st.tripKind, RouteKind.free);
    });

    testWidgets('a stop on the way', (t) async {
      await put(t, AlongSheet(
        from: 0,
        find: (kind, fuel) async => [
          const RoadStop(LuxPlace(name: 'Total', lat: 45, lon: 4), 4200,
              extra: 180, price: 1.689),
          const RoadStop(LuxPlace(name: 'Leclerc', lat: 45, lon: 4), 9000,
              extra: 20, price: 1.599),
        ],
      ));
      await t.tap(find.text('АЗС'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(t.takeException(), isNull);
      expect(find.text('+3 мин'), findsOneWidget);
      expect(find.text('по пути'), findsOneWidget);
    });

    test('the white map has a night of its own', () {
      final was = st.mapStyle;
      st.mapStyle = MapStyle.white;
      expect(st.renderedStyle, MapStyle.white);
      st.setTunnel(true);
      expect(st.renderedStyle, MapStyle.black);
      st.setTunnel(false);
      st.mapStyle = was;
      final docs = {for (final m in MapStyle.values) styleFor(m)};
      expect(docs, hasLength(MapStyle.values.length));
      for (final m in MapStyle.values) {
        expect(mapStyleInfo(m).dark, m.isDark);
      }
    });

    test('dark in a tunnel, light after it', () {
      st
        ..mapStyle = MapStyle.light
        ..theme = luxThemeById('day');
      expect(st.renderedStyle, MapStyle.light);
      st.setTunnel(true);
      expect((st.renderedStyle, st.effectiveTheme.isDark), (MapStyle.dark, true));
      st.setTunnel(false);
      expect((st.renderedStyle, st.effectiveTheme.isDark), (MapStyle.light, false));
    });
  });
}
