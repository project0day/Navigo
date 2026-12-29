/// Tells ten minutes ahead that a space station will fly over.
library;

import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../ui/sky_parts.dart' show hm;
import 'place_text.dart';
import 'rocket_pass.dart';
import 'space.dart';
import 'swarm.dart';

class FlybyAlarm {
  static const lead = 10;
  static const link = 'navigo:sky';
  static const _ch = MethodChannel('navigo/desk');
  static DateTime _done = DateTime(0);

  /// Hands the passes of the next days to the phone. They stay right for a few
  /// days, then the app has to be opened once.
  static Future<void> plan(AppState st, {bool force = false}) async {
    if (!st.loaded || !st.flybyOn && !st.rocketsOn && !force) return;
    final now = DateTime.now();
    if (!force && now.difference(_done).inHours < 6) return;
    _done = now;
    final at = st.lastGps, home = st.home;
    final lat = at?.lat ?? home?.lat, lon = at?.lon ?? home?.lon;
    var list = const <Map<String, Object>>[];
    try {
      if (st.flybyOn || st.rocketsOn) {
        if (lat == null || lon == null) {
          _done = DateTime(0);
          return;
        }
        var all = const <Flyby>[];
        if (st.flybyOn) {
          final orbits = await Space.I.stations();
          final s = orbits == null ? null : await Swarm.start(null, orbits);
          if (s == null) {
            _done = DateTime(0);
            return;
          }
          final got = await s.flybys(now, lat, lon);
          s.close();
          if (got == null) return;
          all = got;
        }
        final rockets = st.rocketsOn
            ? await Space.I.launches() ?? const <Launch>[]
            : const <Launch>[];
        list = rows([...all, ...RocketPass.over(rockets, now, lat, lon)], now);
      }
      DLog.w('sky', 'reminders ${list.length}');
      await _ch.invokeMethod<void>('flybys', {
        'list': list,
        'lead': lead,
        'lat': (lat ?? 0).toStringAsFixed(1),
        'lon': (lon ?? 0).toStringAsFixed(1),
        'link': link,
        'channel': pt('flyChannel'),
      });
    } catch (e) {
      DLog.w('sky', 'reminders $e');
    }
  }

  static List<Map<String, Object>> rows(List<Flyby> all, DateTime now) {
    final to = pt('dirsTo').split(',');
    String dir(double az) => to[((az + 22.5) ~/ 45) % 8];
    return [
      for (final f in all)
        if (f.count == 1 && f.pass.start.difference(now).inMinutes > lead)
          {
            'at': f.pass.start.millisecondsSinceEpoch,
            if (f.rocket case final r?) ...{
              'id': r.id,
              'net': r.at.millisecondsSinceEpoch,
            },
            'title': pt('flyTitle', {
              'n': f.rocket != null ? f.name : pt(f.name == 'ISS' ? 'overIss' : 'overCss'),
              't': hm(f.pass.start),
            }),
            'text': [
              dir(f.pass.from.az) == dir(f.pass.to.az)
                  ? pt('overSame', {'a': dir(f.pass.from.az)})
                  : pt('overLook',
                      {'a': dir(f.pass.from.az), 'b': dir(f.pass.to.az)}),
              if (f.rocket != null) pt('rocketMay'),
            ].join(' '),
          },
    ];
  }
}
