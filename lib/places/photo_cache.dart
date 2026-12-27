library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;

import 'street_photos.dart';

class PhotoCache {
  PhotoCache._();
  static final PhotoCache I = PhotoCache._();

  static const _ua = {
    'User-Agent':
        'Navigo/6.1 (https://github.com/navigo-navigator/navigo; '
        'navigo-navigator@users.noreply.github.com)',
  };

  /// url → bytes of the CURRENT session (instant re-shows).
  final Map<String, Uint8List> _mem = {};
  int _held = 0;
  static const _maxHeld = 48 * 1024 * 1024;

  void _hold(String url, Uint8List b) {
    _held -= _mem.remove(url)?.lengthInBytes ?? 0;
    _mem[url] = b;
    _held += b.lengthInBytes;
    while (_held > _maxHeld && _mem.length > 1) {
      _held -= _mem.remove(_mem.keys.first)!.lengthInBytes;
    }
  }

  /// url → in-flight download (dedupes parallel requests of one carousel).
  final Map<String, Future<Uint8List?>> _busy = {};

  Directory? _dir;
  bool _dirTried = false;

  /// Android sets TMPDIR to the app-private cache dir — a proper cache
  /// location with zero plugins involved (the OS may wipe it anytime,
  /// which is fine: this IS a cache).
  Future<Directory?> _cacheDir() async {
    if (_dirTried) return _dir;
    _dirTried = true;
    try {
      final d = Directory('${Directory.systemTemp.path}/photocache');
      if (!d.existsSync()) d.createSync(recursive: true);
      _dir = d;
    } catch (_) {}
    return _dir;
  }

  String? _fileFor(String url) {
    final d = _dir;
    if (d == null) return null;
    // Stable, filesystem-safe key.
    final bytes = utf8.encode(url);
    var h = 0x811c9dc5;
    for (final b in bytes) {
      h ^= b;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return '${d.path}/img_${h.toRadixString(16)}.jpg';
  }

  /// The one entry point: bytes for [url] or null (→ the caller DROPS the
  /// photo; nothing broken is ever rendered).
  static bool _looksLikeImage(Uint8List b) {
    if (b.length < 12) return false;
    if (b[0] == 0xFF && b[1] == 0xD8) return true;
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return true;
    return b[0] == 0x52 && b[1] == 0x49 && b[8] == 0x57 && b[9] == 0x45;
  }

  /// Emblems, stamps and strips are no photographs.
  static Future<bool> worthy(Uint8List b) async {
    try {
      final d = await ui.ImageDescriptor.encoded(
          await ui.ImmutableBuffer.fromUint8List(b));
      final w = d.width, h = d.height;
      d.dispose();
      return w >= 300 && h >= 200 && w < h * 3.2 && h < w * 2.6;
    } catch (_) {
      return false;
    }
  }

  Future<Uint8List?> get(String url, {bool fresh = false}) {
    final hit = _mem[url];
    if (hit != null) return Future<Uint8List?>.value(hit);
    if (fresh) return _load(url);
    return _busy.putIfAbsent(url, () => _load(url)).whenComplete(() {
      _busy.remove(url);
    });
  }

  Future<Uint8List?> _load(String url) async {
    // 1 ── disk cache.
    await _cacheDir();
    final path = _fileFor(url);
    if (path != null) {
      try {
        final f = File(path);
        if (f.existsSync()) {
          final bytes = await f.readAsBytes();
          if (bytes.lengthInBytes > 512) {
            _hold(url, bytes);
            // What is looked at stays longest.
            unawaited(f.setLastModified(DateTime.now()).catchError((_) {}));
            return bytes;
          }
          f.deleteSync();
        }
      } catch (_) {}
    }
    // 2 ── network (8 s, image content only).
    Uint8List? bytes = StreetPhotos.isStreet(url)
        ? await StreetPhotos.renderTiles(url)
        : null;
    if (bytes != null) {
      _hold(url, bytes);
      if (path != null) {
        try {
          await File(path).writeAsBytes(bytes, flush: false);
        } catch (_) {}
      }
      return bytes;
    }
    try {
      final res = await http
          .get(Uri.parse(StreetPhotos.fetchUrl(url)), headers: _ua)
          .timeout(const Duration(seconds: 8));
      final type = res.headers['content-type'] ?? '';
      if (res.statusCode == 200 &&
          res.bodyBytes.lengthInBytes > 512 &&
          (type.isEmpty ||
              type.startsWith('image/') ||
              _looksLikeImage(res.bodyBytes))) {
        bytes = res.bodyBytes;
      }
    } catch (_) {
      return null;
    }
    if (bytes == null) return null;
    bytes = await StreetPhotos.transform(url, bytes);
    if (bytes == null) return null;
    // 3 ── store.
    _hold(url, bytes);
    if (path != null) {
      try {
        await File(path).writeAsBytes(bytes, flush: false);
      } catch (_) {}
    }
    return bytes;
  }

  /// LRU-ish disk cap — call once per app start. 256 MB.
  Future<void> prune() async {
    try {
      final d = await _cacheDir();
      if (d == null || !d.existsSync()) return;
      final files = d
          .listSync()
          .whereType<File>()
          .map((f) {
            try {
              return (f, f.lastModifiedSync());
            } catch (_) {
              return (f, DateTime.fromMillisecondsSinceEpoch(0));
            }
          })
          .toList()
        ..sort((a, b) => a.$2.compareTo(b.$2));
      var total = 0;
      for (final (f, _) in files) {
        try {
          total += f.lengthSync();
        } catch (_) {}
      }
      const cap = 256 * 1024 * 1024;
      for (final (f, _) in files) {
        if (total <= cap) break;
        try {
          final len = f.lengthSync();
          f.deleteSync();
          total -= len;
        } catch (_) {}
      }
    } catch (_) {}
  }
}
