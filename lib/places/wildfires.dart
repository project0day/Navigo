import 'dart:convert';
import 'dart:isolate';

import 'package:http/http.dart' as http;

import '../core/dlog.dart';

/// A fire somebody has mapped or reported, unlike a mere warm spot.
class Wildfire {
  const Wildfire({
    required this.source,
    required this.lat,
    required this.lon,
    required this.ha,
    required this.began,
    required this.updated,
    this.name = '',
    this.rings = const [],
    this.contained,
    this.cause = '',
    this.forest = 0,
    this.scrub = 0,
    this.fields = 0,
  });

  /// effis, nifc or gdacs.
  final String source, name, cause;
  final double lat, lon, ha;
  final DateTime began, updated;

  /// Outlines of the burnt ground as [lon, lat] points.
  final List<List<List<double>>> rings;
  final int? contained;

  /// Shares of the burnt ground in per cent.
  final double forest, scrub, fields;

  /// The zoom its badge shows from.
  int get from => ha >= 5000
      ? 0
      : ha >= 500
          ? 4
          : ha >= 100
              ? 6
              : 8;

  bool covers(double la, double lo) => rings.any((r) {
        var inside = false;
        for (var i = 0, j = r.length - 1; i < r.length; j = i++) {
          final a = r[i], b = r[j];
          if ((a[1] > la) != (b[1] > la) &&
              lo < (b[0] - a[0]) * (la - a[1]) / (b[1] - a[1]) + a[0]) {
            inside = !inside;
          }
        }
        return inside;
      });
}

/// Fires of the last weeks: burnt areas of Europe and the Mediterranean from
/// EFFIS, perimeters of the USA from NIFC, large ones elsewhere from GDACS.
class WildfireService {
  WildfireService._();
  static final WildfireService I = WildfireService._();

  static const _keep = Duration(hours: 1);
  static const minHa = 10.0, _maxDays = 21;

  final Map<String, (DateTime, List<Wildfire>)> _got = {};
  final Map<String, Future<List<Wildfire>?>> _busy = {};

  /// Everything known so far, again after each source that answers.
  Stream<List<Wildfire>> all() async* {
    final parts = <String, List<Wildfire>>{};
    final answers = Stream.fromFutures([
      for (final s in const ['effis', 'nifc', 'gdacs'])
        (_busy[s] ??= _load(s)).then((l) => (s, l)),
    ]);
    await for (final (s, l) in answers) {
      if (l == null) continue;
      parts[s] = l;
      yield merge([for (final p in parts.values) ...p]);
    }
  }

  Future<List<Wildfire>?> _load(String source) async {
    final hit = _got[source];
    final now = DateTime.now().toUtc();
    if (hit != null && now.difference(hit.$1) < _keep) return hit.$2;
    try {
      final r = await http.get(_url(source, now),
          headers: {'User-Agent': 'nav/1.0'}).timeout(const Duration(seconds: 25));
      if (r.statusCode != 200) return hit?.$2;
      final bytes = r.bodyBytes;
      final list = await _parsed(source, bytes, now);
      _got[source] = (now, list);
      return list;
    } catch (e) {
      DLog.w('fire', '$source ${e.runtimeType}');
      return hit?.$2;
    } finally {
      _busy.remove(source);
    }
  }

  static Future<List<Wildfire>> _parsed(
          String source, List<int> bytes, DateTime now) =>
      Isolate.run(() => parse(source, utf8.decode(bytes), now));

  static Uri _url(String source, DateTime now) {
    String day(DateTime t) => t.toIso8601String().substring(0, 10);
    return switch (source) {
      'effis' => Uri.https('maps.effis.emergency.copernicus.eu', '/effis', {
          'service': 'WFS',
          'version': '1.1.0',
          'request': 'GetFeature',
          'typename': 'ms:modis.ba.poly',
          'sortby': 'FIREDATE D',
          'maxfeatures': '400',
          'outputformat': 'geojson',
        }),
      'nifc' => Uri.https(
          'services3.arcgis.com',
          '/T4QMspbfLg3qTGWY/arcgis/rest/services/'
              'WFIGS_Interagency_Perimeters_Current/FeatureServer/0/query',
          {
            'where': "attr_IncidentTypeCategory='WF' AND poly_GISAcres>=50",
            'outFields': 'poly_IncidentName,poly_GISAcres,poly_DateCurrent,'
                'attr_PercentContained,attr_FireCause,'
                'attr_FireDiscoveryDateTime,attr_POOState',
            'f': 'geojson',
            'geometryPrecision': '4',
            'maxAllowableOffset': '0.001',
          }),
      _ => Uri.https(
          'www.gdacs.org', '/gdacsapi/api/events/geteventlist/SEARCH', {
          'eventlist': 'WF',
          'alertlevel': 'green;orange;red',
          'fromdate': day(now.subtract(const Duration(days: 20))),
          'todate': day(now),
          'pageSize': '100',
        }),
    };
  }

