import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../core/dlog.dart';
import '../offline/pack.dart';
import 'transit_net.dart';

/// A place people come to see. [fame] counts the languages that wrote of it.
class Sight {
  const Sight(this.id, this.name, this.lat, this.lon, this.fame, this.file);
  final String id, name, file;
  final double lat, lon;
  final int fame;

  List<Object> toJson() => [id, name, lat, lon, fame, file];

  static Sight read(List<dynamic> j) => Sight(
      j[0] as String,
      j[1] as String,
      (j[2] as num).toDouble(),
      (j[3] as num).toDouble(),
      (j[4] as num).toInt(),
      j[5] as String);

  /// Tile zoom it shows from; the first ones of a small town also from afar.
  double from(int rank) {
    final own = fame >= 85
        ? 11.0
        : fame >= 55
            ? 12.0
            : fame >= 38
                ? 13.0
                : fame >= 25
                    ? 14.0
                    : fame >= 14
                        ? 15.0
                        : 16.0;
    final local = rank < 3 ? 12.0 : rank < 8 ? 13.0 : 20.0;
    return own < local ? own : local;
  }
}

/// Famous places from Wikidata with their pictures, kept on the phone.
class Sights {
  Sights._();
  static final Sights I = Sights._();

  static const zoom = 11;
  static const _fresh = Duration(days: 90);
  static const _agent = 'nav/1.0';

  final Map<String, List<Sight>> _mem = {};
  final Map<String, Future<List<Sight>?>> _busy = {};
  final Map<String, DateTime> _failed = {};

  List<Sight>? peek(int x, int y, String lang) => _mem['${x}_${y}_$lang'];

  Future<List<Sight>?> tile(int x, int y, String lang) {
    final key = '${x}_${y}_$lang';
    if (_mem[key] case final hit?) return Future.value(hit);
    // The block matters: a returned future would be waited for by itself.
    return _busy[key] ??= _load(key, x, y, lang).whenComplete(() {
      _busy.remove(key);
    });
  }

  Future<List<Sight>?> _load(String key, int x, int y, String lang) async {
    for (final l in {lang, 'en'}) {
      final own = await RegionPacks.I.text('sights', '${x}_${y}_$l');
      if (own == null) continue;
      return _keep(key, [
        if (own.isNotEmpty)
          for (final j in jsonDecode(own) as List) Sight.read(j as List),
      ]);
    }
    final file = await _file('$key.json');
    List<Sight>? old;
    try {
      if (file != null && await file.exists()) {
        old = [
          for (final j in jsonDecode(await file.readAsString()) as List)
            Sight.read(j as List),
        ];
        if (DateTime.now().difference(await file.lastModified()) < _fresh) {
          return _keep(key, old);
        }
      }
    } catch (_) {}
    final f = _failed[key];
    if (f != null && DateTime.now().difference(f).inSeconds < 180) return old;
    try {
      final (s, w, n, e) = TransitNet.boxOf(x, y, zoom);
      final near = await _ask(boxQuery(s, w, n, e));
      final fame = <String, (int, double, double)>{};
      for (final r in near) {
        final at = RegExp(r'Point\((\S+) (\S+)\)').firstMatch(_v(r, 'c'));
        if (at == null) continue;
        fame.putIfAbsent(
            _v(r, 'i').split('/').last,
            () => (
                  int.parse(_v(r, 'k')),
                  double.parse(at[2]!),
                  double.parse(at[1]!)
                ));
      }
      final got = fame.isEmpty
          ? const <Map<String, dynamic>>[]
          : await _ask(factQuery(fame.keys, lang));
      final out = parse(got, fame);
      DLog.w('sights', '$key near=${near.length} kept=${out.length}');
      try {
        await file?.writeAsString(jsonEncode(out));
      } catch (_) {}
      return _keep(key, out);
    } catch (e) {
      DLog.w('sights', '$key $e');
      _failed[key] = DateTime.now();
      return old == null ? null : _keep(key, old);
    }
  }

  static String _v(Map<String, dynamic> row, String k) =>
      '${(row[k] as Map?)?['value'] ?? ''}';

  static List<Sight> parse(List<Map<String, dynamic>> rows,
      Map<String, (int, double, double)> fame) {
    final out = <Sight>[];
    for (final r in rows) {
      final id = _v(r, 'i').split('/').last;
      final name = _v(r, 'l');
      final file = _v(r, 'img').split('FilePath/').last;
      final f = fame[id];
      if (f == null || name.isEmpty || file.isEmpty) continue;
      out.add(Sight(id, name[0].toUpperCase() + name.substring(1), f.$2, f.$3,
          f.$1, Uri.decodeComponent(file).replaceAll(' ', '_')));
    }
    return out..sort((a, b) => b.fame.compareTo(a.fame));
  }

