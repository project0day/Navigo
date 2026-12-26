import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Answers about places kept on the phone between launches. Small files read
/// in one go, so a card seen before opens complete.
class PlaceStore {
  PlaceStore._();

  static const _keep = Duration(days: 60);
  static const _maxFiles = 1500;

  static Directory? _dir;

  /// Until this is called nothing is kept.
  static Future<void> open([Directory? at]) async {
    try {
      final d = at ??
          Directory('${(await getApplicationCacheDirectory()).path}/places');
      await d.create(recursive: true);
      _dir = d;
      await _prune(d);
    } catch (_) {}
  }

  static void close() => _dir = null;

  static File? _file(String key) {
    final d = _dir;
    if (d == null) return null;
    var a = 0x811c9dc5, b = 0x1b873593;
    for (final c in utf8.encode(key)) {
      a = ((a ^ c) * 0x01000193) & 0xFFFFFFFF;
      b = ((b ^ c) * 0x01000197) & 0xFFFFFFFF;
    }
    return File('${d.path}/${a.toRadixString(16)}_${b.toRadixString(16)}');
  }

  static Object? get(String key, {Duration age = const Duration(days: 7)}) {
    try {
      final f = _file(key);
      if (f == null || !f.existsSync()) return null;
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      if (j['k'] != key) return null;
      final at = DateTime.fromMillisecondsSinceEpoch(j['t'] as int);
      return DateTime.now().difference(at) > age ? null : j['v'];
    } catch (_) {
      return null;
    }
  }

  static void put(String key, Object value) {
    try {
      _file(key)?.writeAsStringSync(jsonEncode({
        'k': key,
        't': DateTime.now().millisecondsSinceEpoch,
        'v': value,
      }));
    } catch (_) {}
  }

  static Future<void> _prune(Directory d) async {
    final now = DateTime.now();
    final left = <(File, DateTime)>[];
    await for (final f in d.list()) {
      if (f is! File) continue;
      final at = (await f.stat()).modified;
      if (now.difference(at) > _keep) {
        await f.delete();
      } else {
        left.add((f, at));
      }
    }
    if (left.length <= _maxFiles) return;
    left.sort((a, b) => a.$2.compareTo(b.$2));
    for (final (f, _) in left.take(left.length - _maxFiles)) {
      await f.delete();
    }
  }
}
