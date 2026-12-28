/// Road files for routes without internet that know street names, lanes and
/// signs. They come area by area; areas of one build of a country join up.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/dlog.dart';
import '../core/geo_math.dart';

const _index =
    'https://raw.githubusercontent.com/vincenzobpt/MOTO-HUB-road-data/HEAD/valhalla-index.json';
const _files = 'https://github.com/vincenzobpt/MOTO-HUB-road-data/releases/download/';

class RoadArea {
  const RoadArea({
    required this.id,
    required this.name,
    required this.country,
    required this.south,
    required this.west,
    required this.north,
    required this.east,
    required this.bytes,
    required this.sha,
    required this.url,
    required this.edition,
    required this.build,
  });

  final String id, name, country, sha, url, edition, build;
  final double south, west, north, east;
  final int bytes;

  /// Only files of one build may lie together.
  String get folder => '${build}_$edition';

  bool holds(double lat, double lon) =>
      lat >= south && lat <= north && lon >= west && lon <= east;

  bool meets(double s, double w, double n, double e) =>
      s < north && south < n && w < east && west < e;

  double metresTo(double lat, double lon) => distanceM(lat, lon,
      lat.clamp(south, north), lon.clamp(west, east));

  /// How far from the middle, against the size: one square lies in several.
  double offCentre(double lat, double lon) {
    final y = (lat - (south + north) / 2).abs() / (north - south);
    final x = (lon - (west + east) / 2).abs() / (east - west);
    return x > y ? x : y;
  }

  Map<String, Object> toJson() => {
        'id': id,
        'name': name,
        'country': country,
        'bounds': {'south': south, 'west': west, 'north': north, 'east': east},
        'downloadBytes': bytes,
        'sha256': sha,
        'url': url,
        'rev': edition,
        'tileSet': build,
      };

  /// Null for an entry that cannot be trusted with a path or an address.
  static RoadArea? read(Object? j) {
    try {
      final m = j as Map, b = m['bounds'] as Map;
      double at(String k) => (b[k] as num).toDouble();
      final a = RoadArea(
        id: m['id'] as String,
        name: m['name'] as String,
        country: m['country'] as String,
        south: at('south'),
        west: at('west'),
        north: at('north'),
        east: at('east'),
        bytes: m['downloadBytes'] as int,
        sha: m['sha256'] as String,
        url: m['url'] as String,
        edition: m['rev'] as String,
        build: m['tileSet'] as String,
      );
      final plain = RegExp(r'^[\w-]+$');
      final format = m['format'];
      return plain.hasMatch(a.id) &&
              plain.hasMatch(a.folder) &&
              a.url.startsWith(_files) &&
              (format == null || '$format'.startsWith('valhalla-3.'))
          ? a
          : null;
    } catch (_) {
      return null;
    }
  }
}

class RoadGraph extends ChangeNotifier {
  RoadGraph({http.Client? client, this.root}) : _client = client ?? http.Client();
  static final RoadGraph I = RoadGraph();

  final http.Client _client;

  /// Where the files lie; the app folder unless a test says otherwise.
  final Directory? root;

  Directory? _dir;
  Future<void>? _loading;
  final Map<String, (RoadArea, List<String>)> _have = {};
  final Map<String, double> _busy = {};
  Future<void> _line = Future.value();
  List<RoadArea>? _all;

  /// Grows with each change, so an open router knows it is out of date.
  int stamp = 0;

  Iterable<RoadArea> get installed => _have.values.map((e) => e.$1);
  bool has(String id) => _have.containsKey(id);
  double? progress(String id) => _busy[id];