  static String boxQuery(double s, double w, double n, double e) =>
      'SELECT ?i ?k ?c WHERE { SERVICE wikibase:box { ?i wdt:P625 ?c. '
      'bd:serviceParam wikibase:cornerSouthWest "Point($w $s)"^^geo:wktLiteral. '
      'bd:serviceParam wikibase:cornerNorthEast "Point($e $n)"^^geo:wktLiteral. } '
      '?i wikibase:sitelinks ?k. FILTER(?k >= 5) } ORDER BY DESC(?k) LIMIT 260';

  /// Built or protected things with a picture: no towns, events, museum
  /// pieces, metro stops or things long gone.
  static String factQuery(Iterable<String> ids, String lang) =>
      'SELECT ?i (SAMPLE(?n) AS ?l) (SAMPLE(?m) AS ?img) WHERE { '
      'VALUES ?i { ${ids.map((i) => 'wd:$i').join(' ')} } ?i wdt:P18 ?m. '
      'FILTER(EXISTS { ?i wdt:P84 [] } || EXISTS { ?i wdt:P149 [] } || '
      'EXISTS { ?i wdt:P1435 [] } || EXISTS { ?i wdt:P1174 [] }) '
      'FILTER NOT EXISTS { ?i wdt:P1082 [] } '
      'FILTER(NOT EXISTS { ?i wdt:P576 [] } || EXISTS { ?i wdt:P1435 [] }) '
      'FILTER NOT EXISTS { ?i wdt:P195 [] } '
      'FILTER NOT EXISTS { ?i wdt:P31 wd:Q928830 } '
      'FILTER NOT EXISTS { ?i wdt:P81 [] } '
      'OPTIONAL { ?i rdfs:label ?a. FILTER(LANG(?a)="$lang") } '
      'OPTIONAL { ?i rdfs:label ?b. FILTER(LANG(?b)="mul") } '
      'OPTIONAL { ?i rdfs:label ?d. FILTER(LANG(?d)="en") } '
      'OPTIONAL { ?i rdfs:label ?f. FILTER(LANG(?f)="fr") } '
      'BIND(COALESCE(?a,?b,?d,?f) AS ?n) } GROUP BY ?i';

