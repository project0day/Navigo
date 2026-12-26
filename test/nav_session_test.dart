import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/core/strings.dart';
import 'package:navigo/route/nav_phrases.dart';
import 'package:navigo/route/nav_session.dart';
import 'package:navigo/route/offline_router.dart';
import 'package:navigo/route/route_service.dart';
import 'package:navigo/route/route_track.dart';
import 'package:navigo/route/sim_drive.dart';
import 'package:navigo/route/speed_cameras.dart';
import 'package:navigo/route/speed_limits.dart';

Map<String, dynamic> read(String name) =>
    jsonDecode(File('test/fixtures/$name.json').readAsStringSync())
        as Map<String, dynamic>;

LuxRoute osrm(String name) => RouteService.parseOsrm(read(name)).first;
LuxRoute valhalla(String name) => RouteService.parseValhalla(read(name)).first;

class Trip {
  Trip(LuxRoute r) {
    nav = NavSession(
      r,
      TravelMode.car,
      NavCallbacks(
        onProgress: () => progress++,
        onPrompt: (p) => prompts.add((nav.s, p)),
        onReroute: () => reroutes++,
        onArrive: () => arrived++,
        onStop: stops.add,
      ),
    );
  }
  late final NavSession nav;
  final prompts = <(double, NavPrompt)>[];
  final stops = <int>[];
  int progress = 0, reroutes = 0, arrived = 0;
}

final t0 = DateTime(2026, 1, 1, 12);

Trip drive(LuxRoute r, {void Function(Trip t, SimDrive d)? each}) {
  final t = Trip(r);
  final sim = SimDrive(r, (_) {});
  for (var i = 0; i < 20000 && t.arrived == 0; i++) {
    t.nav.onLocation(sim.step(1, t0.add(Duration(seconds: i))));
    each?.call(t, sim);
  }
  return t;
}

