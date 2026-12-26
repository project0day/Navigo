/// A practical subset of the OSM `opening_hours` syntax: weekday rules with
/// ranges and lists, several time spans per day, spans past midnight, `off`
/// and `24/7`. Anything else (months, holidays, sunrise) makes [parse] fail
/// so the raw text is shown instead of a wrong schedule.
library;

class OpeningHours {
  OpeningHours._(this.week);

  /// Per weekday (0 = Monday), spans in minutes from that day's midnight;
  /// an end above 1440 runs into the next day.
  final List<List<(int, int)>> week;

  static const _days = ['mo', 'tu', 'we', 'th', 'fr', 'sa', 'su'];

  static OpeningHours? parse(String? raw) {
    if (raw == null) return null;
    final src = raw.trim();
    if (src.isEmpty) return null;
    if (src == '24/7') {
      return OpeningHours._(List.generate(7, (_) => [(0, 1440)]));
    }
    final week = List.generate(7, (_) => <(int, int)>[]);
    var any = false;
    for (final rule in src.split(';')) {
      final r = rule.trim().toLowerCase();
      if (r.isEmpty) continue;
      if (r.startsWith('ph')) continue;
      final m = RegExp(r'^([a-z,\- ]+?)\s+(.+)$').firstMatch(r);
      final List<int> days;
      final String times;
      if (m != null && _isDaySpec(m.group(1)!)) {
        days = _daysOf(m.group(1)!);
        times = m.group(2)!.trim();
      } else if (RegExp(r'^\d').hasMatch(r)) {
        days = List.generate(7, (i) => i);
        times = r;
      } else {
        return null;
      }
      if (days.isEmpty) return null;
      if (times == 'off' || times == 'closed') {
        for (final d in days) {
          week[d] = [];
        }
        any = true;
        continue;
      }
      final spans = <(int, int)>[];
      for (final part in times.split(',')) {
        final t = RegExp(r'^(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})\+?$')
            .firstMatch(part.trim());
        if (t == null) return null;
        final a = int.parse(t.group(1)!) * 60 + int.parse(t.group(2)!);
        var b = int.parse(t.group(3)!) * 60 + int.parse(t.group(4)!);
        if (b <= a) b += 1440;
        spans.add((a, b));
      }
      for (final d in days) {
        week[d] = List.of(spans);
      }
      any = true;
    }
    return any ? OpeningHours._(week) : null;
  }

  static bool _isDaySpec(String s) => s
      .split(RegExp(r'[,\-]'))
      .every((p) => _days.contains(p.trim()));

  static List<int> _daysOf(String spec) {
    final out = <int>{};
    for (final part in spec.split(',')) {
      final ends = part.split('-').map((e) => _days.indexOf(e.trim())).toList();
      if (ends.any((e) => e < 0)) return const [];
      if (ends.length == 1) {
        out.add(ends[0]);
      } else {
        var d = ends[0];
        while (true) {
          out.add(d);
          if (d == ends[1]) break;
          d = (d + 1) % 7;
        }
      }
    }
    return out.toList()..sort();
  }

  /// Open right now, and the minute (from today's midnight) the state flips.
  ({bool open, int? changeAt, int? changeDay}) statusAt(DateTime now) {
    final day = now.weekday - 1;
    final min = now.hour * 60 + now.minute;
    final prev = (day + 6) % 7;
    for (final (_, b) in week[prev]) {
      if (b > 1440 && min < b - 1440) {
        return (open: true, changeAt: b - 1440, changeDay: day);
      }
    }
    for (final (a, b) in week[day]) {
      if (min >= a && min < b) {
        return (open: true, changeAt: b % 1440, changeDay: b > 1440 ? (day + 1) % 7 : day);
      }
    }
    for (var k = 0; k < 7; k++) {
      final d = (day + k) % 7;
      final spans = [...week[d]]..sort((x, y) => x.$1.compareTo(y.$1));
      for (final (a, _) in spans) {
        if (k > 0 || a > min) return (open: false, changeAt: a, changeDay: d);
      }
    }
    return (open: false, changeAt: null, changeDay: null);
  }

  static String hhmm(int m) {
    final v = m % 1440;
    return '${(v ~/ 60).toString().padLeft(2, '0')}:${(v % 60).toString().padLeft(2, '0')}';
  }

  /// Human text of one weekday ("08:00–12:00, 14:00–18:00"), or null if closed.
  String? dayText(int d) => week[d].isEmpty
      ? null
      : week[d].map((s) => '${hhmm(s.$1)}–${hhmm(s.$2)}').join(', ');
}
