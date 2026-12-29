import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart' show TravelMode;
import 'package:navigo/core/journal.dart';
import 'package:navigo/core/journal_stats.dart';
import 'package:navigo/route/nav_session.dart' show NavFix;

Trip trip(DateTime d, double km, {TravelMode mode = TravelMode.car, Map<String, double>? c}) {
  final at = d.hour == 0 ? d.add(const Duration(hours: 12)) : d;
  return Trip(
      id: '${at.millisecondsSinceEpoch}',
      start: at,
      end: at.add(const Duration(hours: 1)),
      meters: km * 1000,
      seconds: 3600,
      moving: 3000,
      top: 30,
      mode: mode,
      countries: c,
    );
}

void main() {
  test('recorder keeps a sane way and drops jumps', () {
    final t0 = DateTime(2026, 5, 1, 8);
    final r = TripRecorder(TravelMode.car, to: 'Alexanderplatz', at: t0);
    // Berlin, eastward at about 14 m/s.
    for (var i = 0; i <= 60; i++) {
      r.add(NavFix(
          lat: 52.5200,
          lon: 13.3500 + i * 0.0002,
          time: t0.add(Duration(seconds: i)),
          speed: 14,
          accuracy: 6));
    }
    final before = r.meters;
    expect(before, closeTo(60 * 13.6, 60));
    // A fix 5 km away one second later is noise.
    expect(
        r.add(NavFix(lat: 52.56, lon: 13.36, time: t0.add(const Duration(seconds: 61)), accuracy: 6)),
        isFalse);
    // A poor fix is ignored.
    expect(
        r.add(NavFix(lat: 52.5201, lon: 13.3625, time: t0.add(const Duration(seconds: 62)), accuracy: 80)),
        isFalse);
    expect(r.meters, before);
    expect(r.top, 14);
    expect(r.worth, isTrue);
    final back = TripRecorder.fromJson(r.toJson())!;
    expect(back.points.length, r.points.length);
    expect(back.meters, r.meters);
  });

  test('line storage and simplifying', () {
    final pts = [
      for (var i = 0; i < 100; i++) [48.8566 + i * 0.0001, 2.3522 + (i.isEven ? 0 : 0.00001)],
    ];
    final s = Journal.simplify(pts, 8);
    expect(s.length, 2);
    final back = Journal.unpack(Journal.pack(pts));
    expect(back.length, pts.length);
    expect(back[57][0], closeTo(pts[57][0], 1e-5));
    expect(back[57][1], closeTo(pts[57][1], 1e-5));
  });

  test('samples cover the length', () {
    final pts = [for (var i = 0; i <= 100; i++) [52.52, 13.0 + i * 0.01]];
    final s = Journal.samples(pts);
    final sum = s.fold(0.0, (a, x) => a + x.$3);
    expect(sum, closeTo(67800, 800));
    expect(s.length, lessThanOrEqualTo(30));
  });

  test('place from a reverse answer', () {
    expect(
        Journal.readPlace({
          'address': {'city': 'Berlin', 'country_code': 'de', 'country': 'Deutschland'}
        }),
        'DE|Berlin');
    expect(Journal.readPlace({'address': {'village': 'X', 'country_code': 'fr'}}), 'FR|X');
    expect(Journal.readPlace({'error': 'Unable to geocode'}), '');
  });

  test('trip survives json', () {
    final t = trip(DateTime(2026, 3, 2, 23), 120, c: {'DE': 120000})..from = 'Berlin';
    final b = Trip.fromJson(t.toJson());
    expect(b.meters, 120000);
    expect(b.from, 'Berlin');
    expect(b.countries['DE'], 120000);
    expect(b.mode, TravelMode.car);
  });

  test('periods, bars and badges', () {
    final now = DateTime(2026, 12, 20);
    final all = [
      trip(DateTime(2025, 6, 1), 400, c: {'FR': 300000, 'ES': 100000}),
      trip(DateTime(2026, 2, 1), 50),
      trip(DateTime(2026, 8, 1, 23), 80, c: {'DE': 80000}),
      trip(DateTime(2026, 12, 3), 20),
      trip(DateTime(2026, 12, 18), 10, mode: TravelMode.bike),
    ];
    expect(Sums(JournalStats.within(all, Span.month, now)).meters, 30000);
    expect(Sums(JournalStats.within(all, Span.half, now)).meters, 110000);
    expect(Sums(JournalStats.within(all, Span.year, now)).meters, 160000);
    expect(Sums(JournalStats.within(all, Span.all, now)).meters, 560000);
    expect(JournalStats.within(all, Span.all, now, mode: TravelMode.bike).length, 1);
    final months = 'a b c d e f g h i j k l'.split(' ');
    final year = JournalStats.bars(JournalStats.within(all, Span.year, now), Span.year, now, months);
    expect(year.length, 12);
    expect(year[1].meters, 50000);
    expect(year[11].meters, 30000);
    final ever = JournalStats.bars(all, Span.all, now, months);
    expect(ever.map((b) => b.label), ['2025', '2026']);
    expect(JournalStats.bars(all, Span.month, now, months).length, 31);
    final s = Sums(all);
    expect(s.countries.first.key, 'FR');
    expect(s.longest!.meters, 400000);
    final b = {for (final x in JournalStats.badges(all)) x.id: x};
    expect(b['km100']!.done, isTrue);
    expect(b['km1000']!.done, isFalse);
    expect(b['long300']!.done, isTrue);
    expect(b['lands2']!.done, isTrue);
    expect(b['night']!.have, 1);
    expect(JournalStats.flag('DE'), '🇩🇪');
  });
}
