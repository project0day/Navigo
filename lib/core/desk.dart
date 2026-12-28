/// The app outside of its window: launcher buttons, the widget and the
/// reminder to leave.
library;

import 'package:flutter/services.dart';

import '../places/place_text.dart';
import '../route/transit_model.dart';
import 'app_state.dart';
import 'car_link.dart';
import 'dlog.dart';
import 'strings.dart';

class Desk {
  static const _ch = MethodChannel('navigo/desk');
  static String _sent = '';

  static String link(LuxPlace p, String name, TravelMode mode) =>
      Uri(scheme: 'navigo', path: 'to', queryParameters: {
        'lat': p.lat.toStringAsFixed(6),
        'lon': p.lon.toStringAsFixed(6),
        'name': name,
        'mode': mode.name,
      }).toString();

  /// The place and the mode of a [link], null for anything else.
  static (LuxPlace, TravelMode)? read(String raw) {
    final u = Uri.tryParse(raw);
    if (u == null || u.scheme != 'navigo' || u.path != 'to') return null;
    final q = u.queryParameters;
    final lat = double.tryParse(q['lat'] ?? '');
    final lon = double.tryParse(q['lon'] ?? '');
    if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) {
      return null;
    }
    return (
      LuxPlace(name: q['name'] ?? '', lat: lat, lon: lon),
      TravelMode.values.where((m) => m.name == q['mode']).firstOrNull ??
          TravelMode.car,
    );
  }

  static void sync(AppState st) {
    if (!st.loaded) return;
    final list = [
      for (final (id, p, title, mode) in [
        ('home', st.home, S.of('home'), TravelMode.car),
        ('work', st.work, S.of('work'), TravelMode.car),
        (
          'car',
          st.car,
          [pt('myCar'), if (st.spot case final s? when s.short.isNotEmpty) s.short]
              .join(' '),
          TravelMode.foot,
        ),
      ])
        if (p != null)
          {
            'id': id,
            'title': title,
            'lat': p.lat,
            'lon': p.lon,
            'link': id == 'car' ? CarLink.link : link(p, title, mode),
          },
    ];
    final sig = '$list';
    if (sig == _sent) return;
    _sent = sig;
    _call('places', {
      'list': list,
      'min': S.of('min'),
      'hour': S.of('h'),
      'near': pt('deskNear'),
      'empty': pt('deskEmpty'),
    });
  }

  /// Minutes before leaving at which the phone speaks up.
  static const lead = 10;

  static bool canRemind(TransitItinerary plan) =>
      plan.legs.any((l) => !l.isWalk) &&
      plan.depart.difference(DateTime.now()).inMinutes >= lead + 3;

  static String keyOf(TransitItinerary plan) =>
      '${plan.depart.millisecondsSinceEpoch}';

  static Future<void> remind(TransitItinerary plan, LuxPlace to) async {
    final ride = plan.legs.firstWhere((l) => !l.isWalk);
    // Without delays: the receiver asks for them itself.
    final late = ride.planned == null
        ? Duration.zero
        : ride.depart.difference(ride.planned!);
    await _call('remind', {
      'leave': plan.depart.subtract(late).millisecondsSinceEpoch,
      'board': (ride.planned ?? ride.depart).millisecondsSinceEpoch,
      'lead': lead,
      'trip': ride.tripId,
      'lat': ride.fromLat,
      'lon': ride.fromLon,
      'link': link(to, to.name, TravelMode.transit),
      'title': pt('leaveTitle'),
      'text': pt('leaveText',
          {'l': ride.line.isEmpty ? pt('leaveRide') : ride.line, 's': ride.fromName}),
      'late': pt('leaveLate'),
      'gone': pt('leaveGone', {'l': ride.line}),
      'channel': pt('leaveChannel'),
    });
  }

  static Future<void> forget() => _call('forget');

  static Future<void> _call(String m, [Object? a]) async {
    try {
      await _ch.invokeMethod<void>(m, a);
    } catch (e) {
      DLog.w('desk', '$m $e');
    }
  }
}
