import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class Air {
  const Air(this.aqi, this.pm25);
  final double aqi;
  final double? pm25;
}

/// European air quality index from the Copernicus model through Open-Meteo.
class AirService {
  AirService._();
  static final AirService I = AirService._();

  static const _live = Duration(minutes: 55);

  static const bands = [
    (20.0, Color(0xFF3FBF8F), 'airGood'),
    (40.0, Color(0xFF8CCB5E), 'airFair'),
    (60.0, Color(0xFFF2C744), 'airModerate'),
    (80.0, Color(0xFFF08A3C), 'airPoor'),
    (100.0, Color(0xFFDD4B4B), 'airBad'),
    (double.infinity, Color(0xFF8E3B8A), 'airAwful'),
  ];

  static (Color, String) band(double aqi) {
    final b = bands.firstWhere((b) => aqi <= b.$1);
    return (b.$2, b.$3);
  }

  /// Colour between the bands, for the smooth map picture.
  static Color blend(double aqi) {
    final x = (aqi / 20 - 0.5).clamp(0.0, bands.length - 1.0);
    final i = math.min(x.floor(), bands.length - 2);
    return Color.lerp(bands[i].$2, bands[i + 1].$2, x - i)!;
  }

  final Map<String, (DateTime, Air)> _cache = {};

  static String _key(double lat, double lon) =>
      '${lat.toStringAsFixed(1)},${lon.toStringAsFixed(1)}';

  Air? _hit(double lat, double lon) {
    final h = _cache[_key(lat, lon)];
    return h != null && DateTime.now().difference(h.$1) < _live ? h.$2 : null;
  }

  Future<Air?> at(double lat, double lon) async {
    await _load([(lat, lon)]);
    return _hit(lat, lon);
  }

  static List<Air?> read(String body) {
    final j = jsonDecode(body);
    return [
      for (final p in j is List ? j : [j])
        switch ((p as Map)['current']) {
          {'european_aqi': final num a} && final Map c =>
            Air(a.toDouble(), (c['pm2_5'] as num?)?.toDouble()),
          _ => null,
        },
    ];
  }

  Future<void> _load(List<(double, double)> want) async {
    final miss = [for (final p in want) if (_hit(p.$1, p.$2) == null) p];
    if (miss.isEmpty) return;
    try {
      final r = await http
          .get(Uri.https('air-quality-api.open-meteo.com', '/v1/air-quality', {
            'latitude': miss.map((p) => p.$1.toStringAsFixed(1)).join(','),
            'longitude': miss.map((p) => p.$2.toStringAsFixed(1)).join(','),
            'current': 'european_aqi,pm2_5',
          }))
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return;
      final got = read(r.body);
      if (got.length != miss.length) return;
      if (_cache.length > 1500) _cache.clear();
      final now = DateTime.now();
      for (final (i, a) in got.indexed) {
        if (a != null) _cache[_key(miss[i].$1, miss[i].$2)] = (now, a);
      }
    } catch (_) {}
  }

  /// Grid of at most 8 by 9 points over a view, on fixed positions so that
  /// neighbouring views share answers.
  static AirGrid gridFor(double s, double w, double n, double e) {
    final span = math.max((n - s) / 6, (e - w) / 5);
    final step = const [0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0]
        .firstWhere((v) => v >= span, orElse: () => 20);
    final y0 = (s / step).floor(), x0 = (w / step).floor();
    return AirGrid(step, x0, y0, (e / step).ceil() - x0 + 1,
        (n / step).ceil() - y0 + 1);
  }

  Future<bool> fill(AirGrid g) async {
    final pts = [
      for (var j = 0; j < g.rows; j++)
        for (var i = 0; i < g.cols; i++)
          if (g.lat(j).abs() < 80 && g.lon(i).abs() <= 180) (g.lat(j), g.lon(i)),
    ];
    await _load(pts);
    for (final p in pts) {
      final a = _hit(p.$1, p.$2);
      if (a != null) g.values[_key(p.$1, p.$2)] = a.aqi;
    }
    return pts.isNotEmpty && g.values.length == pts.length;
  }
}

class AirGrid {
  AirGrid(this.step, this.x0, this.y0, this.cols, this.rows);
  final double step;
  final int x0, y0, cols, rows;
  final Map<String, double> values = {};

  double lat(int j) => (y0 + j) * step;
  double lon(int i) => (x0 + i) * step;
  double at(int i, int j) => values[AirService._key(lat(j), lon(i))] ?? 0;

  String get id => '$step/$x0/$y0/$cols/$rows';

  bool covers(double s, double w, double n, double e) =>
      lat(0) <= s && lon(0) <= w && lat(rows - 1) >= n && lon(cols - 1) >= e;

  static double _merc(double lat) {
    final r = lat * math.pi / 180;
    return math.log(math.tan(r) + 1 / math.cos(r));
  }

  double value(double x, double y) {
    final i = x.floor().clamp(0, cols - 2), j = y.floor().clamp(0, rows - 2);
    final u = x - i, v = y - j;
    return (at(i, j) * (1 - u) + at(i + 1, j) * u) * (1 - v) +
        (at(i, j + 1) * (1 - u) + at(i + 1, j + 1) * u) * v;
  }

  Future<ui.Image> paint() {
    const w = 96, h = 128;
    final px = List<int>.filled(w * h * 4, 0);
    final top = _merc(lat(rows - 1)), bottom = _merc(lat(0));
    for (var r = 0; r < h; r++) {
      final m = top + (bottom - top) * r / (h - 1);
      final la = (2 * math.atan(math.exp(m)) - math.pi / 2) * 180 / math.pi;
      final y = (la / step - y0).clamp(0.0, rows - 1.0);
      for (var c = 0; c < w; c++) {
        final col =
            AirService.blend(value((cols - 1) * c / (w - 1), y)).toARGB32();
        final k = (r * w + c) * 4;
        px[k] = col >> 16 & 255;
        px[k + 1] = col >> 8 & 255;
        px[k + 2] = col & 255;
        px[k + 3] = 255;
      }
    }
    return _image(px, w, h);
  }

  static Future<ui.Image> _image(List<int> px, int w, int h) async {
    final buf =
        await ui.ImmutableBuffer.fromUint8List(Uint8List.fromList(px));
    final d = ui.ImageDescriptor.raw(buf,
        width: w, height: h, pixelFormat: ui.PixelFormat.rgba8888);
    final codec = await d.instantiateCodec();
    return (await codec.getNextFrame()).image;
  }
}