  Future<List<Map<String, dynamic>>> _ask(String q) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req =
          await client.postUrl(Uri.parse('https://query.wikidata.org/sparql'));
      req.headers
        ..set('User-Agent', _agent)
        ..set('Accept', 'application/sparql-results+json')
        ..set('Content-Type', 'application/x-www-form-urlencoded');
      req.write('query=${Uri.encodeQueryComponent(q)}');
      final res = await req.close().timeout(const Duration(seconds: 25));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw HttpException('${res.statusCode}');
      return ((jsonDecode(body) as Map)['results']['bindings'] as List)
          .cast<Map<String, dynamic>>();
    } finally {
      client.close(force: true);
    }
  }

  List<Sight> _keep(String key, List<Sight> l) {
    if (_mem.length > 30) _mem.remove(_mem.keys.first);
    return _mem[key] = l;
  }

  Future<Directory>? _home;

  /// Not the cache folder, which the system may empty.
  Future<Directory> _open() async {
    final dir =
        Directory('${(await getApplicationSupportDirectory()).path}/sights');
    if (!await dir.exists()) {
      final old =
          Directory('${(await getApplicationCacheDirectory()).path}/sights');
      try {
        if (await old.exists()) return await old.rename(dir.path);
      } on FileSystemException catch (_) {}
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File?> _file(String name) async {
    try {
      return File('${(await (_home ??= _open())).path}/$name');
    } catch (_) {
      return null;
    }
  }

  // ── Pictures ──

  Future<void> _line = Future.value();
  DateTime _quietUntil = DateTime(2000);

  static String thumb(String file) {
    final h = md5.convert(utf8.encode(file)).toString();
    final f = Uri.encodeComponent(file);
    final low = file.toLowerCase();
    final tail = low.endsWith('.svg')
        ? '.png'
        : low.endsWith('.tif') || low.endsWith('.tiff')
            ? '.jpg'
            : '';
    return 'https://upload.wikimedia.org/wikipedia/commons/thumb/'
        '${h[0]}/${h.substring(0, 2)}/$f/250px-$f$tail';
  }

  /// Finished medallions, those used last at the end.
  final Map<String, ui.Image> _round = {};

  /// The medallion if this phone has it or can make it from its own files.
  Future<ui.Image?> kept(Sight s) async {
    if (_round.remove(s.id) case final hit?) return _round[s.id] = hit;
    try {
      final done = await _file('${s.id}.2.png');
      if (done == null) return null;
      if (await done.exists()) {
        return _hold(s, await decodePhoto(await done.readAsBytes()));
      }
      final photo = await _file('${s.id}.img');
      if (photo == null || !await photo.exists()) return null;
      return await _finish(s, await photo.readAsBytes());
    } catch (e) {
      DLog.w('sights', '${s.id} $e');
      return null;
    }
  }

  /// The medallion, its photo fetched if need be.
  Future<ui.Image?> medal(Sight s) async {
    if (await kept(s) case final hit?) return hit;
    final photo = await picture(s);
    if (photo == null) return null;
    try {
      return await _finish(s, photo);
    } catch (_) {
      return null;
    }
  }

  Future<ui.Image> _finish(Sight s, Uint8List photo) async {
    final img = _hold(s, await medalOf(photo));
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    if (png != null) {
      await (await _file('${s.id}.2.png'))
          ?.writeAsBytes(png.buffer.asUint8List(), flush: false);
      final old = await _file('${s.id}.png');
      if (old != null && await old.exists()) await old.delete();
    }
    return img;
  }

  ui.Image _hold(Sight s, ui.Image img) {
    if (_round.length >= 160) _round.remove(_round.keys.first);
    return _round[s.id] = img;
  }

  /// The picture as saved, or fetched when its turn comes. One at a time:
  /// the archive turns away those who ask for many at once.
  Future<Uint8List?> picture(Sight s) async {
    final file = await _file('${s.id}.img');
    if (file == null) return null;
    try {
      if (await file.exists()) return await file.readAsBytes();
    } catch (_) {}
    if (DateTime.now().isBefore(_quietUntil)) return null;
    final done = Completer<Uint8List?>();
    _line = _line.then((_) async {
      try {
        done.complete(await _fetch(s, file));
      } catch (e) {
        DLog.w('sights', '${s.id} $e');
        done.complete(null);
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    return done.future;
  }

  Future<Uint8List?> _fetch(Sight s, File file) async {
    if (DateTime.now().isBefore(_quietUntil)) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(thumb(s.file)));
      req.headers.set('User-Agent', _agent);
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode == 429 || res.statusCode == 403) {
        final wait = int.tryParse(res.headers.value('retry-after') ?? '') ?? 90;
        _quietUntil = DateTime.now().add(Duration(seconds: wait.clamp(30, 900)));
        throw HttpException('${res.statusCode}, resting ${wait}s');
      }
      if (res.statusCode != 200) throw HttpException('${res.statusCode}');
      final b = BytesBuilder(copy: false);
      await for (final part in res.timeout(const Duration(seconds: 12))) {
        b.add(part);
      }
      final bytes = b.takeBytes();
      await file.writeAsBytes(bytes);
      return bytes;
    } finally {
      client.close(force: true);
    }
  }
}

/// Side of a medallion as drawn, and as handed to the map: every tile
/// uploads its own copy.
const double kMedalSize = 176;
const int kMedalPx = 128;

/// A round picture with a light rim, to stand on the map.
Future<ui.Image> medalOf(Uint8List photo) async {
  final img = await decodePhoto(photo);
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..scale(kMedalPx / kMedalSize);
  const at = Offset(kMedalSize / 2, kMedalSize / 2 - 2);
  const r = kMedalSize / 2 - 8;
  c
    ..drawCircle(
        at.translate(0, 4),
        r,
        Paint()
          ..color = const Color(0x66000000)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 4))
    ..drawCircle(at, r, Paint()..color = const Color(0xFFF1F5FB));
  // A hairline of bronze parts the photo from its rim.
  c.drawCircle(at, r - 5.5, Paint()..color = const Color(0xFFC79A4E));
  drawRound(c, img, at, r - 8);
  img.dispose();
  final drawn = rec.endRecording();
  final out = await drawn.toImage(kMedalPx, kMedalPx);
  drawn.dispose();
  return out;
}

Future<ui.Image> decodePhoto(Uint8List photo) async {
  final codec = await ui.instantiateImageCodec(photo);
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

/// Fills a circle with [img]; of a tall one the upper part matters more.
void drawRound(Canvas c, ui.Image img, Offset at, double r) {
  final w = img.width.toDouble(), h = img.height.toDouble();
  final s = w < h ? w : h;
  final box = Rect.fromCircle(center: at, radius: r);
  c
    ..save()
    ..clipPath(Path()..addOval(box))
    ..drawImageRect(img, Rect.fromLTWH((w - s) / 2, (h - s) * 0.35, s, s), box,
        Paint()..filterQuality = FilterQuality.medium)
    ..restore();
}
