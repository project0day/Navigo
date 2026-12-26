/// The OSM `opening_hours` syntax: weekdays, months, dates, public holidays,
/// several spans a day, spans past midnight and additional rules after a
/// comma. What it cannot read for sure makes [OpeningHours.parse] fail, so
/// that no wrong schedule is ever shown.
library;

typedef Span = (int, int);

class OpeningHours {
  OpeningHours._(this._rules, this._holiday, this.now);

  final List<_Rule> _rules;
  final bool Function(DateTime day)? _holiday;
  final DateTime now;

  static OpeningHours? parse(String? raw, {DateTime? now, String? country}) {
    final src = raw?.split('||').first.trim() ?? '';
    if (src.isEmpty) return null;
    final rules = <_Rule>[];
    try {
      for (final part in src.split(';')) {
        if (part.trim().isNotEmpty) rules.addAll(_Reader(part).rules());
      }
    } on FormatException {
      return null;
    }
    if (!rules.any((r) => r.times.isNotEmpty && !r.off)) return null;
    return OpeningHours._(
        rules, country == 'fr' ? _frenchHoliday : null, now ?? DateTime.now());
  }

  static DateTime _day(DateTime d, int plus) =>
      DateTime(d.year, d.month, d.day + plus);

  bool isHoliday(DateTime day) => _holiday?.call(day) ?? false;

  /// Whether the schedule says anything about public holidays.
  late final bool knowsHolidays = _rules.any((r) => r.holiday);

  /// Spans of a date in minutes from its midnight; an end above 1440 runs
  /// into the next day.
  List<Span> spansOn(DateTime day) {
    var out = <Span>[];
    for (final r in _rules) {
      if (!r.covers(day, isHoliday(day))) continue;
      if (!r.adds) out = r.off && r.times.isNotEmpty ? out : [];
      if (!r.off) {
        out.addAll(r.times);
      } else if (r.times.isEmpty) {
        out = [];
      } else {
        for (final (a, b) in r.times) {
          out = [
            for (final (x, y) in out) ...[
              if (x < a) (x, y < a ? y : a),
              if (y > b) (x > b ? x : b, y),
            ],
          ];
        }
      }
    }
    out.sort((x, y) => x.$1.compareTo(y.$1));
    final joined = <Span>[];
    for (final s in out) {
      if (joined.isNotEmpty && s.$1 <= joined.last.$2) {
        final l = joined.removeLast();
        joined.add((l.$1, s.$2 > l.$2 ? s.$2 : l.$2));
      } else {
        joined.add(s);
      }
    }
    return joined;
  }

  /// The date of a weekday (0 = Monday) within the next seven days.
  DateTime dateOf(int weekday) => _day(now, (weekday - now.weekday + 8) % 7);

  /// The coming seven days by weekday.
  late final List<List<Span>> week = [
    for (var d = 0; d < 7; d++) spansOn(dateOf(d)),
  ];

  bool get allDay =>
      week.every((d) => d.length == 1 && d[0].$1 == 0 && d[0].$2 >= 1440);

  /// Whether it is open at [t] and when that changes, up to a year ahead.
  ({bool open, DateTime? change}) at(DateTime t) {
    DateTime? end;
    for (var k = -1; k < 370; k++) {
      final day = _day(t, k);
      for (final (a, b) in spansOn(day)) {
        final from = DateTime(day.year, day.month, day.day, 0, a);
        final to = DateTime(day.year, day.month, day.day, 0, b);
        if (end != null) {
          if (from.isAfter(end)) return (open: true, change: end);
          if (to.isAfter(end)) end = to;
        } else if (!to.isAfter(t)) {
          continue;
        } else if (from.isAfter(t)) {
          return (open: false, change: from);
        } else {
          end = to;
        }
      }
      if (end != null && _day(day, 1).isAfter(end)) {
        return (open: true, change: end);
      }
      if (end != null && k > 7) return (open: true, change: null);
    }
    return (open: end != null, change: null);
  }

  /// Closed at [t] between two spans of the same day.
  bool pauseAt(DateTime t) {
    final m = t.hour * 60 + t.minute;
    final s = spansOn(t);
    return s.any((x) => x.$2 <= m) && s.any((x) => x.$1 > m);
  }

  static String hhmm(int m) {
    final v = m % 1440;
    return '${(v ~/ 60).toString().padLeft(2, '0')}:'
        '${(v % 60).toString().padLeft(2, '0')}';
  }

  static String clock(DateTime t) => hhmm(t.hour * 60 + t.minute);

  static bool _frenchHoliday(DateTime d) {
    const fixed = {101, 501, 508, 714, 815, 1101, 1111, 1225};
    if (fixed.contains(d.month * 100 + d.day)) return true;
    final e = easter(d.year);
    return [1, 39, 50].any((n) {
      final x = DateTime(e.year, e.month, e.day + n);
      return x.month == d.month && x.day == d.day;
    });
  }

  static DateTime easter(int y) {
    final a = y % 19, b = y ~/ 100, c = y % 100;
    final h = (19 * a + b - b ~/ 4 - (b - (b + 8) ~/ 25 + 1) ~/ 3 + 15) % 30;
    final l = (32 + 2 * (b % 4) + 2 * (c ~/ 4) - h - c % 4) % 7;
    final m = (a + 11 * h + 22 * l) ~/ 451;
    final n = h + l - 7 * m + 114;
    return DateTime(y, n ~/ 31, n % 31 + 1);
  }
}

class _Rule {
  _Rule(this.adds);

  /// Comes after a comma: joins the rules before it instead of replacing.
  final bool adds;

