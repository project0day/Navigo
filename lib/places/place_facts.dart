/// Address and picture of a place in a list, looked up as it comes on screen.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;

import '../core/app_state.dart';
import '../core/geo_math.dart';
import 'nearby.dart';
import 'photo_cache.dart';
import 'place_media.dart';
import 'place_sources.dart';
import 'place_store.dart';
import 'place_text.dart';
import 'site_picture.dart';
import 'street_photos.dart';
import 'world_places.dart';
import 'wiki.dart';

class PlaceFacts {
  PlaceFacts._();

  static http.Client client = http.Client();

  /// Street, number and town, as far as they are known.
  static String line(LuxPlace p) {
    final t = Nearby.tagsOf(p);
    final street = t['addr:street'];
    if (street == null) return p.kind == 'poi' && p.category == null ? '' : p.subtitle;
    final city = t['town'] ?? t['addr:city'] ?? '';
    final no = t['addr:housenumber'];
    return [
      no == null ? street : PlaceSources.inFrance(p.lat, p.lon) ? '$no $street' : '$street $no',
      if (city.isNotEmpty) city,
    ].join(', ');
  }

  /// Private points stay out of it: only places with a class of their own.
  static bool searchable(LuxPlace p) =>
      p.name.trim().isNotEmpty &&
      p.kind != 'home' &&
      p.kind != 'work' &&
      !const {null, '', 'street', 'house', 'address'}.contains(p.cls);

  /// The place and its town, or its address when the town is not known.
  static Uri webSearch(LuxPlace p, {String address = ''}) {
    final t = Nearby.tagsOf(p);
    final town = (t['town'] ?? t['addr:city'] ?? '').trim();
    final where = town.isNotEmpty ? town : address.trim();
    return Uri.https('duckduckgo.com', '/', {
      'q': [p.name.trim(), if (where.isNotEmpty) where].join(' '),
    });
  }

  /// Videos about the place, from its name and town.
  static Uri videoSearch(LuxPlace p, {String address = ''}) {
    final t = Nearby.tagsOf(p);
    final town = (t['town'] ?? t['addr:city'] ?? '').trim();
    final where = town.isNotEmpty ? town : address.split(',').last.trim();
    return Uri.https('www.youtube.com', '/results', {
      'search_query': [p.name.trim(), if (where.isNotEmpty) where].join(' '),
    });
  }

  /// "Furniture shop" rather than "shop" where there is a word for it.
  static String? label(LuxPlace p) {
    final cls = p.cls;
    if (cls == null || cls.isEmpty) return null;
    final own = pt('is_$cls');
    if (own != 'is_$cls') return own;
    final key = categoryKey(cls);
    return key == 'place' ? null : pt(key);
  }

  static final Map<String, Future<bool>> _asked = {};

  /// Looks the house up in the national register. True when it got better.
  static Future<bool> address(LuxPlace p) {
    final tags = Nearby.tagsOf(p);
    if (tags['addr:street'] != null || !PlaceSources.inFrance(p.lat, p.lon)) {
      return Future.value(false);
    }
    final key = 'a|${p.lat.toStringAsFixed(5)}|${p.lon.toStringAsFixed(5)}';
    if (_asked.length > 400) _asked.clear();
    return _asked[key] ??= _address(p, key).then((ok) {
      if (!ok) _asked.remove(key);
      return ok;
    });
  }

