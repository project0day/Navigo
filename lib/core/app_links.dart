/// Links and texts that other apps send to this one.
library;

import 'dart:io';

import 'package:flutter/services.dart';

import 'dlog.dart';
import 'shared_place.dart';

class AppLinks {
  static const _ch = MethodChannel('navigo/links');

  /// Returns the link that started the app, later ones go to [onLink].
  Future<String?> start(void Function(String link) onLink) async {
    _ch.setMethodCallHandler((c) async {
      if (c.method == 'open') onLink(c.arguments as String);
    });
    try {
      return await _ch.invokeMethod<String>('take');
    } catch (_) {
      return null;
    }
  }

  static Future<SharedPlace?> resolve(String raw) async {
    final here = SharedPlace.parse(raw);
    if (here != null && here.hasPoint) return here;
    var url = SharedPlace.shortLink(raw);
    if (url == null) return here;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      for (var hop = 0; hop < 5; hop++) {
        final req = await client.getUrl(url!)
          ..followRedirects = false;
        final res = await req.close().timeout(const Duration(seconds: 6));
        await res.drain<void>();
        final next = res.headers.value('location');
        if (next == null) break;
        url = url.resolve(next);
        final p = SharedPlace.parse('$url');
        if (p != null && p.hasPoint) {
          return SharedPlace(lat: p.lat, lon: p.lon, text: here?.text ?? '');
        }
      }
    } catch (e) {
      DLog.w('link', '$e');
    } finally {
      client.close(force: true);
    }
    return here;
  }
}