  /// Month-day ranges as month * 100 + day.
  final List<(int, int)> dates = [];
  final Set<int> years = {};

  /// Weekday and, for "the first Monday", its number in the month.
  final List<(int, int?)> days = [];
  bool holiday = false, school = false;
  final List<Span> times = [];
  bool off = false;

  bool covers(DateTime d, bool isHoliday) {
    if (years.isNotEmpty && !years.contains(d.year)) return false;
    final md = d.month * 100 + d.day;
    if (dates.isNotEmpty &&
        !dates.any((r) => r.$1 <= r.$2
            ? md >= r.$1 && md <= r.$2
            : md >= r.$1 || md <= r.$2)) {
      return false;
    }
    if (holiday && isHoliday) return true;
    if (days.isEmpty) return !holiday && !school;
    return days.any((x) {
      if (x.$1 != d.weekday - 1) return false;
      final n = x.$2;
      if (n == null) return true;
      if (n > 0) return (d.day - 1) ~/ 7 + 1 == n;
      final last = DateTime(d.year, d.month + 1, 0).day;
      return (last - d.day) ~/ 7 + 1 == -n;
    });
  }
}

class _Reader {
  _Reader(String text)
      : _s = text.trim().toLowerCase().replaceAll(RegExp('[–—]'), '-');

  String _s;

  static const _week = ['mo', 'tu', 'we', 'th', 'fr', 'sa', 'su'];
  static const _months = [
    'jan', 'feb', 'mar', 'apr', 'may', 'jun',
    'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
  ];
  static final _time = RegExp(
      r'^(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})\+?(?!\d)');
  static final _dayRe = RegExp(
      r'^(mo|tu|we|th|fr|sa|su)(?:\s*-\s*(mo|tu|we|th|fr|sa|su))?(?![a-z])'
      r'(?:\[(-?\d(?:\s*,\s*-?\d)*)\])?');
  static final _monthRe = RegExp(
      '^(${_months.join('|')})(?:\\s+(\\d{1,2})(?![\\d:]))?'
      '(?:\\s*-\\s*(?:(${_months.join('|')})(?:\\s+(\\d{1,2})(?![\\d:]))?'
      '|(\\d{1,2})(?![\\d:])))?(?![a-z])');

  Match? _take(Pattern p) {
    final m = p.matchAsPrefix(_s);
    if (m != null) _s = _s.substring(m.end).trimLeft();
    return m;
  }

  List<_Rule> rules() {
    final out = [_Rule(false)];
    var said = false;
    // A selector after the times opens a new rule.
    _Rule pick() {
      if (said) {
        out.add(_Rule(true));
        said = false;
      }
      return out.last;
    }

    while (_s.isNotEmpty) {
      if (_take(',') != null || _take(RegExp(':(?!\\d)')) != null) continue;
      if (_take(RegExp('24/7')) != null) {
        pick().times.add((0, 1440));
        said = true;
        continue;
      }
      final t = _take(_time);
      if (t != null) {
        final n = [for (var i = 1; i < 5; i++) int.parse(t[i]!)];
        final a = n[0] * 60 + n[1];
        var b = n[2] * 60 + n[3];
        if (b <= a) b += 1440;
        if (n[1] > 59 || n[3] > 59 || a > 1440 || b > 2880) _fail();
        out.last.times.add((a, b));
        said = true;
        continue;
      }
      if (_take(RegExp('(off|closed)(?![a-z])')) != null) {
        out.last.off = true;
        said = true;
        continue;
      }
      if (_take(RegExp('open(?![a-z])')) != null) {
        said = true;
        continue;
      }
      if (_take(RegExp('"[^"]*"')) != null) {
        // A comment without times leaves the hours unknown.
        if (!said) _fail();
        continue;
      }
      if (_take(RegExp('ph(?![a-z])')) != null) {
        pick().holiday = true;
        continue;
      }
      if (_take(RegExp('sh(?![a-z])')) != null) {
        pick().school = true;
        continue;
      }
      final y = _take(RegExp(r'(20\d\d)(?:\s*-\s*(20\d\d))?(?![\d:])'));
      if (y != null) {
        final a = int.parse(y[1]!), b = int.parse(y[2] ?? y[1]!);
        pick().years.addAll([for (var i = a; i <= b; i++) i]);
        continue;
      }
      final d = _take(_dayRe);
      if (d != null) {
        final a = _week.indexOf(d[1]!);
        final b = d[2] == null ? a : _week.indexOf(d[2]!);
        final nth = d[3]?.split(',').map((n) => int.parse(n.trim()));
        final r = pick();
        for (var i = a;; i = (i + 1) % 7) {
          if (nth == null) {
            r.days.add((i, null));
          } else {
            r.days.addAll([for (final n in nth) (i, n)]);
          }
          if (i == b) break;
        }
        continue;
      }
      final m = _take(_monthRe);
      if (m != null) {
        final a = _months.indexOf(m[1]!) + 1;
        final from = int.tryParse(m[2] ?? '');
        final b = m[3] == null ? a : _months.indexOf(m[3]!) + 1;
        final to = int.tryParse(m[4] ?? m[5] ?? '');
        pick().dates.add((
          a * 100 + (from ?? 1),
          b * 100 + (to ?? (from != null && m[3] == null ? from : 31)),
        ));
        continue;
      }
      _fail();
    }
    // Days without times would mean "around the clock": more likely a slip.
    if (out.any((r) => r.times.isEmpty && !r.off)) _fail();
    return out;
  }

  Never _fail() => throw FormatException('opening hours', _s);
}
