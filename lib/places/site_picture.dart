/// The pictures a place offers for links to its own website.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/dlog.dart';
import 'place_store.dart';

class SitePicture {
  SitePicture({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  static const _maxBytes = 450 * 1024;

  /// These sites show their own emblem, not the place.
  static final _shared = RegExp(
    r'(facebook|instagram|google|tripadvisor|linktr|booking|ubereats|deliveroo|thefork)\.',
  );

  Future<List<String>> of(String site) async {
    final url = Uri.tryParse(site.startsWith('http') ? site : 'https://$site');
    if (url == null || url.host.isEmpty || _shared.hasMatch(url.host)) {
      return const [];
    }
    final key = 'i2|$url';
    final kept = PlaceStore.get(key, age: const Duration(days: 30));
    if (kept is List) return kept.cast<String>();
    try {
      final req = http.Request('GET', url)
        ..headers['User-Agent'] = 'Mozilla/5.0 (Linux; Android) nav/1.0';
      final res = await _client.send(req).timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return const [];
      final bytes = <int>[];
      await for (final part
          in res.stream.timeout(const Duration(seconds: 5))) {
        bytes.addAll(part);
        if (bytes.length > _maxBytes) break;
      }
      final found = pick(utf8.decode(bytes, allowMalformed: true), url);
      PlaceStore.put(key, found);
      return found;
    } catch (e) {
      DLog.w('place', 'site picture ${e.runtimeType}');
      return const [];
    }
  }

  static final _emblem =
      RegExp(r'logo|favicon|icon|placeholder|avatar|\.svg$|\.gif$');
  static final _sized = RegExp(r'-\d+x\d+(?=\.\w+$)');
  static final _data = RegExp(
    r'<script[^>]+ld\+json[^>]*>(.*?)</script>',
    caseSensitive: false,
    dotAll: true,
  );

  /// The preview pictures first, then those of the machine-readable card.
  static List<String> pick(String html, Uri base) {
    final out = <String, String>{};
    void add(String raw) {
      if (raw.isEmpty || out.length >= 8) return;
      final Uri u;
      try {
        u = base.resolve(raw.trim());
      } catch (_) {
        return;
      }
      if (!u.scheme.startsWith('http')) return;
      final path = u.path.toLowerCase();
      if (_emblem.hasMatch(path)) return;
      out.putIfAbsent(path.replaceFirst(_sized, ''), u.toString);
    }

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
      add(attr('content')?.replaceAll('&amp;', '&') ?? '');
    }
    for (final m in _data.allMatches(html)) {
      try {
        _walk(jsonDecode(m[1]!.trim()), false, add);
      } catch (_) {}
    }
    return out.values.toList();
  }

  /// Goods, people and news of the site are not pictures of the place.
  static final _other = RegExp(r'Product|Person|Article|Posting|Review|Offer');

  static void _walk(Object? o, bool picture, void Function(String) add) {
    if (o is String) {
      if (picture) add(o);
    } else if (o is List) {
      for (final v in o) {
        _walk(v, picture, add);
      }
    } else if (o is Map) {
      if (_other.hasMatch('${o['@type']}')) return;
      if (picture) {
        final u = o['contentUrl'] ?? o['url'];
        if (u is String) add(u);
        return;
      }
      for (final e in o.entries) {
        _walk(e.value, e.key == 'image' || e.key == 'photo', add);
      }
    }
  }
}

extension on RegExpMatch? {
  String? let(String? Function(RegExpMatch m) f) {
    final m = this;
    return m == null ? null : f(m);
  }
}
