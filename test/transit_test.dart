import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:navigo/map/still_filter.dart';
import 'package:navigo/route/route_track.dart';
import 'package:navigo/route/transit_model.dart';
import 'package:navigo/route/transit_service.dart';
import 'package:navigo/route/transit_session.dart';

Future<List<TransitItinerary>> _plans() {
  final body = File('test/fixtures/paris_transit.json').readAsStringSync();
  return TransitService(
    client: MockClient((_) async => http.Response.bytes(utf8.encode(body), 200)),
  ).plan(fromLat: 48.853, fromLon: 2.3499, toLat: 48.87, toLon: 2.295, toLabel: 'Home');
}

class _Trip {
  _Trip(this.plan, this.now) {
    ride = TransitSession(
      plan,
      TransitCallbacks(
        onLeg: (i) => log.add('leg$i'),
        onBoard: () => log.add('board'),
        onExitSoon: () => log.add('soon${ride.stopsLeft}'),
        onMissed: () => log.add('missed'),
        onArrive: () => log.add('arrive'),
      ),
      clock: () => now,
    );
  }
  final TransitItinerary plan;
  DateTime now;
  final log = <String>[];
  late final TransitSession ride;

  /// Moves along [line] at [v] m/s with noise.
  void move(List<List<double>> line, double v, {bool Function()? until}) {
    final t = RouteTrack(line), rnd = math.Random(1);
    for (var s = 0.0; s <= t.length + v; s += v) {
      now = now.add(const Duration(seconds: 1));
      final p = t.pointAt(s);
      ride.onLocation(p[0] + (rnd.nextDouble() - .5) * 1e-4,
          p[1] + (rnd.nextDouble() - .5) * 1e-4,
          accuracy: 8, speed: v);
      if (until?.call() ?? false) return;
    }
  }

  void stay(double lat, double lon, int seconds) {
    for (var i = 0; i < seconds; i++) {
      now = now.add(const Duration(seconds: 1));
      ride.onLocation(lat, lon, accuracy: 10);
    }
  }

  void dark(int seconds, {bool Function()? until}) {
    for (var i = 0; i < seconds; i += 3) {
      now = now.add(const Duration(seconds: 3));
      ride.tick();
      if (until?.call() ?? false) return;
    }
  }
}

void main() {
  late TransitItinerary metro;
  setUpAll(() async {
    metro = (await _plans()).firstWhere((p) => p.legs.length == 3);
  });

  test('names, distances and stop times are read', () {
    expect(metro.legs.last.toName, 'Home');
    expect(metro.legs.first.fromName, '');
    expect(metro.legs[1].distanceM, inInclusiveRange(4000, 7000));
    expect(metro.legs[1].stops.length, 8);
    expect(metro.legs[1].stops.first.time, isNotNull);
  });

  test('sitting at home never arrives by the clock', () {
    final t = _Trip(metro, metro.depart);
    t.stay(48.8530, 2.3499, 3600);
    expect(t.ride.index, 0);
    expect(t.ride.arrived, isFalse);
    expect(t.log.toSet(), {'missed'});
    expect(t.log.length, lessThan(55));
  });

  test('metro without a signal underground', () {
    final t = _Trip(metro, metro.depart);
    final legs = metro.legs;
    t.move(legs[0].points, 1.5);
    expect(t.log, ['leg1']);
    expect(t.ride.phase, RidePhase.wait);
    t.dark(1500, until: () => t.ride.phase == RidePhase.ride);
    expect(t.ride.stopsLeft, 9);
    t.dark(1200, until: () => t.ride.index == 2);
    expect(t.log, ['leg1', 'board', 'soon1', 'leg2']);
    t.move(legs[2].points, 1.4, until: () => t.ride.arrived);
    expect(t.log.last, 'arrive');
  });

  test('a late bus is waited for and followed by position', () {
    final l = metro.legs[1];
    final bus = TransitLeg(
      mode: TransitMode.bus,
      fromName: l.fromName, toName: l.toName,
      fromLat: l.fromLat, fromLon: l.fromLon, toLat: l.toLat, toLon: l.toLon,
      depart: l.depart, arrive: l.arrive, durationSec: l.durationSec,
      distanceM: l.distanceM, points: l.points, line: '72', stops: l.stops,
    );
    final t = _Trip(
      TransitItinerary(
        depart: metro.depart, arrive: metro.arrive,
        durationSec: metro.durationSec, transfers: 0,
        legs: [metro.legs[0], bus, metro.legs[2]],
      ),
      metro.depart,
    );
    t.move(metro.legs[0].points, 1.5);
    final late = l.depart.add(const Duration(minutes: 2)).difference(t.now);
    t.stay(l.fromLat, l.fromLon, math.max(0, late.inSeconds));
    expect(t.ride.phase, RidePhase.wait);
    expect(t.log, ['leg1']);
    t.move(l.points, 9);
    expect(t.log.take(3), ['leg1', 'board', 'soon1']);
    t.stay(l.toLat, l.toLon, 10);
    expect(t.ride.index, 2);
    expect(t.log.contains('missed'), isFalse);
    expect(t.ride.eta.isAfter(metro.arrive), isTrue);
  });

  test('a lying phone does not wander, a walk is followed', () {
    final f = StillFilter(), r = math.Random(4);
    f.accept(48.85, 2.35, accuracy: 20);
    var moves = 0;
    for (var i = 0; i < 600; i++) {
      if (f.accept(48.85 + (r.nextDouble() - .5) * 3e-4,
          2.35 + (r.nextDouble() - .5) * 4e-4,
          accuracy: 20 + r.nextDouble() * 15,
          speed: r.nextDouble() * 0.6,
          speedAccuracy: 1)) {
        moves++;
      }
    }
    expect(moves, lessThan(3));
    var lat = f.lat, taken = 0;
    for (var i = 0; i < 60; i++) {
      lat += 1.3 / 110574;
      if (f.accept(lat, f.lon, accuracy: 6, speed: 1.3, speedAccuracy: 0.5)) taken++;
    }
    expect(taken, 60);
    // Without a measured speed the marker still catches up.
    for (var i = 0; i < 60; i++) {
      lat += 1.3 / 110574;
      f.accept(lat, f.lon, accuracy: 10);
    }
    expect((f.lat - lat).abs() * 110574, lessThan(20));
  });
}
