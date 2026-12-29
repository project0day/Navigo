/// Pictures of the turns of a route, taken on the way in.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../places/photo_cache.dart';
import '../places/street_photos.dart';
import 'route_service.dart';
import 'route_track.dart';

class TurnPhotos extends ChangeNotifier {
  TurnPhotos._();
  static final TurnPhotos I = TurnPhotos._();

  static const _most = 30;
  final Map<String, String> _got = {};
  final Set<String> _asked = {}, _warm = {};
  int _round = 0;

  static String _key(RouteStep s) =>
      '${s.lat.toStringAsFixed(5)},${s.lon.toStringAsFixed(5)}|${s.maneuver}';

  /// A turn worth a picture: not the start, the end or a plain "go on".
  static bool worth(RouteStep s) {
    final k = s.maneuver;
    return !const ['depart', 'arrive', 'continue', 'new name', 'notification']
        .any(k.startsWith);
  }

  String? of(RouteStep s) => _got[_key(s)];

  /// Fetches the picture itself before the turn comes.
  void warm(RouteStep s) {
    final url = of(s);
    if (url != null && _warm.add(url)) unawaited(PhotoCache.I.get(url));
  }

  /// Looks for the turns of [r] two at a time; a newer route stops the older.
  Future<void> prepare(LuxRoute r) async {
    final round = ++_round;
    if (_got.length > 600) {
      _got.clear();
      _asked.clear();
      _warm.clear();
    }
    final track = RouteTrack(r.line);
    final todo = <(String, double, double, double)>[];
    for (final s in r.steps) {
      if (!worth(s)) continue;
      final k = _key(s);
      if (_asked.contains(k)) continue;
      final m = track.match(s.lat, s.lon, maxOffset: 60);
      if (m == null) continue;
      final h = track.bearingAt(math.max(0, m.s - 12), back: 25, ahead: 2);
      todo.add((k, s.lat, s.lon, h));
      if (todo.length >= _most) break;
    }
    var i = 0;
    Future<void> worker() async {
      while (i < todo.length && round == _round) {
        final (k, lat, lon, h) = todo[i++];
        _asked.add(k);
        final url = await StreetPhotos.I
            .toward(lat, lon, h)
            .catchError((Object _) => null);
        if (url == null) continue;
        _got[k] = url;
        notifyListeners();
      }
    }

    await Future.wait([worker(), worker()]);
  }
}
