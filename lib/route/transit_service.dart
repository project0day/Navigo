library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/geo_math.dart';
import 'route_track.dart';
import 'transit_model.dart';

/// The servers answered, there is just no way to go.
class NoTrips implements Exception {
  const NoTrips();
  @override
  String toString() => 'no trips';
}

class LiveRun {
  const LiveRun({this.depart, this.arrive, this.cancelled = false});
  final DateTime? depart, arrive;
  final bool cancelled;
}

class TransitService {
  TransitService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  static const _base = 'https://api.transitous.org';
  static const _ua = {'User-Agent': 'Navigo/5.7 (Android; navigator app)'};

  /// Fallback palette for feeds that ship no routeColor (line name drives
  /// the pick — stable per line, premium-looking on every theme).
  static const _palette = [
    '#3F6C51', '#B3554D', '#8A6D3B', '#5C7FA3', '#7B5C9E',
    '#4E8A7C', '#A8763E', '#6D7F5C', '#96628F', '#57708F',
  ];

  /// Fetch up to [count] door-to-door itineraries leaving around [when].
  Future<List<TransitItinerary>> plan({
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    String toLabel = '',
    TransitWhen when = const TransitWhen(),
    int count = 6,
  }) async {
    final t = (when.at ?? DateTime.now()).toUtc();
    // MOTIS needs an explicit Z-suffixed ISO instant — toIso8601String()
    // + split('.') would drop the 'Z' and the API answers HTTP 400.
    final time =
        '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}'
        'T${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}Z';
    final url = Uri.parse(
      '$_base/api/v2/plan'
      '?fromPlace=${fromLat.toStringAsFixed(6)},${fromLon.toStringAsFixed(6)}'
      '&toPlace=${toLat.toStringAsFixed(6)},${toLon.toStringAsFixed(6)}'
      '&time=${Uri.encodeComponent(time)}'
      '&minItineraries=$count'
      '&maxDirectTime=3600'
      '${when.arrive ? '&arriveBy=true' : ''}',
    );
    final res = await _client.get(url, headers: _ua).timeout(
          const Duration(seconds: 25),
        );
    if (res.statusCode != 200) {
      throw Exception('Transitus HTTP ${res.statusCode}');
    }
    final out = readTrips(
        jsonDecode(res.body) as Map<String, dynamic>, toLabel, when);
    if (out.isEmpty) throw const NoTrips();
    return out.take(count).toList();
  }

  List<TransitItinerary> readTrips(
      Map<String, dynamic> doc, String toLabel, TransitWhen when) {
    final raw = [
      ...(doc['itineraries'] as List?) ?? const [],
      // Close by, walking beats every bus and comes in a list of its own.
      ...(doc['direct'] as List?) ?? const [],
    ];
    final out = <TransitItinerary>[];
    for (final it in raw) {
      try {
        final parsed = _itinerary(it as Map<String, dynamic>, toLabel);
        if (parsed != null) out.add(parsed);
      } catch (_) {
        // One malformed itinerary must not kill the whole list.
      }
    }
    return sortTrips(out, TransitSort.fast, when);
  }

  static DateTime? _time(Object? v) =>
      v is String ? DateTime.tryParse(v)?.toUtc() : null;

  /// How the run of [leg] goes right now, null when nobody knows.
  Future<LiveRun?> live(TransitLeg leg) async {
    if (leg.tripId.isEmpty) return null;
    final res = await _client
        .get(
            Uri.https('api.transitous.org', '/api/v2/trip',
                {'tripId': leg.tripId}),
            headers: _ua)
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) return null;
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final run = (j['legs'] as List?)?.firstOrNull;
    if (run is! Map) return null;
    if (run['cancelled'] == true) return const LiveRun(cancelled: true);
    if (run['realTime'] != true) return null;
    final stops = [
      run['from'],
      ...(run['intermediateStops'] as List? ?? const []),
      run['to'],
    ].whereType<Map>().toList();
    Map? near(double lat, double lon, DateTime? at, String key) {
      Map? best;
      var least = double.infinity;
      for (final s in stops) {
        final la = s['lat'], lo = s['lon'], t = _time(s[key]);
        if (la is! num || lo is! num || t == null) continue;
        final d = distanceM(lat, lon, la.toDouble(), lo.toDouble());
        if (d > 400) continue;
        // A loop line calls at the same stop twice.
        final off = at == null ? 0 : t.difference(at).inSeconds.abs();
        if (d + off < least) {
          least = d + off;
          best = s;
        }
      }
      return best;
    }

