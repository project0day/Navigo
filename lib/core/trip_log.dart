/// What was driven, ridden and walked, month by month.
library;

import 'app_state.dart' show TravelMode;

class TripRec {
  const TripRec(this.at, this.meters, this.seconds, this.mode, [this.to = '']);
  final DateTime at;
  final double meters, seconds;
  final TravelMode mode;
  final String to;

  Map<String, Object> toJson() => {
        't': at.millisecondsSinceEpoch,
        'm': meters.round(),
        's': seconds.round(),
        'k': mode.name,
        'to': to,
      };

  factory TripRec.fromJson(Map<String, dynamic> j) => TripRec(
        DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt()),
        (j['m'] as num).toDouble(),
        (j['s'] as num).toDouble(),
        TravelMode.values.byName(j['k'] as String),
        j['to'] as String? ?? '',
      );
}

class TripMonth {
  TripMonth(this.year, this.month);
  final int year, month;
  final List<TripRec> trips = [];

  double _sum(double Function(TripRec) f, TravelMode? m) => trips
      .where((t) => m == null || t.mode == m)
      .fold(0, (a, t) => a + f(t));
  double meters([TravelMode? m]) => _sum((t) => t.meters, m);
  double seconds([TravelMode? m]) => _sum((t) => t.seconds, m);

  /// The last [count] months, the current one at the end.
  static List<TripMonth> last(List<TripRec> all, DateTime now,
      {int count = 6}) {
    final out = [
      for (var i = count - 1; i >= 0; i--)
        () {
          final d = DateTime(now.year, now.month - i);
          return TripMonth(d.year, d.month);
        }(),
    ];
    for (final t in all) {
      for (final m in out) {
        if (m.year == t.at.year && m.month == t.at.month) m.trips.add(t);
      }
    }
    return out;
  }
}
