/// French addresses kept on the device: the open national register, one file
/// per département, packed so that a search needs no network.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/geo_math.dart';
import '../places/place_sources.dart';
import '../places/search_text.dart';

/// Bytes of one house number: number, suffix, offset from the street.
const _row = 7;

class _Street {
  _Street(this.name, this.code, this.city, this.lat, this.lon, this.from,
      this.count)
      : words = fold('$name $code $city').split(' ');
  final String name, code, city;
  final double lat, lon;
  final int from, count;
  final List<String> words;
  late final int own = fold(name).split(' ').length;
}

class _Book {
  _Book(this.streets, this.suffixes, this.numbers);
  final List<_Street> streets;
  final List<String> suffixes;
  final File numbers;
}

class AddressBook extends ChangeNotifier {
  AddressBook({http.Client? client, Directory? dir})
      : _client = client ?? http.Client(),
        _dir = dir;

  static final AddressBook I = AddressBook();

  final http.Client _client;
  Directory? _dir;
  final Map<String, _Book> _books = {};

  /// Code to name and size of what is installed.
  final Map<String, (String, int)> installed = {};

  /// Share that has arrived; 1 while the file is being packed.
  final Map<String, double> busy = {};
  Future<void>? _loading;

  static const _base =
      'https://adresse.data.gouv.fr/data/ban/adresses/latest/csv';

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final dir = _dir ??= Directory(
        '${(await getApplicationSupportDirectory()).path}/addresses');
    await dir.create(recursive: true);
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith('.idx')) continue;
      final code = f.uri.pathSegments.last.split('.').first;
      final head = await f
          .openRead()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first;
      final bin = File('${dir.path}/$code.bin');
      if (!await bin.exists()) continue;
      installed[code] = (
        head.split('\t').first,
        await f.length() + await bin.length(),
      );
    }
    notifyListeners();
  }

  /// Every département: code and name.
  Future<List<(String, String)>> departments() async {
    final r = await _client
        .get(Uri.https('geo.api.gouv.fr', '/departements'))
        .timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
    return [
      for (final d in (jsonDecode(utf8.decode(r.bodyBytes)) as List).cast<Map>())
        ('${d['code']}', '${d['nom']}'),
    ];
  }

  Future<int> size(String code) async {
    final r = await _client
        .head(Uri.parse('$_base/adresses-$code.csv.gz'))
        .timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
    return int.parse(r.headers['content-length'] ?? '0');
  }

  Future<void> download(String code, String name) async {
    await load();
    if (busy.containsKey(code)) return;
    busy[code] = 0;
    notifyListeners();
    final part = File('${_dir!.path}/$code.part');
    final watch = Stopwatch()..start();
    try {
      final res = await _client
          .send(http.Request('GET', Uri.parse('$_base/adresses-$code.csv.gz')))
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final all = res.contentLength ?? 0;
      var got = 0, shown = 0;
      final out = part.openWrite();
      try {
        await for (final chunk
            in res.stream.timeout(const Duration(seconds: 30))) {
          out.add(chunk);
          got += chunk.length;
          if (all > 0 && got - shown > all / 100) {
            shown = got;
            busy[code] = math.min(0.99, got / all);
            notifyListeners();
          }
        }
      } finally {
        await out.close();
      }
      if (all > 0 && got != all) throw const HttpException('incomplete file');
      busy[code] = 1;
      notifyListeners();
      final dir = _dir!.path;
      final n = await _pack(part.path, '$dir/$code', name);
      _books.remove(code);
      installed[code] = (
        name,
        await File('$dir/$code.idx').length() +
            await File('$dir/$code.bin').length(),
      );
      DLog.w('addr', '$code $n numbers in ${watch.elapsed.inSeconds}s');
    } finally {
      if (await part.exists()) await part.delete();
      busy.remove(code);
      notifyListeners();
    }
  }

  static Future<int> _pack(String from, String to, String name) =>
      Isolate.run(() => packAddresses(from, to, name));

  Future<void> remove(String code) async {
    await load();
    _books.remove(code);
    installed.remove(code);
    for (final e in ['idx', 'bin']) {
      final f = File('${_dir!.path}/$code.$e');
      if (await f.exists()) await f.delete();
    }
    notifyListeners();
  }

  Future<_Book> _open(String code) async {
    final known = _books[code];
    if (known != null) return known;
    final path = '${_dir!.path}/$code';
    final (streets, suffixes) = await _read('$path.idx');
    return _books[code] = _Book(streets, suffixes, File('$path.bin'));
  }

  static Future<(List<_Street>, List<String>)> _read(String path) =>
      Isolate.run(() {
        final lines = File(path).readAsLinesSync();
        return (
          [
            for (final l in lines.skip(1))
              if (l.split('\t') case [
                final name, final code, final city, final lat, final lon,
                final from, final count,
              ])
                _Street(name, code, city, double.parse(lat), double.parse(lon),
                    int.parse(from), int.parse(count)),
          ],
          lines.first.split('\t').skip(1).toList(),
        );
      });

  /// Never throws; empty when nothing is installed.
  Future<List<Found>> find(String q, {LuxCam? near, int max = 8}) async {
    try {
      await load();
      if (installed.isEmpty) return const [];
      final out = <(double, Found)>[];
      for (final code in installed.keys.toList()) {
        out.addAll(await _find(await _open(code), q, near, max));
      }
      out.sort((a, b) => b.$1.compareTo(a.$1));
      return [for (final (_, f) in out.take(max)) f];
    } catch (e) {
      DLog.w('addr', 'find $e');
      return const [];
    }
  }

  static final _number =
      RegExp(r'^\s*(\d{1,4})\s*(bis|ter|quater|[a-d])?(?=[\s,])', caseSensitive: false);

  static Future<List<(double, Found)>> _find(
      _Book book, String q, LuxCam? near, int max) async {
    final n = _number.firstMatch(q);
    final words = tokens(n == null ? q : q.substring(n.end));
    if (words.isEmpty || words.join().length < 3) return const [];
    final best = <(double, _Street)>[];
    for (final s in book.streets) {
      var own = 0, all = true, exact = 0;
      for (final w in words) {
        var at = -1;
        for (var i = 0; i < s.words.length; i++) {
          if (s.words[i].startsWith(w)) {
            at = i;
            if (s.words[i].length == w.length) exact++;
            break;
          }
        }
        if (at < 0) {
          all = false;
          break;
        }
        if (at < s.own) own++;
      }
      if (!all || own == 0) continue;
      final km = near == null
          ? 0.0
          : distanceM(near.lat, near.lon, s.lat, s.lon) / 1000;
      best.add((
        own / s.own + exact * 0.25 - math.min(1.0, km / 60),
        s,
      ));
    }
    best.sort((a, b) => b.$1.compareTo(a.$1));
    final out = <(double, Found)>[];
    for (final (score, s) in best.take(max)) {
      final house = n == null
          ? null
          : await _house(book, s, int.parse(n[1]!), (n[2] ?? '').toLowerCase());
      out.add((
        score + (house == null ? 0 : 0.3),
        Found(
          LuxPlace(
            name: house == null ? s.name : '${house.$1} ${s.name}',
            subtitle: '${s.code} ${s.city}',
            lat: house?.$2 ?? s.lat,
            lon: house?.$3 ?? s.lon,
            category: house == null ? 'street' : null,
          ),
          prior: house == null ? 0.25 : 0.5,
          rank: out.length,
        ),
      ));
    }
    return out;
  }

  static Future<(String, double, double)?> _house(
      _Book book, _Street s, int number, String suffix) async {
    final f = await book.numbers.open();
    final Uint8List raw;
    try {
      await f.setPosition(s.from * _row);
      raw = await f.read(s.count * _row);
    } finally {
      await f.close();
    }
    final b = ByteData.sublistView(raw);
    (String, double, double)? plain;
    for (var i = 0; i + _row <= raw.length; i += _row) {
      if (b.getUint16(i) != number) continue;
      final rep = book.suffixes[b.getUint8(i + 2)];
      final hit = (
        rep.isEmpty ? '$number' : '$number $rep',
        s.lat + b.getInt16(i + 3) / 1e5,
        s.lon + b.getInt16(i + 5) / 1e5,
      );
      if (rep == suffix || (suffix.length == 1 && rep.startsWith(suffix))) {
        return hit;
      }
      if (rep.isEmpty || plain == null) plain = hit;
    }
    return plain;
  }
}

