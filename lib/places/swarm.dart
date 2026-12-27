/// Thousands of satellites at once, followed in an isolate of their own.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import '../core/sky.dart';

const _rad = math.pi / 180;

/// A satellite above the horizon.
class Overhead {
  const Overhead(this.index, this.at, this.lit);

  /// Below zero for the stations.
  final int index;
  final SkyPoint at;
  final bool lit;
}

/// A pass worth going outside for.
class Flyby {
  const Flyby(this.name, this.count, this.pass);
  final String name;

  /// Satellites flying in a row, 1 for a single one.
  final int count;
  final SatPass pass;
}

class SatTrack {
  const SatTrack(this.name, this.height, this.points, this.now);
  final String name;
  final double height;

  /// x, y, z triples in Earth radii, half an orbit back and ahead.
  final Float32List points;

  /// The triple the satellite is at.
  final int now;
}

/// [spacing] seconds apart, x, y, z in Earth radii that turn with the Earth.
class SwarmFrame {
  const SwarmFrame(this.at, this.from, this.to);
  static const spacing = 60;
  final DateTime at;
  final Float32List from, to;
}

class Swarm {
  Swarm._(this._iso, this._port, this._inbox, this.length);

  final Isolate _iso;
  final SendPort _port;
  final ReceivePort _inbox;
  final int length;
  final Map<int, Completer<Object?>> _open = {};
  int _next = 0;

  /// [csv] holds orbital elements of the constellation, [stations] of the few
  /// bright ones.
  static Future<Swarm?> start(Uint8List? csv, Uint8List? stations) async {
    final inbox = ReceivePort();
    final iso = await Isolate.spawn(_work, (inbox.sendPort, csv, stations));
    final first = Completer<(SendPort, int)>();
    Swarm? me;
    inbox.listen((m) {
      switch (m) {
        case (final SendPort p, final int n):
          first.complete((p, n));
        case (final int id, final Object? r):
          me?._open.remove(id)?.complete(r);
      }
    });
    final (port, n) = await first.future;
    return me = Swarm._(iso, port, inbox, n);
  }

  Future<T?> _ask<T>(String what, List<Object?> args) {
    final id = _next++;
    final c = _open[id] = Completer<Object?>();
    _port.send((id, what, args));
    return c.future.then((r) => r as T?);
  }

  Future<SwarmFrame?> frame(DateTime at) => _ask('frame', [at.toUtc()]);

  Future<SatTrack?> track(int index, DateTime at) =>
      _ask('track', [index, at.toUtc()]);

  Future<List<Overhead>?> above(DateTime at, double lat, double lon) =>
      _ask('above', [at.toUtc(), lat, lon]);

  Future<List<Flyby>?> flybys(DateTime from, double lat, double lon) =>
      _ask('flybys', [from.toUtc(), lat, lon]);

  void close() {
    _iso.kill(priority: Isolate.immediate);
    _inbox.close();
    for (final c in _open.values) {
      c.complete(null);
    }
    _open.clear();
  }

  static void _work((SendPort, Uint8List?, Uint8List?) a) {
    List<NamedSat> read(Uint8List? b) =>
        b == null ? const [] : NamedSat.readAll(utf8.decode(b));
    final all = read(a.$2);
    final big = bright(read(a.$3));
    final inbox = ReceivePort();
    a.$1.send((inbox.sendPort, all.length));
    inbox.listen((m) {
      final (int id, String what, List<Object?> v) = m as (int, String, List<Object?>);
      Object? r;
      try {
        r = switch (what) {
          'frame' => frameOf(all, v[0]! as DateTime),
          'track' => trackOf(
              (v[0]! as int) < 0
                  ? big[-(v[0]! as int) - 1]
                  : all[v[0]! as int],
              v[1]! as DateTime),
          'above' =>
            aboveOf(all, big, v[0]! as DateTime, v[1]! as double, v[2]! as double),
          'flybys' =>
            flybysOf(all, big, v[0]! as DateTime, v[1]! as double, v[2]! as double),
          _ => null,
        };
      } catch (_) {}
      a.$1.send((id, r));
    });
  }

  /// The two space stations; everything docked to them flies along.
  static List<NamedSat> bright(List<NamedSat> all) => [
        for (final (start, name) in const [('ISS (ZARYA', 'ISS'), ('CSS (TIANHE', 'Tiangong')])
          if (all.where((s) => s.name.startsWith(start)).firstOrNull case final s?)
            NamedSat(name, s.launch, s.orbit),
      ];

  static void _put(Float32List to, int i, SatPlace? p) {
    if (p == null) {
      to[i * 3] = double.nan;
      return;
    }
    final up = 1 + p.height / 6371, la = p.lat * _rad, lo = p.lon * _rad;
    to[i * 3] = up * math.cos(la) * math.cos(lo);
    to[i * 3 + 1] = up * math.cos(la) * math.sin(lo);
    to[i * 3 + 2] = up * math.sin(la);
  }

  static SwarmFrame frameOf(List<NamedSat> all, DateTime at) {
    final a = Float32List(all.length * 3), b = Float32List(all.length * 3);
    final then = at.add(const Duration(seconds: SwarmFrame.spacing));
    for (final (i, s) in all.indexed) {
      _put(a, i, s.orbit.at(at));
      _put(b, i, s.orbit.at(then));
    }
    return SwarmFrame(at, a, b);
  }

  static SatTrack? trackOf(NamedSat s, DateTime at) {
    final here = s.orbit.at(at);
    if (here == null) return null;
    const half = 92;
    final p = Float32List((half * 2 + 1) * 3);
    for (var m = -half; m <= half; m++) {
      _put(p, m + half, s.orbit.at(at.add(Duration(seconds: m * 30))));
    }
    return SatTrack(s.name, here.height, p, half);
  }

  static List<Overhead> aboveOf(List<NamedSat> all, List<NamedSat> big,
      DateTime at, double lat, double lon) {
    final sun = sunAt(at);
    final out = <Overhead>[];
    void add(int index, NamedSat s) {
      final p = s.orbit.at(at);
      if (p == null) return;
      final k = Satellite.look(p, at, lat, lon);
      if (k.alt > 0) out.add(Overhead(index, k, Satellite.sunlit(p, sun)));
    }

    for (final (i, s) in all.indexed) {
      add(i, s);
    }
    for (final (i, s) in big.indexed) {
      add(-i - 1, s);
    }
    return out;
  }

  /// Fresh launches still fly low and in a row, the famous string of lights.
  static List<List<NamedSat>> trains(List<NamedSat> all) {
    final by = <String, List<NamedSat>>{};
    for (final s in all) {
      if (s.launch.isNotEmpty) (by[s.launch] ??= []).add(s);
    }
    final late = (by.keys.toList()..sort()).reversed.take(12);
    return [
      for (final k in late)
        if (by[k]!.length >= 10)
          by[k]!..sort((a, b) => a.orbit.altitude.compareTo(b.orbit.altitude)),
    ].where((l) => l[l.length ~/ 2].orbit.altitude < 345).take(4).toList();
  }

  static List<Flyby> flybysOf(List<NamedSat> all, List<NamedSat> big,
      DateTime from, double lat, double lon) {
    final out = [
      for (final s in big)
        for (final p in s.orbit.passes(from, lat, lon)) Flyby(s.name, 1, p),
      for (final t in trains(all))
        for (final p in t[t.length ~/ 2].orbit.passes(from, lat, lon, max: 2))
          Flyby('Starlink', t.length, p),
    ]..sort((a, b) => a.pass.start.compareTo(b.pass.start));
    return out;
  }
}
