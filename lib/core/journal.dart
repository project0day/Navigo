/// Trips recorded during guidance, kept on this phone only.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../route/nav_session.dart' show NavFix;
import 'app_state.dart' show TravelMode;
import 'dlog.dart';
import 'geo_math.dart';
import 'strings.dart';
import 'trip_log.dart';

class Trip {
  Trip({
    required this.id,
    required this.start,
    required this.end,
    required this.meters,
    required this.seconds,
    required this.moving,
    required this.top,
    required this.mode,
    this.from = '',
    this.to = '',
    this.ends,
    Map<String, double>? countries,
    Map<String, double>? cities,
    this.placed = false,
    this.track = false,
  })  : countries = countries ?? {},
        cities = cities ?? {};

  final String id;
  final DateTime start, end;

  /// Metres, seconds on the way, seconds in motion, top speed in m/s.
  final double meters, seconds, moving, top;
  final TravelMode mode;
  String from;
  final String to;

  /// First and last point: lat, lon, lat, lon.
  final List<double>? ends;

  /// Metres by country code and by "CC|town".
  final Map<String, double> countries, cities;
  bool placed;
  final bool track;

  double get avg => moving > 0 ? meters / moving : 0;

  Map<String, Object?> toJson() => {
        'id': id,
        'a': start.millisecondsSinceEpoch,
        'b': end.millisecondsSinceEpoch,
        'm': meters.round(),
        's': seconds.round(),
        'mv': moving.round(),
        'top': (top * 10).round() / 10,
        'k': mode.name,
        if (from.isNotEmpty) 'f': from,
        if (to.isNotEmpty) 't': to,
        if (ends != null) 'e': [for (final v in ends!) (v * 1e5).round() / 1e5],
        if (countries.isNotEmpty)
          'c': countries.map((k, v) => MapEntry(k, v.round())),
        if (cities.isNotEmpty) 'g': cities.map((k, v) => MapEntry(k, v.round())),
        if (placed) 'p': 1,
        if (track) 'tr': 1,
      };

  factory Trip.fromJson(Map<String, dynamic> j) {
    Map<String, double> nums(Object? o) => {
          if (o is Map)
            for (final e in o.entries) '${e.key}': (e.value as num).toDouble(),
        };
    return Trip(
      id: j['id'] as String,
      start: DateTime.fromMillisecondsSinceEpoch((j['a'] as num).toInt()),
      end: DateTime.fromMillisecondsSinceEpoch((j['b'] as num).toInt()),
      meters: (j['m'] as num).toDouble(),
      seconds: (j['s'] as num).toDouble(),
      moving: (j['mv'] as num? ?? j['s'] as num).toDouble(),
      top: (j['top'] as num? ?? 0).toDouble(),
      mode: TravelMode.values.asNameMap()[j['k']] ?? TravelMode.car,
      from: j['f'] as String? ?? '',
      to: j['t'] as String? ?? '',
      ends: (j['e'] as List?)?.map((v) => (v as num).toDouble()).toList(),
      countries: nums(j['c']),
      cities: nums(j['g']),
      placed: j['p'] == 1,
      track: j['tr'] == 1,
    );
  }
}

/// Collects the fixes of one guided trip.
class TripRecorder {
  TripRecorder(this.mode, {this.to = '', DateTime? at})
      : start = at ?? DateTime.now();

  final TravelMode mode;
  final String to;
  DateTime start;
  final List<List<double>> points = [];
  double meters = 0, moving = 0, top = 0;
  DateTime? _lastAt;
  DateTime last = DateTime.now();

  double get _maxSpeed => switch (mode) {
        TravelMode.car => 75,
        TravelMode.bike => 25,
        _ => 8,
      };