    final on = near(leg.fromLat, leg.fromLon, leg.planned, 'scheduledDeparture');
    final off = near(leg.toLat, leg.toLon, leg.plannedEnd, 'scheduledArrival');
    if (on == null || off == null) return null;
    return LiveRun(
      depart: _time(on['departure']),
      arrive: _time(off['arrival']),
      cancelled: on['cancelled'] == true || off['cancelled'] == true,
    );
  }

  TransitItinerary? _itinerary(Map<String, dynamic> it, String toLabel) {
    final legs = <TransitLeg>[];
    for (final l in (it['legs'] as List? ?? const [])) {
      if (l is Map && l['cancelled'] == true) return null;
      try {
        final leg = _leg(l as Map<String, dynamic>, toLabel);
        if (leg != null) legs.add(leg);
      } catch (_) {}
    }
    if (legs.isEmpty) return null;
    final transfers = (it['transfers'] as num?)?.toInt() ?? 0;
    return TransitItinerary(
      depart: legs.first.depart,
      arrive: legs.last.arrive,
      durationSec: (it['duration'] as num?)?.toInt() ??
          legs.fold<int>(0, (s, l) => s + l.durationSec),
      transfers: transfers,
      legs: legs,
    );
  }

  TransitLeg? _leg(Map<String, dynamic> j, String toLabel) {
    final modeStr = (j['mode'] as String? ?? 'WALK').toUpperCase();
    final line = (j['routeShortName'] as String? ?? '').trim();
    final isRide = line.isNotEmpty || _isVehicleMode(modeStr);
    final points = decodePolyline(
      ((j['legGeometry'] as Map?)?['points'] as String?) ?? '',
      precision: ((j['legGeometry'] as Map?)?['precision'] as num?)?.toInt() ?? 5,
    );
    if (points.length < 2) return null;
    final colorRaw = (j['routeColor'] as String? ?? '').trim();
    final fallback = _palette[line.isEmpty
        ? 0
        : line.hashCode.abs() % _palette.length];
    final color = colorRaw.isEmpty
        ? fallback
        : '#${colorRaw.replaceAll('#', '').padLeft(6, '0')}';
    final textRaw = (j['routeTextColor'] as String? ?? '').trim();

    final stops = <TransitStop>[];
    void addStop(Map<String, dynamic>? s, DateTime? time) {
      if (s == null) return;
      final lat = (s['lat'] as num?)?.toDouble();
      final lon = (s['lng'] as num?)?.toDouble() ?? (s['lon'] as num?)?.toDouble();
      if (lat == null || lon == null) return;
      stops.add(TransitStop(
        name: (s['name'] as String? ?? '').trim(),
        lat: lat,
        lon: lon,
        time: time,
      ));
    }

    final from = j['from'] as Map<String, dynamic>?;
    final to = j['to'] as Map<String, dynamic>?;
    // The ends of the trip have no names of their own.
    String name(Map<String, dynamic>? p) {
      final n = (p?['name'] as String? ?? '').trim();
      return n == 'END' ? toLabel : (n == 'START' ? '' : n);
    }

    final depTime = DateTime.tryParse(j['startTime'] as String? ?? '')?.toUtc();
    final arrTime = DateTime.tryParse(j['endTime'] as String? ?? '')?.toUtc();
    for (final s in (j['intermediateStops'] as List? ?? const [])) {
      final m = s as Map<String, dynamic>;
      addStop(m, DateTime.tryParse(m['arrival'] as String? ?? '')?.toUtc());
    }

    return TransitLeg(
      mode: _modeOf(modeStr, isRide),
      fromName: name(from),
      toName: name(to),
      fromLat: (from?['lat'] as num?)?.toDouble() ?? points.first[0],
      fromLon: (from?['lng'] as num?)?.toDouble() ??
          (from?['lon'] as num?)?.toDouble() ??
          points.first[1],
      toLat: (to?['lat'] as num?)?.toDouble() ?? points.last[0],
      toLon: (to?['lng'] as num?)?.toDouble() ??
          (to?['lon'] as num?)?.toDouble() ??
          points.last[1],
      depart: depTime ?? DateTime.now().toUtc(),
      arrive: arrTime ?? DateTime.now().toUtc(),
      durationSec: (j['duration'] as num?)?.toInt() ?? 60,
      distanceM: (j['distance'] as num?)?.toDouble() ??
          RouteTrack(points).length,
      points: points,
      line: line,
      color: color,
      textColor: textRaw.isEmpty ? '#ffffff' : '#$textRaw',
      headsign: _headsign(j),
      agency: (j['agencyName'] as String? ?? '').trim(),
      platform: ((from?['track'] ?? from?['scheduledTrack']) as String? ?? '')
          .trim(),
      realTime: (j['realTime'] as bool?) ?? false,
      tripId: (j['tripId'] as String?) ?? '',
      planned: _time(j['scheduledStartTime']),
      plannedEnd: _time(j['scheduledEndTime']),
      stops: stops,
    );
  }

  /// Some trains carry only a mission code; then the last stop says more.
  static String _headsign(Map<String, dynamic> j) {
    final h = (j['headsign'] as String? ?? '').trim();
    final last = ((j['tripTo'] as Map?)?['name'] as String? ?? '').trim();
    return last.isNotEmpty && RegExp(r'^[A-Z0-9]{0,5}$').hasMatch(h) ? last : h;
  }

  bool _isVehicleMode(String m) =>
      m != 'WALK' && m != 'TRANSFER' && m != 'BIKE' && m != 'CAR';

  TransitMode _modeOf(String m, bool ride) {
    if (m == 'WALK' || m == 'TRANSFER' || (!ride && m != 'BUS')) {
      return TransitMode.walk;
    }
    return switch (m) {
      'SUBWAY' || 'METRO' => TransitMode.subway,
      'TRAM' || 'CABLE_TRAM' || 'LIGHT_RAIL' || 'STREETCAR' => TransitMode.tram,
      'RAIL' ||
      'SUBURBAN' ||
      'REGIONAL_RAIL' ||
      'HIGH_SPEED_RAIL' ||
      'HIGHSPEED_RAIL' ||
      'NIGHT_RAIL' ||
      'LONG_DISTANCE' ||
      'AIR' =>
        TransitMode.rail,
      'FERRY' || 'GONDOLA' || 'FUNICULAR' => TransitMode.ferry,
      'BUS' || 'COACH' => TransitMode.bus,
      _ => TransitMode.other,
    };
  }

  /// Decodes a Google-encoded polyline (MOTIS returns precision 6).
  static List<List<double>> decodePolyline(
    String s, {
    int precision = 5,
  }) {
    if (s.isEmpty) return const [];
    final factor = _pow10(precision);
    final out = <List<double>>[];
    var i = 0;
    var lat = 0, lng = 0;
    while (i < s.length) {
      var result = 0, shift = 0, b;
      do {
        b = s.codeUnitAt(i++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      result = 0;
      shift = 0;
      do {
        b = s.codeUnitAt(i++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      out.add([lat / factor, lng / factor]);
    }
    return out;
  }

  static double _pow10(int n) {
    var v = 1.0;
    for (var i = 0; i < n; i++) {
      v *= 10;
    }
    return v;
  }
}
