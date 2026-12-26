/// Loads and keeps [CoverageTile]s for the street layer and the pegman.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/dlog.dart';
import '../map/carto/carto_style.dart';
import 'street_coverage.dart';
import 'street_photos.dart';

class StreetCover {
  StreetCover._();
  static final StreetCover I = StreetCover._();

  static const _keep = 8;
  final Map<String, CoverageTile> _tiles = {};
  final Map<String, Future<CoverageTile?>> _busy = {};
  Future<String>? _roads;
  String? _dir;

  static String _key(int x, int y) =>
      '$x/$y/${StreetPhotos.useMly}/${StreetPhotos.usePmx}';

  Future<String> _roadUrl() async {
    final r = await http
        .get(Uri.parse(kCartoTiles))
        .timeout(const Duration(seconds: 8));
    return ((jsonDecode(r.body) as Map)['tiles'] as List).first as String;
  }

  CoverageTile? peek(int x, int y) => _tiles[_key(x, y)];

  CoverageTile? peekAt(double lat, double lon) {
    final (x, y) = Coverage.tileOf(lat, lon);
    return peek(x, y);
  }

  Future<CoverageTile?> at(double lat, double lon) {
    final (x, y) = Coverage.tileOf(lat, lon);
    return tile(x, y);
  }

  Future<CoverageTile?> tile(int x, int y) {
    final k = _key(x, y);
    final hit = _tiles.remove(k);
    if (hit != null) {
      _tiles[k] = hit;
      return Future.value(hit);
    }
    return _busy[k] ??= _load(x, y, k).whenComplete(() {
      _busy.remove(k);
    });
  }

  Future<CoverageTile?> _load(int x, int y, String k) async {
    final sw = Stopwatch()..start();
    try {
      final roads = await (_roads ??= _roadUrl());
      _dir ??= '${(await getTemporaryDirectory()).path}/cover';
      final t = await Coverage.load(CoverageJob(
        x: x,
        y: y,
        roads: roads,
        mly: StreetPhotos.useMly ? StreetPhotos.mlyTiles : null,
        pmx: StreetPhotos.usePmx ? StreetPhotos.pmxTiles : null,
        dir: _dir,
      ));
      DLog.w('cover', '$x/$y ${t.stats} complete=${t.complete} '
          'total=${sw.elapsedMilliseconds}ms');
      if (t.complete) {
        _tiles[k] = t;
        while (_tiles.length > _keep) {
          _tiles.remove(_tiles.keys.first);
        }
      }
      return t;
    } catch (e) {
      _roads = null;
      DLog.w('cover', '$x/$y failed ${e.runtimeType} ${sw.elapsedMilliseconds}ms');
      return null;
    }
  }
}
