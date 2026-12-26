/// The picture a place chose for links to its own website.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/dlog.dart';
import 'place_store.dart';

class SitePicture {
  SitePicture({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  static const _maxBytes = 300 * 1024;

  /// These sites show their own emblem, not the place.
  static final _shared = RegExp(
    r'(facebook|instagram|google|tripadvisor|linktr|booking|ubereats|deliveroo|thefork)\.',
  );

  Future<String?> of(String site) async {
    final url = Uri.tryParse(site.startsWith('http') ? site : 'https://$site');
    if (url == null || url.host.isEmpty || _shared.hasMatch(url.host)) {
      return null;
    }
    final key = 'i|$url';
    final kept = PlaceStore.get(key, age: const Duration(days: 30));
    if (kept is String) return kept.isEmpty ? null : kept;
    try {
      final req = http.Request('GET', url)
        ..headers['User-Agent'] = 'Mozilla/5.0 (Linux; Android) nav/1.0';
      final res = await _client.send(req).timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return null;
      final bytes = <int>[];
      await for (final part
          in res.stream.timeout(const Duration(seconds: 5))) {
        bytes.addAll(part);
        if (bytes.length > _maxBytes) break;
      }
      final found = pick(utf8.decode(bytes, allowMalformed: true), url);
      PlaceStore.put(key, found ?? '');
      return found;
    } catch (e) {
      DLog.w('place', 'site picture ${e.runtimeType}');
      return null;
    }
  }

  static String? pick(String html, Uri base) {
    for (final tag in RegExp('<meta[^>]+>', caseSensitive: false)
        .allMatches(html)
        .map((m) => m[0]!)) {
      String? attr(String name) => RegExp(
            '$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')',
            caseSensitive: false,
          ).firstMatch(tag).let((m) => m[1] ?? m[2]);
      final what = attr('property') ?? attr('name');
      if (what != 'og:image' &&
          what != 'og:image:secure_url' &&
          what != 'twitter:image') {
        continue;
      }
      final raw = attr('content')?.replaceAll('&amp;', '&').trim() ?? '';
      if (raw.isEmpty) continue;
      final Uri u;
      try {
        u = base.resolve(raw);
      } catch (_) {
        continue;
      }
      final path = u.path.toLowerCase();
      if (RegExp(r'logo|favicon|icon|placeholder|\.svg$|\.gif$')
          .hasMatch(path)) {
        continue;
      }
      return u.toString();
    }
    return null;
  }
}

extension on RegExpMatch? {
  String? let(String? Function(RegExpMatch m) f) {
    final m = this;
    return m == null ? null : f(m);
  }
}
