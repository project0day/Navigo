/// Gives saved map points their street address instead of "Dropped pin".
library;

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/strings.dart';
import 'geocoding.dart';

class PinNames {
  PinNames._();

  static bool _busy = false;
  static final Set<String> _failed = {};

  static bool isPin(String name) => S.anyOf('droppedPin', name);

  /// One by one: the address services allow a request a second.
  static Future<void> resolve(AppState state, Geocoding geo) async {
    if (_busy || !state.onlineInfoOn) return;
    _busy = true;
    try {
      while (true) {
        final p = state.savedPoints
            .where((p) => isPin(p.name) && !_failed.contains(_id(p)))
            .firstOrNull;
        if (p == null) return;
        try {
          final a = await geo.reverse(p.lat, p.lon,
              language: S.current.languageCode);
          await state.renamePoint(p, a.name, a.subtitle);
        } catch (e) {
          DLog.w('search', 'no address for a pin: $e');
          _failed.add(_id(p));
        }
        await Future<void>.delayed(const Duration(milliseconds: 1100));
      }
    } finally {
      _busy = false;
    }
  }

  static String _id(LuxPlace p) => '${p.lat},${p.lon}';
}
