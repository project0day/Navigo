/// Opening hours of the destination against the time of arrival.
library;

import '../core/app_state.dart';
import '../core/strings.dart';
import 'opening_hours.dart';
import 'pin_names.dart';
import 'place_media.dart';
import 'place_text.dart';

class PlaceHours {
  PlaceHours._();

  static final Map<String, OpeningHours?> _known = {};

  static String _key(double lat, double lon) =>
      '${lat.toStringAsFixed(5)},${lon.toStringAsFixed(5)}';

  static OpeningHours? put(double lat, double lon, PlaceDetails d) {
    if (_known.length > 200) _known.clear();
    return _known[_key(lat, lon)] =
        OpeningHours.parse(d.openingHours, country: d.country);
  }

  static const _notShops = {
    'street', 'city', 'town', 'village', 'hamlet', 'suburb', 'quarter',
    'locality', 'state', 'region', 'county', 'country', 'municipality',
    'house', 'building',
  };

  static Future<OpeningHours?> of(LuxPlace p) async {
    final key = _key(p.lat, p.lon);
    if (_known.containsKey(key)) return _known[key];
    if (const {'home', 'work', 'pin', 'building', kDevicePlace}
            .contains(p.kind) ||
        _notShops.contains(p.category) ||
        p.name.isEmpty ||
        PinNames.isPin(p.name)) {
      return null;
    }
    final locale = S.current.languageCode;
    var d = await PlaceMedia()
        .details(p.lat, p.lon, tappedName: p.name, locale: locale);
    if (d.isNeighbour && d.address.isNotEmpty) {
      d = await PlaceMedia().byName(p.lat, p.lon, p.name, locale: locale) ?? d;
    }
    // No address means no answer: it is asked again next time.
    return d.address.isEmpty ? null : put(p.lat, p.lon, d);
  }
}

enum ArrivalKind { opens, tight, closed }

/// What the visitor should know, null when it is simply open.
({ArrivalKind kind, String text})? arrivalCheck(
    OpeningHours h, DateTime arrival,
    {DateTime? now}) {
  final t = now ?? DateTime.now();
  final here = h.at(t), then = h.at(arrival);
  final a = OpeningHours.clock(arrival);
  if (then.open) {
    final end = then.change;
    if (end != null && end.difference(arrival).inMinutes < 30) {
      return (
        kind: ArrivalKind.tight,
        text: pt('arriveTight', {'a': a, 't': OpeningHours.clock(end)}),
      );
    }
    final start = here.change;
    if (here.open || start == null) return null;
    return (
      kind: ArrivalKind.opens,
      text: pt('arriveOpens', {'t': OpeningHours.clock(start)}),
    );
  }
  final end = here.change;
  if (here.open && end != null) {
    return (
      kind: ArrivalKind.closed,
      text: pt('arriveLate', {'a': a, 't': OpeningHours.clock(end)}),
    );
  }
  final next = then.change;
  return (
    kind: ArrivalKind.closed,
    text: next == null
        ? pt('arriveShut', {'a': a})
        : '${pt('arriveShut', {'a': a})}, ${opensText(next, arrival)}',
  );
}

/// Hours that could not be read, at least with the days in words.
String plainHours(String raw) {
  const days = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
  return raw
      .replaceAllMapped(RegExp('\\b(${days.join('|')})\\b'),
          (m) => pt('d${days.indexOf(m[1]!)}'))
      .replaceAll(RegExp(r'\b(off|closed)\b'), pt('dayOff').toLowerCase())
      .replaceAll('"', '');
}

/// "opens at 14:00", "opens Monday 09:00" or a date further away.
String untilText(DateTime at, DateTime from) {
  final tm = OpeningHours.clock(at);
  if (at.difference(from).inHours < 24) return pt('until', {'t': tm});
  final last = at.subtract(const Duration(minutes: 1));
  final d = pt('d${last.weekday - 1}').toLowerCase();
  return at.hour == 0 && at.minute == 0
      ? '$d, ${pt('until', {'t': '24:00'})}'
      : '${pt('d${at.weekday - 1}').toLowerCase()}, ${pt('until', {'t': tm})}';
}

String opensText(DateTime at, DateTime from) {
  final tm = OpeningHours.clock(at);
  final days = DateTime.utc(at.year, at.month, at.day)
      .difference(DateTime.utc(from.year, from.month, from.day))
      .inDays;
  if (days == 0) return pt('opensAt', {'t': tm});
  final d = days < 7
      ? pt('d${at.weekday - 1}').toLowerCase()
      : '${at.day.toString().padLeft(2, '0')}.'
          '${at.month.toString().padLeft(2, '0')}';
  return pt('opensDay', {'d': d, 't': tm});
}
