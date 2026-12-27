/// Fills the [kPlaceTrSource] layers of the carto style with Russian
/// transliterations of place names that have no `name:ru`.
library;

import 'dart:async';

import 'package:maplibre_gl/maplibre_gl.dart';

import '../map_gate.dart';
import 'carto_style.dart';
import 'translit_fr_ru.dart';

import '../../core/dlog.dart';

/// Keeps [kPlaceTrSource] filled with transliterated labels for the places
/// currently loaded in the vector source.
class PlaceTranslit {
  PlaceTranslit();

  final Map<String, String> _memo = {};
  bool _enabled = false;
  Timer? _timer;
  bool _busy = false, _moved = false;
  int _lastSig = 0;
  int _retries = 0;

  void onStyleLoaded({required bool cartoStyle, required String lang}) {
    _enabled = cartoStyle && kTranslitLangs.contains(lang);
    _lastSig = 0;
  }

  /// Refreshes once the camera has been still for a moment.
  void schedule(MapLibreMapController c) {
    if (!_enabled) return;
    _retries = 2;
    _arm(c, const Duration(milliseconds: 700));
  }

  /// Any camera motion postpones the pending refresh.
  void cancel() {
    _timer?.cancel();
    _moved = true;
  }

  void _arm(MapLibreMapController c, Duration d) {
    _timer?.cancel();
    _timer = Timer(d, () => _refresh(c));
  }

  void dispose() => _timer?.cancel();

  Future<void> _refresh(MapLibreMapController c) async {
    if (!_enabled || _busy) return;
    _busy = true;
    _moved = false;
    final sw = Stopwatch()..start();
    try {
      if (!await MapGate.I.ready()) return;
      final raw = await c.querySourceFeatures('openmaptiles', 'place', [
        'all',
        ['in', ['get', 'class'], ['literal', kTranslitClasses]],
        ['!', ['has', 'name:ru']],
        ['has', 'name'],
      ]);
      final seen = <String>{};
      final features = <Map<String, dynamic>>[];
      var sig = raw.length;
      for (final f in raw) {
        if (f is! Map) continue;
        final geom = f['geometry'];
        final props = f['properties'];
        if (geom is! Map || geom['type'] != 'Point' || props is! Map) continue;
        final name = props['name'];
        final cls = props['class'];
        if (name is! String || cls is! String) continue;
        final coords = geom['coordinates'] as List;
        final key =
            '$cls|$name|${(coords[0] as num).toStringAsFixed(3)}|${(coords[1] as num).toStringAsFixed(3)}';
        if (!seen.add(key)) continue;
        sig = sig * 31 + key.hashCode & 0x3fffffff;
        features.add({
          'type': 'Feature',
          'geometry': {'type': 'Point', 'coordinates': coords},
          'properties': {
            'class': cls,
            't': _memo.putIfAbsent(name, () => frToRu(name)),
            if (props['rank'] != null) 'rank': props['rank'],
          },
        });
      }
      final q = sw.elapsedMilliseconds;
      if (sig == _lastSig) {
        DLog.w('translit', 'same ${q}ms ${raw.length}');
        return;
      }
      // Labels laid out anew in the middle of a gesture cost frames; the next
      // stop asks again.
      if (_moved) return;
      _lastSig = sig;
      if (_retries-- > 0) _arm(c, const Duration(milliseconds: 2000));
      await c.setGeoJsonSource(kPlaceTrSource, {
        'type': 'FeatureCollection',
        'features': features,
      });
      DLog.w('translit', 'query ${q}ms ${raw.length}->${features.length} '
          'set ${sw.elapsedMilliseconds - q}ms');
    } catch (_) {
      // Source missing (other style) or the map is gone.
    } finally {
      _busy = false;
    }
  }
}