class _Pack {
  _Pack(this.name, this.code, this.city, this.lat, this.lon);
  final String name, code, city;
  final double lat, lon;
  final BytesBuilder rows = BytesBuilder(copy: false);
  int count = 0;
}

/// Packs the register's file at [from] into `to.idx` and `to.bin`. Returns
/// how many house numbers it holds.
Future<int> packAddresses(String from, String to, String title) async {
  final streets = <String, _Pack>{};
  final suffixes = <String>[''];
  final lines = File(from)
      .openRead()
      .transform(gzip.decoder)
      .transform(utf8.decoder)
      .transform(const LineSplitter());
  List<int>? at;
  var total = 0;
  await for (final line in lines) {
    final c = line.split(';');
    if (at == null) {
      at = [
        for (final k in [
          'numero', 'rep', 'nom_voie', 'code_postal', 'code_insee',
          'nom_commune', 'lon', 'lat',
        ])
          c.indexOf(k),
      ];
      if (at.contains(-1)) throw const FormatException('unknown columns');
      continue;
    }
    if (c.length <= at.last) continue;
    final name = c[at[2]], insee = c[at[4]];
    final lon = double.tryParse(c[at[6]]), lat = double.tryParse(c[at[7]]);
    if (name.isEmpty || lat == null || lon == null) continue;
    // The hamlets of a commune may share street names, far apart.
    final s = streets['$insee|$name|${c[at[3]]}'] ??=
        _Pack(name, c[at[3]], c[at[5]], lat, lon);
    final n = int.tryParse(c[at[0]]) ?? 0;
    if (n <= 0 || n > 9999) continue;
    final dy = ((lat - s.lat) * 1e5).round(), dx = ((lon - s.lon) * 1e5).round();
    if (dx.abs() > 32000 || dy.abs() > 32000) continue;
    final rep = c[at[1]].toLowerCase();
    var r = suffixes.indexOf(rep);
    if (r < 0) {
      if (suffixes.length > 254) continue;
      r = suffixes.length;
      suffixes.add(rep);
    }
    s.rows.add((ByteData(_row)
          ..setUint16(0, n)
          ..setUint8(2, r)
          ..setInt16(3, dy)
          ..setInt16(5, dx))
        .buffer
        .asUint8List());
    s.count++;
    total++;
  }
  if (streets.isEmpty) throw const FormatException('no addresses');
  final bin = File('$to.bin').openWrite(), idx = File('$to.tmp').openWrite();
  idx.writeln([title, ...suffixes].join('\t'));
  var from0 = 0;
  for (final s in streets.values) {
    idx.writeln([
      s.name, s.code, s.city, s.lat.toStringAsFixed(6),
      s.lon.toStringAsFixed(6), from0, s.count,
    ].join('\t'));
    bin.add(s.rows.takeBytes());
    from0 += s.count;
  }
  await bin.close();
  await idx.close();
  await File('$to.tmp').rename('$to.idx');
  return total;
}
