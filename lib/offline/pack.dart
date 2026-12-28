/// Street details, lines, places, limits and cameras of a region in one
/// file: what the app would otherwise ask servers for, tile by tile.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../core/dlog.dart';
import '../map/transit_net.dart' show TransitNet;

/// `NVP1`, the length of the index, the index, then every tile, each
/// deflated on its own with the phrases its kind has in common. An index
/// entry is `[from, length]`, or 0 for a tile that is known to be empty.
class PackFile {
  PackFile._(this._file, this.made, this._start, this._index, this._phrases);
  final File _file;
  final DateTime made;
  final int _start;
  final Map<String, Map<String, dynamic>> _index;
  final Map<String, Uint8List> _phrases;
  RandomAccessFile? _open;
  Future<void> _turn = Future.value();

  static const magic = 'NVP1';

  static Future<PackFile> read(File f) async {
    final r = await f.open();
    try {
      final head = await r.read(8);
      if (ascii.decode(head.sublist(0, 4)) != magic) {
        throw const FormatException('not a pack');
      }
      final n = ByteData.sublistView(head).getUint32(4);
      final raw = await r.read(n);
      final j = await Isolate.run(() =>
          jsonDecode(utf8.decode(zlib.decode(raw))) as Map<String, dynamic>);
      return PackFile._(f, DateTime.parse(j['made'] as String), 8 + n,
          (j['k'] as Map).cast(), {
        for (final e in (j['d'] as Map).entries)
          e.key as String: base64Decode(e.value as String),
      });
    } finally {
      await r.close();
    }
  }

  static Uint8List write(String made, Map<String, Map<String, String>> kinds) {
    final data = BytesBuilder(copy: false), index = <String, dynamic>{};
    final squeeze = ZLibCodec(level: 9), phrases = <String, String>{};
    for (final MapEntry(key: kind, value: tiles) in kinds.entries) {
      final own = index[kind] = <String, dynamic>{};
      final common = _common(tiles.values);
      phrases[kind] = base64Encode(common);
      final tight = ZLibCodec(level: 9, dictionary: common);
      for (final MapEntry(:key, value: text) in tiles.entries) {
        if (text.isEmpty) {
          own[key] = 0;
          continue;
        }
        final b = tight.encode(utf8.encode(text));
        own[key] = [data.length, b.length];
        data.add(b);
      }
    }
    final head = squeeze.encode(utf8.encode(jsonEncode({'made': made, 'k': index, 'd': phrases})));
    return (BytesBuilder()
          ..add(ascii.encode(magic))
          ..add((ByteData(4)..setUint32(0, head.length)).buffer.asUint8List())
          ..add(head)
          ..add(data.takeBytes()))
        .takeBytes();
  }

  /// Pieces of tiles from all over the region, the usual words among them.
  static Uint8List _common(Iterable<String> tiles) {
    final full = [for (final t in tiles) if (t.length > 200) t];
    if (full.isEmpty) return Uint8List.fromList(utf8.encode('[]'));
    const pieces = 40, room = 32000;
    final out = BytesBuilder();
    for (var i = 0; i < pieces; i++) {
      final t = full[i * full.length ~/ pieces], n = room ~/ pieces;
      final from = math.max(0, t.length ~/ 2 - n ~/ 2);
      out.add(utf8.encode(t.substring(from, math.min(t.length, from + n))));
    }
    final all = out.takeBytes();
    return all.length > room ? all.sublist(all.length - room) : all;
  }

  Iterable<String> keys(String kind) => _index[kind]?.keys ?? const [];

  bool has(String kind, String key) => _index[kind]?.containsKey(key) ?? false;

  static Future<String> _away(Uint8List raw, Uint8List words) =>
      Isolate.run(() => _plain(raw, words));

  static String _plain(Uint8List raw, Uint8List words) =>
      utf8.decode(ZLibCodec(dictionary: words).decode(raw));