  /// Takes a fix; returns whether it was kept.
  bool add(NavFix f) {
    if (f.accuracy > 40) return false;
    final t = f.time;
    if (points.isEmpty) {
      if (t.isBefore(start) || t.difference(start).inMinutes > 2) start = t;
      points.add([f.lat, f.lon]);
      _lastAt = t;
      last = t;
      return true;
    }
    final p = points.last;
    final d = distanceM(p[0], p[1], f.lat, f.lon);
    final dt = t.difference(_lastAt!).inMilliseconds / 1000;
    if (d < math.max(12, f.accuracy * 0.6)) return false;
    if (dt <= 0) return false;
    final v = d / dt;
    // A jump no wheel could make is a bad fix.
    if (v > _maxSpeed && dt < 60) return false;
    meters += d;
    if (dt < 45) moving += dt;
    if (f.speed > 0 && f.speed < _maxSpeed && f.accuracy < 25) {
      top = math.max(top, f.speed);
    }
    points.add([f.lat, f.lon]);
    _lastAt = t;
    last = t;
    return true;
  }

  bool get worth => meters >= 300 && last.difference(start).inSeconds >= 60;

  Trip toTrip({required bool track}) => Trip(
        id: '${start.millisecondsSinceEpoch}',
        start: start,
        end: last,
        meters: meters,
        seconds: last.difference(start).inMilliseconds / 1000,
        moving: moving,
        top: top,
        mode: mode,
        to: to,
        ends: points.isEmpty
            ? null
            : [points.first[0], points.first[1], points.last[0], points.last[1]],
        track: track,
      );

  Map<String, Object?> toJson() => {
        'k': mode.name,
        't': to,
        'a': start.millisecondsSinceEpoch,
        'l': last.millisecondsSinceEpoch,
        'm': meters,
        'mv': moving,
        'top': top,
        'p': Journal.pack(points),
      };

  static TripRecorder? fromJson(Map<String, dynamic> j) {
    try {
      final r = TripRecorder(
        TravelMode.values.asNameMap()[j['k']] ?? TravelMode.car,
        to: j['t'] as String? ?? '',
        at: DateTime.fromMillisecondsSinceEpoch((j['a'] as num).toInt()),
      );
      r.meters = (j['m'] as num).toDouble();
      r.moving = (j['mv'] as num).toDouble();
      r.top = (j['top'] as num).toDouble();
      r.last = DateTime.fromMillisecondsSinceEpoch((j['l'] as num).toInt());
      r.points.addAll(Journal.unpack(j['p'] as List));
      return r;
    } catch (_) {
      return null;
    }
  }
}

class Journal extends ChangeNotifier {
  Journal._();
  static final Journal I = Journal._();

  final List<Trip> trips = [];

  /// Country names by code, in the language they were asked in.
  final Map<String, String> names = {};

  /// Places already looked up, by a cell of about five kilometres.
  final Map<String, String> _cells = {};

  bool on = true;
  bool loaded = false;

  /// A line to tell once, like a first visit to a country.
  final ValueNotifier<String?> news = ValueNotifier(null);

  TripRecorder? _rec;
  DateTime _savedLive = DateTime(0);
  Directory? _dir;
  Future<void>? _loading;
  bool _placing = false;

  TripRecorder? get recording => _rec;