  /// A newer build of an installed area.
  RoadArea? newer(RoadArea a) => _all
      ?.where((b) => b.id == a.id && b.edition.compareTo(a.edition) > 0)
      .firstOrNull;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final base = root ?? await getApplicationSupportDirectory();
    final dir = await Directory('${base.path}/graph').create(recursive: true);
    try {
      final j = jsonDecode(await File('${dir.path}/areas.json').readAsString());
      for (final e in j as List) {
        final a = RoadArea.read((e as Map)['area']);
        if (a != null) _have[a.id] = (a, (e['files'] as List).cast<String>());
      }
    } catch (_) {}
    try {
      _all = parseIndex(await File('${dir.path}/index.json').readAsString());
    } catch (_) {}
    _dir = dir;
    notifyListeners();
  }

  static List<RoadArea> parseIndex(String body) => [
        for (final e in (jsonDecode(body) as Map)['regions'] as List) ?RoadArea.read(e),
      ];

  /// Every area there is, from the phone when the server does not answer.
  Future<List<RoadArea>> catalog() async {
    await load();
    final f = File('${_dir!.path}/index.json');
    if (_all != null &&
        await f.exists() &&
        DateTime.now().difference(await f.lastModified()).inDays < 7) {
      return _all!;
    }
    try {
      final r = await _client.get(Uri.parse(_index),
          headers: const {'User-Agent': 'nav/1.0'}).timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
      final body = utf8.decode(r.bodyBytes);
      final got = parseIndex(body);
      if (got.isEmpty) throw const FormatException('index');
      await f.writeAsString(body);
      _all = got;
      notifyListeners();
    } catch (_) {
      if (_all == null) rethrow;
    }
    return _all!;
  }

  /// The area around a point: the one it lies deepest in.
  static RoadArea? around(List<RoadArea> all, double lat, double lon) {
    final l = [for (final a in all) if (a.holds(lat, lon)) a]
      ..sort((a, b) => a.offCentre(lat, lon).compareTo(b.offCentre(lat, lon)));
    return l.firstOrNull;
  }

  /// One after another, whoever asked first.
  Future<void> download(RoadArea a) {
    if (_busy.containsKey(a.id)) return Future.value();
    _busy[a.id] = 0;
    notifyListeners();
    final done = _line.then((_) => _fetch(a)).whenComplete(() {
      _busy.remove(a.id);
      notifyListeners();
    });
    _line = done.catchError((_) {});
    return done;
  }

  Future<void> _fetch(RoadArea a) async {
    await load();
    final part = File('${_dir!.path}/${a.id}.part'), tag = File('${_dir!.path}/${a.id}.tag');
    final same = await part.exists() && await tag.exists() && await tag.readAsString() == a.sha;
    var got = same ? await part.length() : 0;
    if (got > a.bytes) got = 0;
    await tag.writeAsString(a.sha);
    if (got < a.bytes) {
      final req = http.Request('GET', Uri.parse(a.url))..headers['User-Agent'] = 'nav/1.0';
      if (got > 0) req.headers['Range'] = 'bytes=$got-';
      final res = await _client.send(req).timeout(const Duration(seconds: 25));
      if (res.statusCode != 200 && res.statusCode != 206) {
        throw HttpException('HTTP ${res.statusCode}');
      }
      if (res.statusCode == 200) got = 0;
      final out = part.openWrite(mode: got > 0 ? FileMode.append : FileMode.write);
      var shown = DateTime.now();
      try {
        await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
          out.add(chunk);
          got += chunk.length;
          if (DateTime.now().difference(shown).inMilliseconds > 250) {
            shown = DateTime.now();
            await out.flush();
            _busy[a.id] = 0.97 * got / a.bytes;
            notifyListeners();
          }
        }
      } finally {
        await out.close();
      }
      if (got < a.bytes) throw const HttpException('incomplete file');
    }
    final from = part.path, to = '${_dir!.path}/${a.folder}', sha = a.sha;
    final List<String> files;
    try {
      files = await Isolate.run(() => unpack(from, to, sha));
    } on FormatException {
      // Spoiled on the way: the next try starts from nothing.
      await part.delete();
      rethrow;
    }
    await part.delete();
    await tag.delete();
    final old = _have[a.id];
    _have[a.id] = (a, files);
    if (old != null && old.$1.folder != a.folder) await _sweep(old.$1.folder, old.$2);
    await _save();
    DLog.w('roads', 'area ${a.id} ${a.bytes >> 20} MB files=${files.length}');
  }

  Future<void> delete(String id) async {
    await load();
    final old = _have.remove(id);
    if (old == null) return;
    await _sweep(old.$1.folder, old.$2);
    await _save();
    notifyListeners();
  }

  /// Neighbours share files: only those nobody else needs go.
  Future<void> _sweep(String folder, List<String> files) async {
    final kept = {
      for (final (a, f) in _have.values)
        if (a.folder == folder) ...f,
    };
    for (final f in files) {
      if (kept.contains(f)) continue;
      try {
        await File('${_dir!.path}/$folder/$f').delete();
      } on FileSystemException catch (_) {}
    }
    if (kept.isEmpty) {
      try {
        await Directory('${_dir!.path}/$folder').delete(recursive: true);
      } on FileSystemException catch (_) {}
    }
  }

  Future<void> _save() async {
    stamp++;
    final f = File('${_dir!.path}/areas.json'), half = File('${f.path}.new');
    await half.writeAsString(jsonEncode([
      for (final (a, files) in _have.values) {'area': a.toJson(), 'files': files},
    ]));
    await half.rename(f.path);
  }

  /// The folder with the roads around all the points, if there is one.
  Future<String?> folderFor(List<(double, double)> points) async {
    await load();
    final folders = <String, Set<String>>{};
    for (final (a, files) in _have.values) {
      (folders[a.folder] ??= {}).addAll(files);
    }
    final want = {for (final p in points) tileFile(p.$1, p.$2)};
    for (final e in folders.entries) {
      if (e.value.containsAll(want)) return '${_dir!.path}/${e.key}';
    }
    return null;
  }

  /// The file of the quarter degree square with the local streets.
  static String tileFile(double lat, double lon) {
    final id = ((lat + 90) * 4).floor() * 1440 + ((lon + 180) * 4).floor();
    final s = '$id'.padLeft(9, '0');
    return '2/${s.substring(0, 3)}/${s.substring(3, 6)}/${s.substring(6)}.gph.gz';
  }

  static final _name = RegExp(r'^[012](/\d{3}){2,3}\.gph$');

  /// Checks the archive and lays its files out, each packed on its own: the
  /// router reads them so, and they take a third of the room.
  static Future<List<String>> unpack(String from, String to, String sha) async {
    final file = File(from);
    if ('${await sha256.bind(file.openRead()).first}' != sha) {
      throw const FormatException('checksum');
    }
    final out = <String>[];
    final pack = GZipCodec(level: 4);
    final head = Uint8List(512);
    var inHead = 0, left = 0, pad = 0;
    String? name;
    IOSink? sink;
    ByteConversionSink? zip;
    Future<void> close() async {
      zip?.close();
      zip = null;
      await sink?.flush();
      await sink?.close();
      sink = null;
      if (name != null) {
        await File('$to/$name.new').rename('$to/$name');
        name = null;
      }
    }

    await for (final chunk in file.openRead().transform(gzip.decoder)) {
      final bytes = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
      var i = 0;
      while (i < bytes.length) {
        if (left > 0) {
          final n = left < bytes.length - i ? left : bytes.length - i;
          zip?.addSlice(bytes, i, i + n, false);
          left -= n;
          i += n;
          if (left == 0) await close();
        } else if (pad > 0) {
          final n = pad < bytes.length - i ? pad : bytes.length - i;
          pad -= n;
          i += n;
        } else {
          final n = 512 - inHead < bytes.length - i ? 512 - inHead : bytes.length - i;
          head.setRange(inHead, inHead + n, bytes, i);
          inHead += n;
          i += n;
          if (inHead < 512) continue;
          inHead = 0;
          if (head[0] == 0) continue;
          String text(int a, int b) =>
              String.fromCharCodes(head.sublist(a, b).takeWhile((c) => c != 0)).trim();
          final path = text(0, 100), size = int.parse(text(124, 136), radix: 8);
          left = size;
          pad = (512 - size % 512) % 512;
          final file = head[156] == 0x30 || head[156] == 0;
          if (!file || size == 0 || !_name.hasMatch(path)) continue;
          name = '$path.gz';
          out.add(name!);
          final f = File('$to/$name.new');
          await f.parent.create(recursive: true);
          sink = f.openWrite();
          zip = pack.encoder.startChunkedConversion(_Pipe(sink!));
        }
      }
      // Lets the disk keep up, or the whole area would wait in memory.
      await sink?.flush();
    }
    if (left > 0 || out.isEmpty) throw const FormatException('archive');
    return out;
  }
}

class _Pipe implements Sink<List<int>> {
  _Pipe(this._to);
  final IOSink _to;
  @override
  void add(List<int> data) => _to.add(data);
  @override
  void close() {}
}
