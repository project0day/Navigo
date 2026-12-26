/// Road data for routing without internet: 5° squares from brouter.de.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/dlog.dart';

const _base = 'https://brouter.de/brouter/segments4';

String roadTileName(double lat, double lon) {
  final x = (lon / 5).floor() * 5, y = (lat / 5).floor() * 5;
  return '${x < 0 ? 'W${-x}' : 'E$x'}_${y < 0 ? 'S${-y}' : 'N$y'}';
}

Set<String> roadTilesFor(
    double south, double west, double north, double east) {
  final out = <String>{};
  for (var y = (south / 5).floor() * 5; y < north; y += 5) {
    for (var x = (west / 5).floor() * 5; x < east; x += 5) {
      out.add(roadTileName(y.toDouble(), x.toDouble()));
    }
  }
  return out;
}

class RoadTiles extends ChangeNotifier {
  RoadTiles._();
  static final RoadTiles instance = RoadTiles._();

  final http.Client _client = http.Client();
  final Map<String, int> _have = {};
  final Map<String, int?> _sizes = {};

  /// Bytes received and expected of the files being downloaded.
  final Map<String, (int, int)> _busy = {};
  Directory? _dir;
  Future<void>? _loading;

  String? get path => _dir?.path;
  bool get isEmpty => _have.isEmpty;
  int get bytes => _have.values.fold(0, (a, b) => a + b);
  int get count => _have.length;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final root = await getApplicationSupportDirectory();
    final dir = await Directory('${root.path}/roads').create(recursive: true);
    await for (final f in dir.list()) {
      if (f is File && f.path.endsWith('.rd5')) {
        _have[f.uri.pathSegments.last.replaceAll('.rd5', '')] =
            await f.length();
      }
    }
    _dir = dir;
    notifyListeners();
  }

  bool has(String tile) => _have.containsKey(tile);

  /// A square without roads has no file, that is not a gap.
  bool hasAll(Iterable<String> tiles) =>
      tiles.any(has) &&
      tiles.every((t) => has(t) || (_sizes.containsKey(t) && _sizes[t] == null));

  /// Share of [tiles] that has arrived, or null when none is on its way.
  double? progress(Iterable<String> tiles) {
    if (!tiles.any(_busy.containsKey)) return null;
    var got = 0, all = 0;
    for (final t in tiles) {
      final b = _busy[t];
      got += b?.$1 ?? _have[t] ?? 0;
      all += b?.$2 ?? _have[t] ?? 0;
    }
    return all == 0 ? 0 : got / all;
  }

  /// What is still to be downloaded for [tiles], in bytes.
  Future<int> missingBytes(Iterable<String> tiles) async {
    await load();
    final sizes = await Future.wait([
      for (final t in tiles)
        if (!has(t)) _size(t),
    ]);
    return sizes.fold<int>(0, (a, b) => a + (b ?? 0));
  }

  Future<int?> _size(String tile) async {
    if (_sizes.containsKey(tile)) return _sizes[tile];
    final r = await _client
        .head(Uri.parse('$_base/$tile.rd5'))
        .timeout(const Duration(seconds: 12));
    if (r.statusCode == 404) return _sizes[tile] = null;
    if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
    return _sizes[tile] = int.parse(r.headers['content-length']!);
  }

  Future<void> download(Iterable<String> tiles) async {
    await load();
    final todo = <String>[];
    for (final t in tiles) {
      if (has(t) || _busy.containsKey(t)) continue;
      final size = await _size(t);
      if (size == null) continue;
      _busy[t] = (0, size);
      todo.add(t);
    }
    notifyListeners();
    try {
      for (final t in todo) {
        await _fetch(t);
        _busy.remove(t);
      }
    } finally {
      todo.forEach(_busy.remove);
      notifyListeners();
    }
  }

  /// Goes on from where an interrupted download stopped, unless the file on
  /// the server has changed since.
  Future<void> _fetch(String tile) async {
    final part = File('${_dir!.path}/$tile.part');
    final tag = File('${_dir!.path}/$tile.tag');
    var got = await part.exists() ? await part.length() : 0;
    final version = await tag.exists() ? await tag.readAsString() : '';
    if (version.isEmpty) got = 0;

    final req = http.Request('GET', Uri.parse('$_base/$tile.rd5'));
    if (got > 0) {
      req.headers['Range'] = 'bytes=$got-';
      req.headers['If-Range'] = version;
    }
    final res = await _client.send(req).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200 && res.statusCode != 206) {
      await part.exists().then((e) async => e ? await part.delete() : null);
      throw HttpException('HTTP ${res.statusCode}');
    }
    if (res.statusCode == 200) got = 0;
    final total = got + (res.contentLength ?? 0);
    await tag.writeAsString(res.headers['last-modified'] ?? '');
    final out = part.openWrite(mode: got > 0 ? FileMode.append : FileMode.write);
    var shown = DateTime.now();
    try {
      await for (final chunk
          in res.stream.timeout(const Duration(seconds: 30))) {
        out.add(chunk);
        got += chunk.length;
        if (DateTime.now().difference(shown).inMilliseconds > 250) {
          shown = DateTime.now();
          await out.flush();
          _busy[tile] = (got, total);
          notifyListeners();
        }
      }
    } finally {
      await out.close();
    }
    if (got != total) throw const HttpException('incomplete file');
    await part.rename('${_dir!.path}/$tile.rd5');
    await tag.delete();
    _have[tile] = got;
    DLog.w('roads', '$tile ${got >> 20} MB');
  }

  Future<void> deleteAll() async {
    await load();
    for (final t in _have.keys.toList()) {
      try {
        await File('${_dir!.path}/$t.rd5').delete();
      } on FileSystemException catch (_) {}
      _have.remove(t);
    }
    notifyListeners();
  }
}
