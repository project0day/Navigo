/// Who took a picture and under which licence it may be shown.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/dlog.dart';
import 'photo_cache.dart';

class PhotoCredit {
  const PhotoCredit(this.author, this.licence, this.page);
  final String author, licence;

  /// The page of the picture, with the full terms.
  final String page;

  String get line =>
      [author, licence].where((s) => s.isNotEmpty).join(', ');
}

class PhotoCredits {
  PhotoCredits._();
  static final PhotoCredits I = PhotoCredits._();

  final Map<String, PhotoCredit> _have = {};
  final Set<String> _asked = {};

  static final _upload = RegExp(
      r'upload\.wikimedia\.org/wikipedia/([^/]+)/(?:thumb/)?[0-9a-f]/[0-9a-f]{2}/([^/?]+)');
  static final _named = RegExp(
      r'commons\.wikimedia\.org/wiki/Special:(?:FilePath|Redirect/file)/([^?]+)');

  /// The wiki that holds the file and the name of the file.
  static (String, String)? fileOf(String url) {
    final u = _upload.firstMatch(url), n = _named.firstMatch(url);
    final raw = u?[2] ?? n?[1];
    if (raw == null) return null;
    var name = raw;
    try {
      name = Uri.decodeComponent(raw);
    } catch (_) {}
    final wiki = u == null || u[1] == 'commons'
        ? 'commons.wikimedia.org'
        : '${u[1]}.wikipedia.org';
    return (wiki, name.replaceAll('_', ' '));
  }

  static String _page(String wiki, String name) =>
      'https://$wiki/wiki/File:${Uri.encodeComponent(name.replaceAll(' ', '_'))}';

  /// What is known of [url] by now: at least where it comes from.
  PhotoCredit of(String url) {
    final f = fileOf(url);
    if (f == null) {
      final host = Uri.tryParse(url)?.host ?? '';
      return PhotoCredit(
          host.replaceFirst('www.', ''), '', host.isEmpty ? '' : 'https://$host');
    }
    return _have['${f.$1}|${f.$2}'] ??
        PhotoCredit('Wikimedia Commons', '', _page(f.$1, f.$2));
  }

  /// Asks for the authors of [urls], fifty in one go. True when there is news.
  Future<bool> ask(Iterable<String> urls) async {
    final byWiki = <String, Set<String>>{};
    for (final u in urls) {
      final f = fileOf(u);
      if (f != null && !_asked.contains('${f.$1}|${f.$2}')) {
        (byWiki[f.$1] ??= {}).add(f.$2);
      }
    }
    var news = false;
    for (final MapEntry(key: wiki, value: names) in byWiki.entries) {
      final part = names.take(50).toList();
      _asked.addAll(part.map((n) => '$wiki|$n'));
      try {
        final r = await http
            .get(
                Uri.https(wiki, '/w/api.php', {
                  'action': 'query',
                  'format': 'json',
                  'titles': part.map((n) => 'File:$n').join('|'),
                  'prop': 'imageinfo',
                  'iiprop': 'extmetadata',
                  'iiextmetadatafilter': 'Artist|LicenseShortName',
                }),
                headers: PhotoCache.ua)
            .timeout(const Duration(seconds: 8));
        if (r.statusCode != 200) throw Exception(r.statusCode);
        final got = read(jsonDecode(utf8.decode(r.bodyBytes)) as Map, wiki);
        _have.addAll(got);
        news = news || got.isNotEmpty;
      } catch (e) {
        _asked.removeAll(part.map((n) => '$wiki|$n'));
        DLog.w('photo', 'credits $e');
      }
    }
    return news;
  }

  static Map<String, PhotoCredit> read(Map body, String wiki) {
    final out = <String, PhotoCredit>{};
    final pages = (body['query'] as Map?)?['pages'];
    for (final p in pages is Map ? pages.values : const []) {
      final m = ((p as Map)['imageinfo'] as List?)?.firstOrNull;
      final meta = m is Map ? m['extmetadata'] : null;
      if (meta is! Map) continue;
      final name = '${p['title']}'.split(':').skip(1).join(':');
      out['$wiki|$name'] = PhotoCredit(
        plain('${(meta['Artist'] as Map?)?['value'] ?? ''}'),
        plain('${(meta['LicenseShortName'] as Map?)?['value'] ?? ''}'),
        _page(wiki, name),
      );
    }
    return out;
  }

  static const _marks = {
    '&amp;': '&', '&quot;': '"', '&#39;': "'", '&#039;': "'", '&nbsp;': ' ',
    '&#160;': ' ', '&lt;': '<', '&gt;': '>',
  };

  /// Text of a piece of a page, short enough for one line.
  static String plain(String html) {
    var s = html
        .replaceAll(RegExp(r'<(style|script)[^>]*>.*?</\1>', dotAll: true), '')
        .replaceAll(RegExp(r'<[^>]*>'), ' ');
    _marks.forEach((k, v) => s = s.replaceAll(k, v));
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.length > 70 ? '${s.substring(0, 69).trimRight()}…' : s;
  }
}
