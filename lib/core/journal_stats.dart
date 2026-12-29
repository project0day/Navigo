/// Sums over recorded trips: periods, places and badges.
library;

import 'dart:math' as math;

import 'app_state.dart' show TravelMode;
import 'journal.dart';

enum Span { month, half, year, all }

class Sums {
  Sums(this.trips);
  final List<Trip> trips;

  late final double meters = trips.fold(0.0, (a, t) => a + t.meters);
  late final double seconds = trips.fold(0.0, (a, t) => a + t.seconds);
  late final double moving = trips.fold(0.0, (a, t) => a + t.moving);
  late final double top = trips.fold(0.0, (a, t) => math.max(a, t.top));
  late final Trip? longest = trips.isEmpty
      ? null
      : trips.reduce((a, b) => b.meters > a.meters ? b : a);

  /// Metres by country and by "CC|town", largest first.
  late final List<MapEntry<String, double>> countries = _sum((t) => t.countries);
  late final List<MapEntry<String, double>> cities = _sum((t) => t.cities);

  double get avg => moving > 0 ? meters / moving : 0;

  List<MapEntry<String, double>> _sum(Map<String, double> Function(Trip) f) {
    final m = <String, double>{};
    for (final t in trips) {
      f(t).forEach((k, v) => m[k] = (m[k] ?? 0) + v);
    }
    return m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }
}

class Bar {
  const Bar(this.from, this.label, this.meters);
  final DateTime from;
  final String label;
  final double meters;
}

class JournalStats {
  JournalStats._();

  static DateTime since(Span s, DateTime now) => switch (s) {
        Span.month => DateTime(now.year, now.month),
        Span.half => DateTime(now.year, now.month - 5),
        Span.year => DateTime(now.year),
        Span.all => DateTime(1970),
      };

  static List<Trip> within(List<Trip> all, Span s, DateTime now,
          {TravelMode? mode}) =>
      [
        for (final t in all)
          if (!t.start.isBefore(since(s, now)) && (mode == null || t.mode == mode))
            t,
      ];

  /// Columns for the chart: days of the month, months, or years.
  static List<Bar> bars(List<Trip> trips, Span s, DateTime now,
      List<String> months) {
    final out = <Bar>[];
    switch (s) {
      case Span.month:
        final days = DateTime(now.year, now.month + 1, 0).day;
        for (var d = 1; d <= days; d++) {
          out.add(Bar(DateTime(now.year, now.month, d),
              d == 1 || d % 5 == 0 ? '$d' : '', 0));
        }
      case Span.half:
      case Span.year:
        final n = s == Span.half ? 6 : 12;
        final first = s == Span.half ? now.month - 5 : 1;
        for (var i = 0; i < n; i++) {
          final d = DateTime(now.year, first + i);
          out.add(Bar(d, months[d.month - 1], 0));
        }
      case Span.all:
        final y0 = trips.isEmpty
            ? now.year
            : trips.map((t) => t.start.year).reduce(math.min);
        for (var y = math.min(y0, now.year - 1); y <= now.year; y++) {
          out.add(Bar(DateTime(y), '$y', 0));
        }
    }
    final sums = List<double>.filled(out.length, 0);
    for (final t in trips) {
      for (var i = out.length - 1; i >= 0; i--) {
        if (!t.start.isBefore(out[i].from)) {
          sums[i] += t.meters;
          break;
        }
      }
    }
    return [
      for (var i = 0; i < out.length; i++)
        Bar(out[i].from, out[i].label, sums[i]),
    ];
  }

  static bool night(Trip t) => t.start.hour >= 22 || t.start.hour < 5;
  static bool early(Trip t) =>
      t.start.hour >= 5 && (t.start.hour < 6 || t.start.hour == 6 && t.start.minute < 30);

  static List<TripBadge> badges(List<Trip> all) {
    final s = Sums(all);
    final km = s.meters / 1000;
    double modeKm(TravelMode m) =>
        all.where((t) => t.mode == m).fold(0.0, (a, t) => a + t.meters) / 1000;
    final longest = (s.longest?.meters ?? 0) / 1000;
    return [
      TripBadge('km100', km, 100),
      TripBadge('km1000', km, 1000),
      TripBadge('km10000', km, 10000),
      TripBadge('earth', km, 40075),
      TripBadge('trips100', all.length.toDouble(), 100),
      TripBadge('long300', longest, 300),
      TripBadge('long800', longest, 800),
      TripBadge('lands2', s.countries.length.toDouble(), 2),
      TripBadge('lands5', s.countries.length.toDouble(), 5),
      TripBadge('lands10', s.countries.length.toDouble(), 10),
      TripBadge('towns10', s.cities.length.toDouble(), 10),
      TripBadge('towns50', s.cities.length.toDouble(), 50),
      TripBadge('night', all.where(night).length.toDouble(), 5),
      TripBadge('early', all.where(early).length.toDouble(), 5),
      TripBadge('bike', modeKm(TravelMode.bike), 100),
      TripBadge('walk', modeKm(TravelMode.foot), 50),
    ];
  }

  /// A flag from a country code.
  static String flag(String cc) => cc.length != 2
      ? '🏳'
      : String.fromCharCodes(cc.toUpperCase().codeUnits.map((c) => c - 65 + 0x1F1E6));
}

class TripBadge {
  const TripBadge(this.id, this.have, this.need);
  final String id;
  final double have, need;
  bool get done => have >= need;
  double get part => (have / need).clamp(0.0, 1.0);
}