  /// The tile as text, empty for one without anything, null if unknown.
  Future<String?> text(String kind, String key) async {
    final at = _index[kind]?[key];
    if (at == null) return null;
    if (at is! List) return '';
    final from = _start + (at[0] as int), n = at[1] as int;
    late Uint8List raw;
    // One reader, so one read after another.
    final job = _turn.then((_) async {
      final f = _open ??= await _file.open();
      await f.setPosition(from);
      raw = await f.read(n);
    });
    _turn = job.catchError((_) {});
    await job;
    final words = _phrases[kind]!;
    return n > 20000 ? _away(raw, words) : _plain(raw, words);
  }
}

class RegionPacks {
  RegionPacks._();
  static final RegionPacks I = RegionPacks._();

  static const _bundled = <String>[];

  final List<PackFile> _all = [];
  Future<void>? _loading;

  Future<void> load() => _loading ??= _load();

  /// For tests: this pack or none in place of the bundled ones.
  void use([PackFile? p]) {
    _loading = Future.value();
    if (p != null) _all.add(p);
  }

  Future<void> _load() async {
    try {
      final dir = await Directory(
              '${(await getApplicationSupportDirectory()).path}/packs')
          .create(recursive: true);
      for (final name in _bundled) {
        final made = (await rootBundle.loadString('assets/packs/$name.txt')).trim();
        final file = File('${dir.path}/$name-$made.pack');
        if (!await file.exists()) {
          final b = await rootBundle.load('assets/packs/$name.pack');
          final part = File('${file.path}.part');
          await part.writeAsBytes(
              b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes));
          await for (final f in dir.list()) {
            final old = f.uri.pathSegments.last;
            if (old.startsWith('$name-') && old.endsWith('.pack')) await f.delete();
          }
          await part.rename(file.path);
        }
        _all.add(await PackFile.read(file));
      }
      DLog.w('pack', 'ready ${_all.length}');
    } catch (e) {
      DLog.w('pack', 'not ready $e');
    }
  }

  /// Bytes on the phone.
  Future<int> get bytes async {
    await load();
    var n = 0;
    for (final p in _all) {
      n += await p._file.length();
    }
    return n;
  }

  Future<String?> text(String kind, String key) async {
    await load();
    for (final p in _all) {
      if (!p.has(kind, key)) continue;
      try {
        return await p.text(kind, key);
      } catch (e) {
        DLog.w('pack', '$kind $key $e');
      }
    }
    return null;
  }

  static const zoom = 13;

  /// The tiles of [zoom] within [metres] of [points].
  static Set<(int, int)> tilesNear(Iterable<(double, double)> points, double metres) {
    final out = <(int, int)>{};
    for (final (lat, lon) in points) {
      final dy = metres / 111320;
      final dx = dy / math.cos(lat * math.pi / 180);
      final a = TransitNet.tileOf(lat + dy, lon - dx, zoom);
      final b = TransitNet.tileOf(lat - dy, lon + dx, zoom);
      for (var x = a.$1; x <= b.$1; x++) {
        for (var y = a.$2; y <= b.$2; y++) {
          out.add((x, y));
        }
      }
    }
    return out;
  }

  /// The rows of one [kind] in [tiles], or null unless every tile is known.
  Future<List<dynamic>?> rows(String kind, Iterable<(int, int)> tiles) async {
    await load();
    final keys = [for (final t in tiles) '${t.$1}_${t.$2}'];
    if (keys.any((k) => !_all.any((p) => p.has(kind, k)))) return null;
    final parts = <String>[];
    for (final k in keys) {
      final t = await text(kind, k);
      if (t == null) return null;
      if (t.isNotEmpty) parts.add(t);
    }
    return _join(parts);
  }

  static Future<List<dynamic>> _join(List<String> parts) =>
      Isolate.run(() => [for (final p in parts) ...jsonDecode(p) as List]);
}