  Future<Directory> _folder() async {
    final d = _dir ??= Directory(
        '${(await getApplicationSupportDirectory()).path}/journal');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  /// Reads the trips, taking over the older month log once.
  Future<void> load({List<TripRec> old = const [], bool recordOn = true}) =>
      _loading ??= _load(old, recordOn);

  Future<void> _load(List<TripRec> old, bool recordOn) async {
    on = recordOn;
    try {
      final d = await _folder();
      final f = File('${d.path}/index.json');
      if (f.existsSync()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        trips.addAll((j['trips'] as List)
            .whereType<Map<String, dynamic>>()
            .map(Trip.fromJson));
        (j['names'] as Map?)?.forEach((k, v) => names['$k'] = '$v');
        (j['cells'] as Map?)?.forEach((k, v) => _cells['$k'] = '$v');
      } else if (old.isNotEmpty) {
        for (final r in old) {
          trips.add(Trip(
            id: '${r.at.millisecondsSinceEpoch}',
            start: r.at.subtract(Duration(seconds: r.seconds.round())),
            end: r.at,
            meters: r.meters,
            seconds: r.seconds,
            moving: r.seconds,
            top: 0,
            mode: r.mode,
            to: r.to,
            placed: true,
          ));
        }
        await _save();
      }
      trips.sort((a, b) => a.start.compareTo(b.start));
      final live = File('${d.path}/live.json');
      if (live.existsSync()) {
        final r = TripRecorder.fromJson(
            jsonDecode(await live.readAsString()) as Map<String, dynamic>);
        live.deleteSync();
        if (r != null) await _keep(r);
      }
    } catch (e) {
      DLog.w('trips', 'load $e');
    }
    loaded = true;
    notifyListeners();
    unawaited(_placeAll());
  }

  Future<void> setOn(bool v) async {
    on = v;
    if (!v) _rec = null;
    notifyListeners();
  }

  void begin(TravelMode mode, String to) {
    if (!on || mode == TravelMode.transit) return;
    _rec = TripRecorder(mode, to: to);
  }

  void add(NavFix f) {
    final r = _rec;
    if (r == null || !r.add(f)) return;
    if (f.time.difference(_savedLive).inSeconds >= 60) {
      _savedLive = f.time;
      unawaited(_saveLive(r));
    }
  }

  /// Closes the trip under way, if any.
  Future<Trip?> finish() async {
    final r = _rec;
    _rec = null;
    if (r == null) return null;
    try {
      final d = await _folder();
      final live = File('${d.path}/live.json');
      if (live.existsSync()) live.deleteSync();
    } catch (_) {}
    final t = await _keep(r);
    unawaited(_placeAll());
    return t;
  }

  Future<Trip?> _keep(TripRecorder r) async {
    if (!r.worth) return null;
    final d = await _folder();
    final line = simplify(r.points, 8);
    var track = false;
    try {
      await File('${d.path}/t_${r.start.millisecondsSinceEpoch}.json')
          .writeAsString(jsonEncode(pack(line)));
      track = true;
    } catch (_) {}
    final t = r.toTrip(track: track);
    trips.removeWhere((x) => x.id == t.id);
    trips.add(t);
    await _save();
    DLog.w('trips', 'kept ${t.meters.round()}m ${line.length} pts');
    notifyListeners();
    return t;
  }

  Future<void> _saveLive(TripRecorder r) async {
    try {
      final d = await _folder();
      await File('${d.path}/live.json').writeAsString(jsonEncode(r.toJson()));
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final d = await _folder();
      final tmp = File('${d.path}/index.tmp');
      await tmp.writeAsString(jsonEncode({
        'v': 1,
        'trips': [for (final t in trips) t.toJson()],
        'names': names,
        'cells': _cells,
      }));
      await tmp.rename('${d.path}/index.json');
    } catch (e) {
      DLog.w('trips', 'save $e');
    }
  }

  final Map<String, List<List<double>>> _lines = {};

  /// The way of a trip, empty when it was not kept.
  Future<List<List<double>>> line(Trip t) async {
    if (!t.track) return const [];
    if (_lines[t.id] case final l?) return l;
    try {
      final d = await _folder();
      final l = unpack(
          jsonDecode(await File('${d.path}/t_${t.id}.json').readAsString())
              as List);
      if (_lines.length > 400) _lines.clear();
      return _lines[t.id] = l;
    } catch (_) {
      return const [];
    }
  }

  Future<void> remove(Trip t) async {
    trips.remove(t);
    _lines.remove(t.id);
    try {
      final d = await _folder();
      final f = File('${d.path}/t_${t.id}.json');
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
    await _save();
    notifyListeners();
  }

  Future<void> clear() async {
    trips.clear();
    _lines.clear();
    _rec = null;
    try {
      final d = await _folder();
      if (d.existsSync()) d.deleteSync(recursive: true);
    } catch (_) {}
    await _save();
    notifyListeners();
  }

  /// Every trip with its way, for a copy in a file.
  Future<Map<String, Object?>> dump() async {
    await (_loading ?? Future<void>.value());
    return {
      'trips': [for (final t in trips) t.toJson()],
      'names': names,
      'lines': {
        for (final t in trips)
          if (t.track) t.id: pack(await line(t)),
      },
    };
  }

  /// Adds the trips of a copy that are not here yet; returns how many.
  Future<int> take(Map<dynamic, dynamic> j) async {
    await (_loading ?? Future<void>.value());
    final have = {for (final t in trips) t.id};
    final lines = j['lines'] is Map ? j['lines'] as Map : const {};
    (j['names'] as Map?)?.forEach((k, v) => names.putIfAbsent('$k', () => '$v'));
    var n = 0;
    final d = await _folder();
    for (final r in (j['trips'] as List? ?? const [])) {
      if (r is! Map<String, dynamic>) continue;
      final Trip t;
      try {
        t = Trip.fromJson(r);
      } catch (_) {
        continue;
      }
      if (!have.add(t.id)) continue;
      if (t.track && lines[t.id] is List) {
        await File('${d.path}/t_${t.id}.json').writeAsString(jsonEncode(lines[t.id]));
      }
      trips.add(t);
      n++;
    }
    if (n > 0) {
      trips.sort((a, b) => a.start.compareTo(b.start));
      await _save();
      notifyListeners();
    }
    return n;
  }

  // ── Countries and towns ───────────────────────────────────────────────

  Future<void> _placeAll() async {
    if (_placing) return;
    _placing = true;
    try {
      for (final t in [...trips.where((t) => !t.placed && t.track)]) {
        if (!await _place(t)) break;
      }
    } finally {
      _placing = false;
    }
  }

  /// Looks up where a trip went; false when the net is away.
  Future<bool> _place(Trip t) async {
    final pts = await line(t);
    if (pts.length < 2) {
      t.placed = true;
      return true;
    }
    final seenC = {for (final x in trips) if (x != t) ...x.countries.keys};
    final seenG = {for (final x in trips) if (x != t) ...x.cities.keys};
    final c = <String, double>{}, g = <String, double>{};
    for (final s in samples(pts)) {
      final got = await _where(s.$1, s.$2);
      if (got == null) return false;
      if (got.isEmpty) continue;
      final p = got.split('|');
      c[p[0]] = (c[p[0]] ?? 0) + s.$3;
      if (p.length > 1 && p[1].isNotEmpty) {
        final k = '${p[0]}|${p[1]}';
        g[k] = (g[k] ?? 0) + s.$3;
      }
    }
    // Shares of the measured length, not of the simplified line.
    final sum = c.values.fold(0.0, (a, b) => a + b);
    final k = sum > 0 ? t.meters / sum : 1.0;
    t.countries
      ..clear()
      ..addAll(c.map((a, b) => MapEntry(a, b * k)));
    t.cities
      ..clear()
      ..addAll(g.map((a, b) => MapEntry(a, b * k)));
    if (t.from.isEmpty) {
      final first = await _where(pts.first[0], pts.first[1]);
      final town = first?.split('|').elementAtOrNull(1) ?? '';
      if (town.isNotEmpty) t.from = town;
    }
    t.placed = true;
    await _save();
    final newC = [for (final x in c.keys) if (!seenC.contains(x)) x];
    final newG = [for (final x in g.keys) if (!seenG.contains(x)) x];
    if (seenC.isNotEmpty && newC.isNotEmpty) {
      news.value = 'country|${newC.first}';
    } else if (seenG.isNotEmpty && newG.isNotEmpty) {
      news.value = 'town|${newG.first}';
    }
    notifyListeners();
    return true;
  }

  static const _ua = {'User-Agent': 'nav/1.0'};
  DateTime _asked = DateTime(0);

  /// "CC|town" for a point, "" for the sea, null when not reached.
  Future<String?> _where(double lat, double lon) async {
    final cell = '${(lat * 20).round()},${(lon * 20).round()}';
    if (_cells[cell] case final v?) return v;
    final wait = 1100 - DateTime.now().difference(_asked).inMilliseconds;
    if (wait > 0) await Future<void>.delayed(Duration(milliseconds: wait));
    _asked = DateTime.now();
    final lang = S.current.languageCode;
    try {
      final r = await http.get(
        Uri.https('nominatim.openstreetmap.org', 'reverse', {
          'lat': lat.toStringAsFixed(4),
          'lon': lon.toStringAsFixed(4),
          'format': 'jsonv2',
          'zoom': '10',
          'addressdetails': '1',
          'accept-language': lang,
        }),
        headers: _ua,
      ).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final v = readPlace(j);
      if (j is Map && j['address'] is Map) {
        final a = j['address'] as Map;
        final cc = '${a['country_code'] ?? ''}'.toUpperCase();
        if (cc.isNotEmpty && a['country'] is String) {
          names.putIfAbsent(cc, () => a['country'] as String);
        }
      }
      _cells[cell] = v;
      return v;
    } catch (_) {
      return null;
    }
  }

  static String readPlace(Object? j) {
    if (j is! Map || j['address'] is! Map) return '';
    final a = j['address'] as Map;
    final cc = '${a['country_code'] ?? ''}'.toUpperCase();
    if (cc.isEmpty) return '';
    final town = [
      a['city'],
      a['town'],
      a['village'],
      a['municipality'],
      a['county'],
    ].whereType<String>().firstOrNull ??
        '';
    return '$cc|${town.replaceAll('|', ' ')}';
  }

  /// Points along the way, each with the metres it stands for.
  static List<(double, double, double)> samples(List<List<double>> pts,
      {int most = 30}) {
    final cum = <double>[0];
    for (var i = 1; i < pts.length; i++) {
      cum.add(cum.last +
          distanceM(pts[i - 1][0], pts[i - 1][1], pts[i][0], pts[i][1]));
    }
    final total = cum.last;
    if (total <= 0) return [(pts.first[0], pts.first[1], 0)];
    final step = math.max(4000.0, total / most);
    final n = math.max(1, (total / step).round());
    final each = total / n;
    final out = <(double, double, double)>[];
    var j = 0;
    for (var i = 0; i < n; i++) {
      final at = each * (i + 0.5);
      while (j < cum.length - 2 && cum[j + 1] < at) {
        j++;
      }
      final seg = cum[j + 1] - cum[j];
      final f = seg <= 0 ? 0.0 : (at - cum[j]) / seg;
      out.add((
        pts[j][0] + (pts[j + 1][0] - pts[j][0]) * f,
        pts[j][1] + (pts[j + 1][1] - pts[j][1]) * f,
        each,
      ));
    }
    return out;
  }

  // ── Line storage ──────────────────────────────────────────────────────

  static List<int> pack(List<List<double>> pts) {
    final out = <int>[];
    var a = 0, b = 0;
    for (final p in pts) {
      final x = (p[0] * 1e5).round(), y = (p[1] * 1e5).round();
      out
        ..add(x - a)
        ..add(y - b);
      a = x;
      b = y;
    }
    return out;
  }

  static List<List<double>> unpack(List<dynamic> v) {
    final out = <List<double>>[];
    var a = 0, b = 0;
    for (var i = 0; i + 1 < v.length; i += 2) {
      a += (v[i] as num).toInt();
      b += (v[i + 1] as num).toInt();
      out.add([a / 1e5, b / 1e5]);
    }
    return out;
  }

  /// Drops points that lie within [tol] metres of the line.
  static List<List<double>> simplify(List<List<double>> pts, double tol) {
    if (pts.length < 3) return [...pts];
    final lat0 = pts.first[0] * math.pi / 180;
    final kx = 111320 * math.cos(lat0), ky = 110540.0;
    final keep = List<bool>.filled(pts.length, false)
      ..[0] = true
      ..[pts.length - 1] = true;
    final stack = <(int, int)>[(0, pts.length - 1)];
    while (stack.isNotEmpty) {
      final (s, e) = stack.removeLast();
      final ax = pts[s][1] * kx, ay = pts[s][0] * ky;
      final bx = pts[e][1] * kx, by = pts[e][0] * ky;
      final dx = bx - ax, dy = by - ay;
      final len2 = dx * dx + dy * dy;
      var best = -1.0;
      var at = -1;
      for (var i = s + 1; i < e; i++) {
        final px = pts[i][1] * kx, py = pts[i][0] * ky;
        double d;
        if (len2 == 0) {
          d = math.sqrt((px - ax) * (px - ax) + (py - ay) * (py - ay));
        } else {
          final u = (((px - ax) * dx + (py - ay) * dy) / len2).clamp(0.0, 1.0);
          final qx = ax + u * dx, qy = ay + u * dy;
          d = math.sqrt((px - qx) * (px - qx) + (py - qy) * (py - qy));
        }
        if (d > best) {
          best = d;
          at = i;
        }
      }
      if (best > tol && at > 0) {
        keep[at] = true;
        stack
          ..add((s, at))
          ..add((at, e));
      }
    }
    return [for (var i = 0; i < pts.length; i++) if (keep[i]) pts[i]];
  }
}
