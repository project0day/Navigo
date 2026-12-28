/// v5.8: shared Overpass API client (OpenStreetMap) — keyless, mirror
/// failover, polite throttling.
///
/// Two engines ride on top of it:
///   • [SpeedLimitEngine] — legal speed limits of the road ahead
///     (`way["maxspeed"]`, geometry included);
///   • [CameraService] — fixed speed cameras (`node["highway"="speed_camera"]`),
///     cached on the device exactly the way OsmAnd does it.
///
/// Mirrors are tried in order until one answers; a global gap between
/// requests keeps us a good citizen of the free endpoints, and one that
/// failed is left alone for a while.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../core/dlog.dart';

class Overpass {
  Overpass();

  static const List<String> _mirrors = [
    'https://overpass.kumi.systems/api/interpreter',
    'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
    'https://overpass.private.coffee/api/interpreter',
  ];

  static const _headers = {
    'User-Agent': 'nav/1.0',
    'Content-Type': 'application/x-www-form-urlencoded',
  };

  DateTime _lastCall = DateTime.fromMillisecondsSinceEpoch(0);

  /// The server that answered last goes first; shared by every client.
  static int _next = 0;
  static final Map<String, DateTime> _resting = {};

  static bool _rests(String url) =>
      _resting[url]?.isAfter(DateTime.now()) ?? false;

  /// v6.7: collapsed per QUERY STRING, not globally. One shared slot used
  /// to hand the running request's payload to EVERY concurrent caller — the
  /// place card fires several Overpass queries at once, so one building's
  /// tags could be shown as another place's info.
  final Map<String, Future<dynamic>> _inflight = {};

  /// Runs one query and returns the decoded JSON (`elements` list) or null
  /// when every mirror failed. Never throws.
  Future<dynamic> query(String ql, {Duration minGap = const Duration(seconds: 8)}) {
    // Collapse concurrent callers of the SAME query only.
    final running = _inflight[ql];
    if (running != null) return running;
    final fut = _query(ql, minGap);
    final wrapped = fut.whenComplete(() {
      _inflight.remove(ql);
    });
    _inflight[ql] = wrapped;
    return wrapped;
  }

  Future<dynamic> _query(String ql, Duration minGap) async {
    if (_mirrors.every(_rests)) return null;
    final wait = _lastCall.add(minGap).difference(DateTime.now());
    if (wait > Duration.zero) {
      await Future<void>.delayed(wait);
    }
    final why = <String>[];
    final first = _next;
    for (var i = 0; i < _mirrors.length; i++) {
      final at = (first + i) % _mirrors.length, url = _mirrors[at];
      if (_rests(url)) continue;
      var pause = const Duration(seconds: 60);
      _lastCall = DateTime.now();
      try {
        final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
        final req = await client.postUrl(Uri.parse(url));
        for (final e in _headers.entries) {
          req.headers.set(e.key, e.value);
        }
        req.write('data=${Uri.encodeQueryComponent(ql)}');
        final res = await req.close().timeout(const Duration(seconds: 25));
        final body = await res.transform(utf8.decoder).join();
        client.close(force: true);
        if (res.statusCode == 200 && body.isNotEmpty && body[0] == '{') {
          _next = at;
          return body.length > 200000
              ? await Isolate.run(() => jsonDecode(body))
              : jsonDecode(body);
        }
        why.add('${Uri.parse(url).host} ${res.statusCode}');
        final asked = int.tryParse(res.headers.value('retry-after') ?? '');
        if (asked != null) pause = Duration(seconds: asked.clamp(60, 900));
      } catch (e) {
        why.add('${Uri.parse(url).host} ${e.runtimeType}');
      }
      _resting[url] = DateTime.now().add(pause);
    }
    DLog.w('osm', 'no answer: ${why.join(', ')}');
    return null;
  }
}
