/// Places by the road ahead and the minutes a stop there costs.
library;

import 'dart:math' as math;

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/geo_math.dart';
import '../route/overpass.dart';
import '../route/route_service.dart';
import '../route/route_track.dart';
import 'fuel.dart';
import 'nearby.dart';
import 'pack_places.dart';
import 'tiles_near.dart';

const kAlong = [
  'fuel', 'charging', 'toilets', 'cafe', 'restaurant', 'supermarket',
  'pharmacy', 'parking',
];

class RoadStop {
  const RoadStop(this.place, this.s, {this.extra, this.price});
  final LuxPlace place;

  /// Metres of the route where one leaves it.
  final double s;

  /// Seconds on top of the trip, null when unknown.
  final double? extra;

  /// Euros a litre.
  final double? price;
}

class AlongRoute {
  AlongRoute(this._routes, {Overpass? overpass, FuelPrices? fuel})
      : _api = overpass ?? Overpass(),
        _fuel = fuel ?? FuelPrices.I;

  final RouteService _routes;
  final Overpass _api;
  final FuelPrices _fuel;

  /// Null when the servers do not answer.
  Future<List<RoadStop>?> find(
    String kind,
    RouteTrack track,
    double s,
    TravelMode mode, {
    String fuel = '',
  }) async {
    final reach = switch (mode) {
      TravelMode.car => 90000.0,
      TravelMode.bike => 15000.0,
      _ => 4000.0,
    };
    final wide = mode == TravelMode.car ? 1200.0 : 400.0;
    final end = math.min(track.length, s + reach);
    var found = const <RoadStop>[];
    if (kind == 'fuel' && fuel.isNotEmpty) {
      found = await _pumps(track, s, end, fuel);
    }
    if (found.isEmpty) {
      final here = track.pointAt(s);
      final pack = await PackPlaces.near(kind, _points(track, s, end), wide);
      var places = pack == null
          ? null
          : Nearby.parse(pack, kind, here[0], here[1], max: 400);
      // The map tiles first: they answer fast and are often on the phone.
      if (places == null && TilesNear.knows(kind)) {
        final first = math.min(end, s + 30000);
        places = await TilesNear.along(kind, _points(track, s, first), wide);
        if (places != null &&
            first < end &&
            pick(places, track, s, end, wide: wide * 1.3).length < 6) {
          final more =
              await TilesNear.along(kind, _points(track, first, end), wide);
          if (more != null) places = [...places, ...more];
        }
      }
      if (places == null) {
        final body = await _api.query(
          '[out:json][timeout:20];nwr${kNearby[kind]}'
          '(around:${wide.round()},${_path(track, s, end)});'
          'out tags center 400;',
          minGap: const Duration(seconds: 1),
        );
        if (body is! Map) return null;
        places = Nearby.parse(body, kind, here[0], here[1], max: 400);
      }
      found = pick(places, track, s, end, wide: wide * 1.3);
    }
    if (found.isEmpty) return const [];
    final extra = await _routes.detours(
        mode, track, s, [for (final f in found) (f.s, f.place.lat, f.place.lon)]);
    DLog.w('along', '$kind ${found.length}, detours=${extra != null}');
    final out = [
      for (final (i, f) in found.indexed)
        RoadStop(f.place, f.s, extra: extra?[i], price: f.price),
    ];
    // A stop that costs a third of an hour is not on the way.
    final near = [
      for (final f in out)
        if ((f.extra ?? 0) < 1200) f,
    ];
    return order(near.isEmpty ? out : near);
  }

  static List<RoadStop> order(List<RoadStop> all) {
    final priced = all.isNotEmpty && all.every((f) => f.price != null);
    double cost(RoadStop f) => priced
        // Forty litres against the time and the fuel of the detour.
        ? f.price! * 40 + (f.extra ?? 300) / 60 * 0.35
        : f.s / 1000 + (f.extra ?? 300) / 60 * 4;
    return [...all]..sort((a, b) => cost(a).compareTo(cost(b)));
  }

  /// Spreads the choice over the road, the ones closest to it first.
  static List<RoadStop> pick(
      List<LuxPlace> all, RouteTrack track, double s, double end,
      {required double wide, int max = 14}) {
    final near = <(RoadStop, double)>[];
    for (final p in all) {
      final m = track.match(p.lat, p.lon, from: s, to: end, maxOffset: wide);
      if (m == null || m.s < s + 150) continue;
      near.add((RoadStop(p, m.s), m.offset));
    }
    near.sort((a, b) => a.$1.s.compareTo(b.$1.s));
    if (near.length <= max) return [for (final n in near) n.$1];
    final out = <RoadStop>[];
    final step = near.length / max;
    for (var i = 0; i < max; i++) {
      final part = near.sublist(
          (i * step).floor(), math.min(near.length, ((i + 1) * step).floor()));
      out.add(part.reduce((a, b) => b.$2 < a.$2 ? b : a).$1);
    }
    return out;
  }

  Future<List<RoadStop>> _pumps(
      RouteTrack track, double s, double end, String fuel) async {
    const radius = 2500.0;
    final all = await _fuel.along(
      [
        for (var x = s; x <= end; x += radius * 1.6) track.pointAt(x),
      ],
      fuel,
      km: radius / 1000,
    );
    if (all == null) return const [];
    final out = <RoadStop>[];
    for (final f in all) {
      final m = track.match(f.lat, f.lon, from: s, to: end, maxOffset: radius);
      final price = f.prices[fuel]?.eur;
      if (m == null || price == null || m.s < s + 150) continue;
      out.add(RoadStop(
        LuxPlace(
          name: f.address.split(',').first,
          subtitle: f.address,
          lat: f.lat,
          lon: f.lon,
          category: 'fuel',
        ),
        m.s,
        price: price,
      ));
      if (out.length == 14) break;
    }
    return _names(out);
  }

  /// The feed has no brands, the map has.
  Future<List<RoadStop>> _names(List<RoadStop> all) async {
    if (all.isEmpty) return all;
    final body = await PackPlaces.near('fuel',
            [for (final f in all) (f.place.lat, f.place.lon)], 150) ??
        await _api.query(
      '[out:json][timeout:8];('
      '${[
        for (final f in all)
          'nwr${kNearby['fuel']}(around:150,${f.place.lat.toStringAsFixed(5)},'
              '${f.place.lon.toStringAsFixed(5)});',
      ].join()}'
      ');out tags center 60;',
      minGap: const Duration(seconds: 1),
    ).timeout(const Duration(seconds: 6), onTimeout: () => null);
    if (body is! Map) return all;
    final named = Nearby.parse(body, 'fuel', 0, 0, max: 60);
    return [
      for (final f in all)
        () {
          for (final n in named) {
            if (distanceM(n.lat, n.lon, f.place.lat, f.place.lon) < 160) {
              return RoadStop(f.place.copyWith(name: n.name), f.s,
                  price: f.price);
            }
          }
          return f;
        }(),
    ];
  }

  static List<(double, double)> _points(RouteTrack track, double s, double end) => [
        for (var x = s; x < end; x += 500) (track.pointAt(x)[0], track.pointAt(x)[1]),
        (track.pointAt(end)[0], track.pointAt(end)[1]),
      ];

  static String _path(RouteTrack track, double s, double end) {
    final step = math.max(500.0, (end - s) / 90);
    return [
      for (var x = s; x < end; x += step) track.pointAt(x),
      track.pointAt(end),
    ].map((p) => '${p[0].toStringAsFixed(4)},${p[1].toStringAsFixed(4)}').join(',');
  }
}