void main() {
  final routes = {
    'city': osrm('city_osrm'),
    'moscow': osrm('moscow_osrm'),
    'motorway': osrm('motorway_osrm'),
    'stops': osrm('stops_osrm'),
    'offline': OfflineRouter.parse(read('moscow_offline')),
    'city, backup engine': valhalla('city_valhalla'),
    'stops, backup engine': valhalla('stops_valhalla'),
  };

  routes.forEach((name, r) {
    test('$name: every maneuver is spoken before it, no reroutes', () {
      final t = drive(r);
      expect(t.arrived, 1);
      expect(t.reroutes, 0);
      final missed = <String>[];
      for (final m in t.nav.maneuvers) {
        final heard = t.prompts.any((p) =>
            p.$2.kind != PromptKind.keepOn &&
            (p.$2.next == m || p.$2.then == m) &&
            p.$1 <= m.s + 6);
        if (!heard) missed.add('${m.step.key}@${m.s.round()}');
      }
      expect(missed, isEmpty);
      for (final lang in kLocales) {
        S.current = lang;
        for (final p in t.prompts) {
          final text = promptText(p.$2);
          expect(text, isNot(contains('{')));
          expect(text, isNot(contains('say')));
        }
      }
      S.current = kRu;
      // ignore: avoid_print
      print('--- $name: ${t.nav.maneuvers.length} maneuvers, '
          '${t.prompts.length} prompts');
      for (final p in t.prompts.take(14)) {
        // ignore: avoid_print
        print('${p.$1.round()} m: ${promptText(p.$2)}');
      }
      S.current = kEn;
    });
  });

  test('stops are reached in order', () {
    for (final n in ['stops', 'stops, backup engine']) {
      final t = drive(routes[n]!);
      expect(t.stops, [0], reason: n);
    }
  });

  test('arrival time stays steady', () {
    final r = routes['moscow']!;
    double? last;
    var jump = 0.0;
    var i = 0;
    drive(r, each: (t, d) {
      i++;
      final eta = i + t.nav.remainS;
      if (last != null) jump = math.max(jump, (eta - last!).abs());
      last = eta;
    });
    expect(jump, lessThan(20));
  });

  test('progress never goes back and stays near the truth', () {
    var prev = 0.0;
    drive(routes['city']!, each: (t, d) {
      expect(t.nav.s, greaterThanOrEqualTo(prev));
      prev = t.nav.s;
      if (t.arrived == 0) expect(t.nav.offRoute, isFalse);
    });
  });

  test('leaving the route asks once, then waits longer each time', () {
    final r = routes['moscow']!;
    final t = Trip(r);
    final sim = SimDrive(r, (_) {});
    var i = 0;
    for (; i < 200; i++) {
      t.nav.onLocation(sim.step(1, t0.add(Duration(seconds: i))));
    }
    final p = t.nav.position;
    final side = t.nav.track.bearingAt(t.nav.s) + 90;
    NavFix away(int k) {
      final d = 60.0 + k * 12;
      return NavFix(
        lat: p[0] + d * math.cos(side * math.pi / 180) / 110574,
        lon: p[1] +
            d *
                math.sin(side * math.pi / 180) /
                (111320 * math.cos(p[0] * math.pi / 180)),
        time: t0.add(Duration(seconds: i + k)),
        heading: side % 360,
        speed: 12,
      );
    }

    for (var k = 0; k < 6; k++) {
      t.nav.onLocation(away(k));
    }
    expect(t.reroutes, 1);
    for (var k = 6; k < 30; k++) {
      t.nav.onLocation(away(k));
    }
    expect(t.reroutes, inInclusiveRange(2, 3));
  });

  test('driving the wrong way is noticed', () {
    final r = routes['moscow']!;
    final t = Trip(r);
    for (var k = 0; k < 12; k++) {
      final s = 3000.0 - k * 12;
      final p = t.nav.track.pointAt(s);
      t.nav.onLocation(NavFix(
        lat: p[0],
        lon: p[1],
        time: t0.add(Duration(seconds: k)),
        heading: (t.nav.track.bearingAt(s) + 180) % 360,
        speed: 12,
      ));
    }
    expect(t.reroutes, greaterThan(0));
  });

  test('a false course while standing never reroutes', () {
    final t = Trip(routes['moscow']!);
    final p = t.nav.track.pointAt(100);
    for (var k = 0; k < 60; k++) {
      t.nav.onLocation(NavFix(
        lat: p[0],
        lon: p[1],
        time: t0.add(Duration(seconds: k)),
        heading: (t.nav.track.bearingAt(100) + 180) % 360,
        speed: 9,
      ));
    }
    expect(t.reroutes, 0);
  });

  test('a new session keeps the pause between requests', () {
    final r = routes['moscow']!;
    final asked = <int>[];
    NavSession? now;
    var k = 0;
    NavSession make() => NavSession(
          r,
          TravelMode.car,
          NavCallbacks(
            onProgress: () {},
            onPrompt: (_) {},
            onReroute: () => asked.add(k),
            onArrive: () {},
          ),
          after: now,
        );
    now = make();
    final p = now.track.pointAt(100);
    for (; k < 60; k++) {
      final n = asked.length;
      now!.onLocation(NavFix(
        lat: p[0] + 0.004,
        lon: p[1],
        time: t0.add(Duration(seconds: k)),
        speed: 9,
      ));
      if (asked.length > n) now = make();
    }
    expect(asked.length, lessThanOrEqualTo(4));
  });

  test('one bad fix changes nothing', () {
    final r = routes['city']!;
    final t = Trip(r);
    final sim = SimDrive(r, (_) {});
    for (var i = 0; i < 120; i++) {
      final f = sim.step(1, t0.add(Duration(seconds: i)));
      t.nav.onLocation(i % 25 == 24
          ? NavFix(lat: f.lat + 0.002, lon: f.lon, time: f.time, speed: 8)
          : f);
    }
    expect(t.reroutes, 0);
  });

  test('cameras: on the road, right direction, warned in advance', () {
    final r = routes['moscow']!;
    final track = RouteTrack(r.line);
    final all = CameraStore.parse(read('moscow_cams'));
    final cams = camsOnRoute(track, all);
    expect(cams, isNotEmpty);
    expect(cams.length, lessThan(all.length ~/ 4));
    final watch = CamWatch(cams);
    final heard = <double, double>{};
    final v = 60 / 3.6;
    for (var s = 0.0; s < track.length; s += v) {
      final (a, e) = watch.feed(s, v);
      if (e == CamEvent.ahead) heard[s + a!.distanceM] = a.distanceM;
    }
    // ignore: avoid_print
    print('cams ${all.length} in area, ${cams.length} on route, '
        'warned ${heard.length}: '
        '${heard.values.map((d) => d.round()).toList()}');
    expect(heard.length, cams.length);
  });

  test('a camera facing the other way is skipped', () {
    final track = RouteTrack([
      [55.0, 37.0],
      [55.02, 37.0],
    ]);
    SpeedCam cam({double? course, double? axis}) =>
        SpeedCam(lat: 55.01, lon: 37.0001, course: course, axis: axis);
    expect(camsOnRoute(track, [cam()]).length, 1);
    expect(camsOnRoute(track, [cam(course: 5)]).length, 1);
    expect(camsOnRoute(track, [cam(course: 180)]), isEmpty);
    expect(camsOnRoute(track, [cam(axis: 180)]).length, 1);
    expect(camsOnRoute(track, [cam(axis: 90)]), isEmpty);
  });

  test('speeding near a camera warns once more', () {
    final w = CamWatch([
      RouteCam(const SpeedCam(lat: 0, lon: 0, maxspeed: 60), 1000),
    ]);
    final events = <CamEvent>[];
    for (var s = 0.0; s < 1100; s += 25) {
      events.add(w.feed(s, 25).$2);
    }
    expect(events.where((e) => e == CamEvent.ahead).length, 1);
    expect(events.where((e) => e == CamEvent.slowDown).length, 1);
  });

  test('speed tags', () {
    expect(parseMaxspeed({'maxspeed': 'RU:urban'}), 60);
    expect(parseMaxspeed({'maxspeed': 'FR:rural'}), 80);
    expect(parseMaxspeed({'maxspeed': 'FR:zone30'}), 30);
    expect(parseMaxspeed({'maxspeed': '30 mph'}), 48);
    expect(parseMaxspeed({'maxspeed': 'none'}), isNull);
    expect(parseMaxspeed({'source:maxspeed': 'DE:urban'}), 50);
    expect(parseMaxspeed({'maxspeed': '50;60'}), 50);
  });

  test('the backup engine names maneuvers correctly', () {
    final body = read('city_valhalla');
    final raw = ((body['trip'] as Map)['legs'] as List).first['maneuvers'] as List;
    final steps = routes['city, backup engine']!.steps;
    for (var i = 0; i < raw.length; i++) {
      final text = (raw[i]['instruction'] as String).toLowerCase();
      final key = steps[i].key;
      if (text.startsWith('turn right')) expect(key, 'turn|right');
      if (text.startsWith('turn left')) expect(key, 'turn|left');
      if (text.startsWith('enter the roundabout')) {
        expect(key, startsWith('roundabout|right|'));
      }
    }
  });

  test('standing in a house beside the road is not leaving the route', () {
    for (final mode in [TravelMode.foot, TravelMode.car]) {
      final r = routes['city']!;
      var reroutes = 0, ticks = 0;
      final nav = NavSession(
        r,
        mode,
        NavCallbacks(
          onProgress: () => ticks++,
          onPrompt: (_) {},
          onReroute: () => reroutes++,
          onArrive: () {},
        ),
      );
      final a = r.line.first, rnd = math.Random(3);
      final side = nav.track.bearingAt(0) + 90;
      NavFix at(int i, double d) => NavFix(
            lat: a[0] +
                (d + rnd.nextDouble() * 6) *
                    math.cos(side * math.pi / 180) /
                    110574,
            lon: a[1] +
                (d + rnd.nextDouble() * 6) *
                    math.sin(side * math.pi / 180) /
                    (111320 * math.cos(a[0] * math.pi / 180)),
            time: t0.add(Duration(seconds: i)),
          );
      for (var i = 0; i < 90; i++) {
        nav.onLocation(at(i, 110));
      }
      expect((reroutes, nav.offRoute, nav.approaching), (0, false, true));
      expect(ticks, 90);
      for (var i = 0; i < 80; i++) {
        nav.onLocation(at(90 + i, 110 - i * 1.4));
      }
      expect((reroutes, nav.approaching), (0, false));
      // Walking off the other way still asks for a new route.
      for (var i = 0; i < 120; i++) {
        nav.onLocation(at(200 + i, 10 + i * 3.0));
      }
      expect(reroutes, greaterThan(0));
    }
  });
}
