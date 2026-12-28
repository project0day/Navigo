/// Spoken and written guidance sentences.
library;

import '../core/strings.dart';
import '../places/place_text.dart';
import '../places/traffic.dart';
import 'maneuver_text.dart';
import 'nav_session.dart';
import 'route_service.dart';
import 'speed_cameras.dart';

/// Picks a plural form from `one|few|many`.
String _plural(num n, String forms) {
  final f = forms.split('|');
  if (f.length < 3) return n == 1 ? f.first : f.last;
  if (n is double && n != n.roundToDouble()) return f[1];
  final i = n.toInt();
  if (i % 10 == 1 && i % 100 != 11) return f[0];
  if (i % 10 >= 2 && i % 10 <= 4 && (i % 100 < 12 || i % 100 > 14)) return f[1];
  return f[2];
}

/// `5 stops`
String countOf(int n, String key) => '$n ${_plural(n, S.of(key))}';

/// `300 metres`, `1.2 kilometres`, rounded the way people say it.
String spokenDistance(double m, {bool metric = true}) {
  if (!metric) {
    final ft = m * 3.28084;
    if (ft < 1000) {
      final n = (ft / 50).round().clamp(1, 20) * 50;
      return '$n ${_plural(n, S.of('sayFeet'))}';
    }
    final mi = ((ft / 528).round() / 10).clamp(0.2, 9999.0);
    return _decimal(mi, 'sayMiles');
  }
  if (m < 950) {
    final step = m < 100 ? 10 : (m < 500 ? 50 : 100);
    final n = (m / step).round().clamp(1, 99) * step;
    return '$n ${_plural(n, S.of('sayMetres'))}';
  }
  final km = m < 3000 ? (m / 100).round() / 10 : (m / 1000).round().toDouble();
  return _decimal(km, 'sayKm');
}

String _decimal(double v, String unit) {
  if (v == v.roundToDouble()) return '${v.toInt()} ${_plural(v.toInt(), S.of(unit))}';
  final t = v.toStringAsFixed(1);
  final shown = S.current.languageCode == 'en' ? t : t.replaceAll('.', ',');
  return '$shown ${_plural(v, S.of(unit))}';
}

String _lower(String s) =>
    s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);

String _withRoad(RouteStep step) {
  final what = maneuverTitle(step.key);
  if (step.road.isEmpty || step.maneuver.startsWith('arrive')) return what;
  return '$what${S.of('sayOnto')}${step.road}';
}

/// A line to judge a voice by.
String sampleText({bool metric = true}) =>
    '${S.of('sayIn').replaceAll('{d}', spokenDistance(300, metric: metric))}'
    '${_lower(maneuverTitle('turn|right'))}';

String promptText(NavPrompt p, {bool metric = true}) {
  final dist = spokenDistance(p.distance, metric: metric);
  switch (p.kind) {
    case PromptKind.keepOn:
      return S.of('sayKeepOn').replaceAll('{d}', dist);
    case PromptKind.ahead:
      return '${S.of('sayIn').replaceAll('{d}', dist)}'
          '${_lower(_withRoad(p.next.step))}';
    case PromptKind.now:
      final t = p.then;
      return t == null
          ? _withRoad(p.next.step)
          : '${maneuverTitle(p.next.step.key)}${S.of('sayThen')}'
              '${_lower(maneuverTitle(t.step.key))}';
  }
}

String camText(CamAlert a, {bool metric = true}) {
  final what = S.of(switch (a.cam.kind) {
    CamKind.redLight => 'camRed',
    CamKind.average => 'camAverage',
    CamKind.speed => 'camAhead',
  });
  final limit = a.limit == null || a.cam.kind == CamKind.redLight
      ? ''
      : ', ${S.of('sayLimit')} ${a.limit}';
  return '${S.of('sayIn').replaceAll('{d}', spokenDistance(a.distanceM, metric: metric))}'
      '${_lower(what)}$limit';
}

/// `In 1.5 kilometres, accident`
String roadText(RoadAhead r, {bool metric = true}) {
  final what = _lower(pt('ev_${r.kind.name}'));
  final long = r.length < 350
      ? ''
      : ', ${pt('roadLong', {'d': spokenDistance(r.length, metric: metric)})}';
  return '${S.of('sayIn').replaceAll('{d}', spokenDistance(r.distance, metric: metric))}'
      '$what$long';
}
