/// The car seen from the phone: its radio link, the camera and marks set
/// while the app was closed.
library;

import 'package:flutter/services.dart';

import '../places/place_text.dart';
import 'app_state.dart';
import 'dlog.dart';

class CarLink {
  CarLink._();
  static const _ch = MethodChannel('navigo/car');

  /// What the launcher and the notification open.
  static const link = 'navigo:car';

  static Future<T?> _ask<T>(String m, [Object? a]) async {
    try {
      return await _ch.invokeMethod<T>(m, a);
    } on MissingPluginException {
      return null;
    } catch (e) {
      DLog.w('car', '$m $e');
      return null;
    }
  }

  /// Takes a picture and returns its path, null when none was taken.
  static Future<String?> photo() => _ask<String>('photo');

  /// Paired devices as (address, name); null without the permission.
  static Future<List<(String, String)>?> devices() async {
    final l = await _ask<List<dynamic>>('devices');
    return l == null
        ? null
        : [for (final d in l) ('${(d as Map)['id']}', '${d['name']}')];
  }

  /// Watches the car of this [id] leave the phone; an empty one stops it.
  static Future<void> watch(String id, String name) => _ask<void>('watch', {
        'id': id,
        'name': name,
        'title': pt('carAuto'),
        'text': pt('carAutoText'),
        'channel': pt('myCar'),
      });

  static Future<String> watched() async => await _ask<String>('watched') ?? '';

  /// Picks up a mark set while the app slept.
  static Future<void> collect(AppState st) async {
    final j = await _ask<Map<dynamic, dynamic>>('take');
    if (j == null || j['lat'] is! num) return;
    final at = DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt());
    if (st.spot?.at.isAfter(at) ?? false) return;
    DLog.w('car', 'kept by the link, ${(j['acc'] as num?)?.round()} m');
    await st.setCar(
      LuxPlace(
        name: pt('myCar'),
        lat: (j['lat'] as num).toDouble(),
        lon: (j['lon'] as num).toDouble(),
        icon: 'car',
        category: 'parking',
      ),
      at: at,
      rough: ((j['acc'] as num?) ?? 0) > 60 || j['old'] == true,
    );
  }
}
