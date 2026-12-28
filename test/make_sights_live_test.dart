import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/sights.dart';
import 'package:navigo/map/transit_net.dart';
import 'package:navigo/offline/pack.dart';

/// Asks for the sights of every tile of the pack IN, one question after
/// another, and adds them to the lines of OUT.
void main() {
  test('sights', () async {
    final env = Platform.environment;
    final pack = await PackFile.read(File(env['IN']!));
    final out = File(env['OUT']!);
    final had = out.existsSync()
        ? {for (final l in out.readAsLinesSync()) (jsonDecode(l) as Map)['key'] as String}
        : <String>{};
    Future<List<Map<String, dynamic>>> ask(String q) async {
      for (var i = 0;; i++) {
        final client = HttpClient();
        try {
          final req = await client.postUrl(Uri.parse('https://query.wikidata.org/sparql'));
          req.headers
            ..set('User-Agent', 'nav/1.0')
            ..set('Accept', 'application/sparql-results+json')
            ..set('Content-Type', 'application/x-www-form-urlencoded');
          req.write('query=${Uri.encodeQueryComponent(q)}');
          final res = await req.close().timeout(const Duration(seconds: 60));
          final body = await res.transform(utf8.decoder).join();
          if (res.statusCode == 200) {
            return ((jsonDecode(body) as Map)['results']['bindings'] as List).cast();
          }
          // ignore: avoid_print
          print('http ${res.statusCode}');
          if (i == 2) throw HttpException('${res.statusCode}');
          final wait = int.tryParse(res.headers.value('retry-after') ?? '') ?? 30;
          await Future<void>.delayed(Duration(seconds: wait.clamp(10, 120)));
        } finally {
          client.close(force: true);
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
    }

    String v(Map<String, dynamic> r, String k) => '${(r[k] as Map?)?['value'] ?? ''}';
    var n = 0;
    for (final key in pack.keys('land')) {
      if (had.contains('${key}_fr')) continue;
      final [x, y] = key.split('_').map(int.parse).toList();
      final (s, w, no, e) = TransitNet.boxOf(x, y, Sights.zoom);
      final fame = <String, (int, double, double)>{};
      for (final r in await ask(Sights.boxQuery(s, w, no, e))) {
        final at = RegExp(r'Point\((\S+) (\S+)\)').firstMatch(v(r, 'c'));
        if (at == null) continue;
        fame.putIfAbsent(v(r, 'i').split('/').last,
            () => (int.parse(v(r, 'k')), double.parse(at[2]!), double.parse(at[1]!)));
      }
      for (final lang in const ['ru', 'en', 'fr']) {
        final got = fame.isEmpty
            ? const <Sight>[]
            : Sights.parse(await ask(Sights.factQuery(fame.keys, lang)), fame);
        if (lang == 'ru') n += got.length;
        out.writeAsStringSync(
            '${jsonEncode({'k': 'sights', 'key': '${key}_$lang', 't': jsonEncode(got)})}\n',
            mode: FileMode.append);
      }
      // ignore: avoid_print
      print('$key near=${fame.length} all=$n');
    }
    // ignore: avoid_print
    print('done $n');
  }, timeout: const Timeout(Duration(minutes: 40)));
}
