import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:vmap/vmap.dart';

import 'controller.dart';
import 'map_view.dart';
import 'types.dart';

/// Regions of the map kept on the phone: the tiles lie with all others, and
/// a list says what was asked for.
class OfflineRegionDefinition {
  const OfflineRegionDefinition({
    required this.bounds,
    required this.minZoom,
    required this.maxZoom,
  });
  final LatLngBounds bounds;
  final double minZoom, maxZoom;
}

class OfflineRegion {
  const OfflineRegion(this.id, this.definition, this.metadata);
  final int id;
  final OfflineRegionDefinition definition;
  final Map<String, dynamic> metadata;
}

sealed class DownloadRegionStatus {
  const DownloadRegionStatus();
}

class InProgress extends DownloadRegionStatus {
  const InProgress(this.progress);
  final double progress;
}

class Success extends DownloadRegionStatus {
  const Success();
}

class Error extends DownloadRegionStatus {
  const Error();
}

File get _list => File('$tileFolder/regions.json');

Future<List<OfflineRegion>> getListOfRegions() async {
  if (tileFolder == null || !await _list.exists()) return [];
  final all = jsonDecode(await _list.readAsString()) as List;
  return [
    for (final r in all.cast<Map<String, dynamic>>())
      if (r['b'] case [final num s, final num w, final num n, final num e])
        OfflineRegion(
          r['id'] as int,
          OfflineRegionDefinition(
            bounds: LatLngBounds(
              southwest: LatLng(s.toDouble(), w.toDouble()),
              northeast: LatLng(n.toDouble(), e.toDouble()),
            ),
            minZoom: 0,
            maxZoom: (r['z'] as num).toDouble(),
          ),
          (r['m'] as Map).cast(),
        ),
  ];
}

Future<void> _save(List<OfflineRegion> all) async {
  await _list.parent.create(recursive: true);
  await _list.writeAsString(jsonEncode([
    for (final r in all)
      {
        'id': r.id,
        'b': [
          r.definition.bounds.southwest.latitude,
          r.definition.bounds.southwest.longitude,
          r.definition.bounds.northeast.latitude,
          r.definition.bounds.northeast.longitude,
        ],
        'z': r.definition.maxZoom,
        'm': r.metadata,
      },
  ]));
}

Future<void> downloadOfflineRegion(
  OfflineRegionDefinition region, {
  required Map<String, dynamic> metadata,
  required void Function(DownloadRegionStatus) onEvent,
}) async {
  final engine = MapLibreMapController.live?.engine;
  if (engine == null) return onEvent(const Error());
  var last = -1;
  final got = await engine.downloadRegion(
    VmapBounds(region.bounds.southwest, region.bounds.northeast),
    minZoom: region.minZoom,
    maxZoom: region.maxZoom,
    sources: const {'openmaptiles', 'register'},
    onProgress: (done, total) {
      final part = total == 0 ? 0 : done * 200 ~/ total;
      if (part == last) return;
      last = part;
      onEvent(InProgress(part / 200));
    },
  );
  // A few tiles lost on the way are asked for again when they are looked at.
  if (got.failed > got.tiles * 0.05) return onEvent(const Error());
  final all = [
    for (final r in await getListOfRegions())
      if (r.metadata['name'] != metadata['name'] ||
          r.metadata['country'] != metadata['country'])
        r,
  ];
  final id = all.fold(0, (m, r) => r.id > m ? r.id : m) + 1;
  await _save([...all, OfflineRegion(id, region, metadata)]);
  onEvent(const Success());
}

/// Drops what was looked at longest ago once there is too much of it. The
/// ground stays as long as a region was asked for.
Future<void> tidyTiles() async {
  final folder = tileFolder;
  if (folder == null) return;
  final regions = (await getListOfRegions()).isNotEmpty;
  await Isolate.run(() => _tidy(folder, regions));
}

void _tidy(String folder, bool regions) {
  final dir = Directory(folder);
  if (!dir.existsSync()) return;
  void trim(String start, int most) {
    final all = <(DateTime, int, File)>[];
    var sum = 0;
    for (final d in dir.listSync().whereType<Directory>()) {
      if (!d.uri.pathSegments.lastWhere((s) => s.isNotEmpty).startsWith(start)) continue;
      for (final f in d.listSync(recursive: true).whereType<File>()) {
        final s = f.statSync();
        all.add((s.modified, s.size, f));
        sum += s.size;
      }
    }
    if (sum <= most) return;
    all.sort((a, b) => a.$1.compareTo(b.$1));
    for (final (_, size, f) in all) {
      if (sum <= most * 0.7) break;
      try {
        f.deleteSync();
        sum -= size;
      } on FileSystemException catch (_) {}
    }
  }

  trim('raster-', 300 << 20);
  if (!regions) trim('tiles-', 500 << 20);
}

/// The tiles go with the last region: until then others may share them.
Future<void> deleteOfflineRegion(int id) async {
  final rest = (await getListOfRegions()).where((r) => r.id != id).toList();
  await _save(rest);
  if (rest.isEmpty) await MapLibreMapController.live?.engine.clearCache();
}