  static List<Wildfire> parse(String source, String body, DateTime now) {
    final j = jsonDecode(body);
    final out = <Wildfire>[];
    for (final f in (j is Map ? j['features'] as List? : null) ?? const []) {
      try {
        final w = _one(source, f['properties'] as Map, f['geometry'] as Map?);
        if (w != null &&
            w.ha >= minHa &&
            now.difference(w.updated).inDays <= _maxDays) {
          out.add(w);
        }
      } catch (_) {}
    }
    return out;
  }

  static Wildfire? _one(String source, Map p, Map? g) {
    if (g == null) return null;
    double n(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    DateTime utc(Object? v) => v is num
        ? DateTime.fromMillisecondsSinceEpoch(v.toInt(), isUtc: true)
        : DateTime.parse('${'$v'.replaceFirst(' ', 'T')}Z');
    if (source == 'gdacs') {
      final c = g['coordinates'] as List;
      final ha = n(p['severitydata']?['severity']);
      if ('${p['iscurrent']}' != 'true' || ha < 5000) return null;
      return Wildfire(
        source: source,
        name: '${p['country'] ?? ''}',
        lat: n(c[1]),
        lon: n(c[0]),
        ha: ha,
        began: utc(p['fromdate']),
        updated: utc(p['datemodified']),
      );
    }
    final polys = g['type'] == 'MultiPolygon'
        ? g['coordinates'] as List
        : [g['coordinates']];
    final rings = <List<List<double>>>[
      for (final poly in polys)
        [
          for (final c in (poly as List).first as List)
            [n(c[0]), n(c[1])],
        ],
    ]..removeWhere((r) => r.length < 4);
    if (rings.isEmpty) return null;
    final big = rings.reduce((a, b) => a.length >= b.length ? a : b);
    final lon = big.fold(0.0, (s, c) => s + c[0]) / big.length;
    final lat = big.fold(0.0, (s, c) => s + c[1]) / big.length;
    if (source == 'nifc') {
      final done = p['attr_PercentContained'];
      if (done is num && done >= 100) return null;
      final cause = '${p['attr_FireCause'] ?? ''}';
      final state = '${p['attr_POOState'] ?? ''}'.replaceFirst('US-', '');
      return Wildfire(
        source: source,
        name: [
          '${p['poly_IncidentName'] ?? ''}'.trim(),
          if (state.isNotEmpty) state,
        ].join(', '),
        lat: lat,
        lon: lon,
        ha: n(p['poly_GISAcres']) * 0.404686,
        began: utc(p['attr_FireDiscoveryDateTime']),
        updated: utc(p['poly_DateCurrent']),
        rings: rings,
        contained: done is num ? done.round() : null,
        cause: cause == 'Human' || cause == 'Natural' ? cause : '',
      );
    }
    final where = [
      for (final k in const ['COMMUNE', 'PROVINCE'])
        if ('${p[k] ?? ''}'.isNotEmpty && p[k] != 'N.A.') '${p[k]}',
    ];
    return Wildfire(
      source: source,
      name: where.toSet().join(', '),
      lat: lat,
      lon: lon,
      ha: n(p['AREA_HA']),
      began: utc(p['FIREDATE']),
      updated: utc(p['FINALDATE'] ?? p['FIREDATE']),
      rings: rings,
      forest: n(p['BROADLEA']) + n(p['CONIFER']) + n(p['MIXED']),
      scrub: n(p['SCLEROPH']) + n(p['TRANSIT']) + n(p['OTHERNATLC']),
      fields: n(p['AGRIAREAS']),
    );
  }

  /// A mapped fire stands for the rough report of the same one.
  static List<Wildfire> merge(List<Wildfire> all) => [
        for (final w in all)
          if (w.source != 'gdacs' ||
              !all.any((o) =>
                  o.source != 'gdacs' &&
                  (o.lat - w.lat).abs() < 0.3 &&
                  (o.lon - w.lon).abs() < 0.4))
            w,
      ];
}
