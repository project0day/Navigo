import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/geo_math.dart';
import '../places/place_sources.dart';

/// Streets, towns and places from the map tiles kept on the phone.
class PlaceIndex {
  static const _ch = MethodChannel('navigo/places');

  static List<Found> read(List<dynamic> rows, LuxCam? near) => [
        for (final r in rows)
          if (r
              case {
                'name': final String name,
                'type': final String type,
                'lat': final double lat,
                'lon': final double lon,
              })
            Found(
              LuxPlace(
                name: name,
                subtitle: '${r['town'] ?? ''}',
                lat: lat,
                lon: lon,
                kind: r['kind'] == 'poi' ? 'poi' : 'place',
                category: type,
                distanceKm: near == null
                    ? null
                    : distanceM(near.lat, near.lon, lat, lon) / 1000,
              ),
              prior: r['kind'] == 'town' ? 0.3 : 0,
            ),
      ];

  static Future<List<Found>> find(String q, {LuxCam? near}) async {
    try {
      final rows = await _ch.invokeListMethod<dynamic>('find', {
        'q': q,
        'lat': near?.lat,
        'lon': near?.lon,
      });
      return read(rows ?? const [], near);
    } on MissingPluginException {
      return const [];
    } catch (e) {
      DLog.w('search', 'index $e');
      return const [];
    }
  }

  /// Reads tiles that are new since the last time, at the lowest priority.
  static Future<void> build() => _tell('build');

  static Future<void> hold(bool on) => _tell('hold', on);

  static Future<void> _tell(String m, [Object? a]) async {
    try {
      await _ch.invokeMethod<void>(m, a);
    } catch (_) {}
  }
}