  static Future<bool> _address(LuxPlace p, String key) async {
    var got = PlaceStore.get(key, age: const Duration(days: 60));
    if (got is! Map) {
      try {
        final r = await client.get(
            Uri.https('data.geopf.fr', '/geocodage/reverse', {
              'lat': p.lat.toStringAsFixed(6),
              'lon': p.lon.toStringAsFixed(6),
              'limit': '1',
              'index': 'address',
            }),
            headers: const {'User-Agent': 'nav/1.0'}).timeout(const Duration(seconds: 5));
        if (r.statusCode != 200) return false;
        final f = (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['features'];
        if (f is! List || f.isEmpty) return false;
        final q = (f.first as Map)['properties'] as Map;
        if (((q['distance'] as num?) ?? 999) > 120) return false;
        got = {
          'addr:street': ?(q['street'] ?? q['name']) as String?,
          'addr:housenumber': ?q['housenumber'] as String?,
          'addr:postcode': ?q['postcode'] as String?,
          'addr:city': ?q['city'] as String?,
        };
        PlaceStore.put(key, got);
      } catch (_) {
        return false;
      }
    }
    Nearby.keep(p.lat, p.lon, {
      ...Nearby.tagsOf(p),
      for (final e in got.entries) '${e.key}': '${e.value}',
    });
    return got['addr:street'] != null;
  }

  /// Gives places read off the map what a fuller source knows about them.
  static List<LuxPlace> merge(List<LuxPlace> plain, List<LuxPlace> full, {int max = 40}) {
    bool same(LuxPlace a, LuxPlace b) {
      final d = distanceM(a.lat, a.lon, b.lat, b.lon);
      return d < 12 || d < 150 && (a.name == b.name || WikiService.nameMatches(a.name, b.name));
    }

    final out = [
      ...full,
      for (final p in plain)
        if (!full.any((f) => same(p, f))) p,
    ]..sort((a, b) => (a.distanceKm ?? 0).compareTo(b.distanceKm ?? 0));
    return out.take(max).toList();
  }

  static final Map<String, Future<Uint8List?>> _pictures = {};
  static final Map<String, Uint8List> _ready = {};
  static int _running = 0;

  /// Rows on the screen, and those the finger has yet to reach.
  static final List<(String, Completer<void>)> _line = [], _ahead = [];

  static String _spot(LuxPlace p) =>
      '${p.lat.toStringAsFixed(5)},${p.lon.toStringAsFixed(5)}';

  /// The picture if it is there already.
  static Uint8List? pictureNow(LuxPlace p) => _ready[_spot(p)];

  /// Its own picture, that of its site, or its front from the street.
  static Future<Uint8List?> picture(LuxPlace p, {bool ahead = false}) {
    final key = _spot(p);
    if (!ahead) {
      final i = _ahead.indexWhere((e) => e.$1 == key);
      if (i >= 0) _line.add(_ahead.removeAt(i));
    }
    if (_pictures.length > 300) {
      _pictures.clear();
      _ready.clear();
    }
    return _pictures[key] ??= _queued(p, key, ahead);
  }

  static Future<Uint8List?> _queued(LuxPlace p, String key, bool ahead) async {
    if (_running >= 5) {
      final turn = Completer<void>();
      (ahead ? _ahead : _line).add((key, turn));
      await turn.future;
    } else {
      _running++;
    }
    try {
      final b = await _find(p);
      final small = b == null ? null : await shrink(b);
      if (small != null) _ready[key] = small;
      return small;
    } catch (_) {
      return null;
    } finally {
      // The place in line goes to the next one: the row looked at last is
      // the one on the screen, the rest come in their order.
      if (_line.isNotEmpty) {
        _line.removeLast().$2.complete();
      } else if (_ahead.isNotEmpty) {
        _ahead.removeAt(0).$2.complete();
      } else {
        _running--;
      }
    }
  }

  /// A list keeps dozens of them, whole ones would fill the memory.
  static Future<Uint8List> shrink(Uint8List b) async {
    try {
      final d = await ui.ImageDescriptor.encoded(await ui.ImmutableBuffer.fromUint8List(b));
      final low = d.height <= d.width;
      final codec = await d.instantiateCodec(
          targetHeight: low ? 260 : null, targetWidth: low ? null : 260);
      final img = (await codec.getNextFrame()).image;
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      codec.dispose();
      d.dispose();
      return png!.buffer.asUint8List();
    } catch (_) {
      return b;
    }
  }

  static Future<Uint8List?> _first(Iterable<String> urls) async {
    for (final u in urls.take(3)) {
      final b = await PhotoCache.I.get(u);
      if (b != null && await PhotoCache.worthy(b)) return b;
    }
    return null;
  }

  static Future<Uint8List?> _find(LuxPlace p) async {
    final tags = Nearby.tagsOf(p);
    if (tags['plain'] != null) return null;
    if (await _first(PlaceMedia.picturesOf(tags)) case final own?) return own;
    final street = StreetPhotos.I
        .near(p.lat, p.lon, max: 2)
        .timeout(const Duration(seconds: 14))
        .catchError((Object _) => const <String>[]);
    var site = tags['website'] ?? tags['contact:website'];
    if (site == null) {
      await WorldPlaces.I.fill(p).timeout(const Duration(seconds: 6), onTimeout: () => false);
      site = Nearby.tagsOf(p)['website'];
    }
    // Every branch of a chain has the same banner on its site.
    if (site != null && tags['brand'] == null) {
      if (await _first(await SitePicture().of(site)) case final b?) return b;
    }
    for (final u in await street) {
      final b = await PhotoCache.I.get(u);
      if (b == null) continue;
      if (await detail(b) >= 12) return b;
    }
    return null;
  }

  /// How much there is to see: a bare wall or the night has next to nothing.
  static Future<double> detail(Uint8List b) async {
    const n = 32;
    try {
      final codec = await ui.instantiateImageCodec(b, targetWidth: n, targetHeight: n);
      final img = (await codec.getNextFrame()).image;
      final px = (await img.toByteData())!;
      img.dispose();
      codec.dispose();
      double at(int x, int y) {
        final i = (y * n + x) * 4;
        return 0.3 * px.getUint8(i) + 0.59 * px.getUint8(i + 1) + 0.11 * px.getUint8(i + 2);
      }

      var sum = 0.0;
      for (var y = 0; y < n - 1; y++) {
        for (var x = 0; x < n - 1; x++) {
          sum += (at(x, y) - at(x + 1, y)).abs() + (at(x, y) - at(x, y + 1)).abs();
        }
      }
      return sum / (2 * (n - 1) * (n - 1));
    } catch (_) {
      return 0;
    }
  }
}
