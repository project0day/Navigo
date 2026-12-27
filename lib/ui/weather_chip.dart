import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:material_symbols_icons/symbols.dart';

import '../core/strings.dart';
import '../places/air.dart';
import '../places/place_text.dart';
import 'sky_parts.dart';
import 'widgets.dart';

class Weather {
  const Weather({
    required this.temp,
    required this.feels,
    required this.code,
    required this.day,
    required this.wind,
    required this.hi,
    required this.lo,
    required this.hours,
  });

  final double temp, feels, wind, hi, lo;
  final int code;
  final bool day;
  final List<({DateTime time, double temp, int code, int rain})> hours;
}

/// Current conditions from Open-Meteo (no key), cached per ~10 km cell.
class WeatherService {
  WeatherService._();
  static final WeatherService I = WeatherService._();

  final Map<String, (DateTime, Weather)> _cache = {};

  static String cell(double lat, double lon) =>
      '${(lat * 10).round()},${(lon * 10).round()}';

  Future<Weather?> at(double lat, double lon) async {
    final key = cell(lat, lon);
    final hit = _cache[key];
    if (hit != null && DateTime.now().difference(hit.$1).inMinutes < 20) {
      return hit.$2;
    }
    try {
      final r = await http
          .get(Uri.https('api.open-meteo.com', '/v1/forecast', {
            'latitude': lat.toStringAsFixed(3),
            'longitude': lon.toStringAsFixed(3),
            'current': 'temperature_2m,apparent_temperature,weather_code,'
                'is_day,wind_speed_10m',
            'hourly': 'temperature_2m,weather_code,precipitation_probability',
            'daily': 'temperature_2m_max,temperature_2m_min',
            'forecast_hours': '7',
            'forecast_days': '1',
            'timezone': 'auto',
          }))
          .timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return hit?.$2;
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final c = j['current'] as Map<String, dynamic>;
      final h = j['hourly'] as Map<String, dynamic>;
      final d = j['daily'] as Map<String, dynamic>;
      final times = (h['time'] as List).cast<String>();
      final w = Weather(
        temp: (c['temperature_2m'] as num).toDouble(),
        feels: (c['apparent_temperature'] as num).toDouble(),
        code: (c['weather_code'] as num).toInt(),
        day: c['is_day'] == 1,
        wind: (c['wind_speed_10m'] as num).toDouble(),
        hi: ((d['temperature_2m_max'] as List).first as num).toDouble(),
        lo: ((d['temperature_2m_min'] as List).first as num).toDouble(),
        hours: [
          for (var i = 0; i < times.length; i++)
            (
              time: DateTime.parse(times[i]),
              temp: ((h['temperature_2m'] as List)[i] as num).toDouble(),
              code: ((h['weather_code'] as List)[i] as num).toInt(),
              rain: (((h['precipitation_probability'] as List)[i] as num?) ?? 0)
                  .toInt(),
            ),
        ],
      );
      if (_cache.length > 32) _cache.clear();
      _cache[key] = (DateTime.now(), w);
      return w;
    } catch (_) {
      return hit?.$2;
    }
  }

  static (IconData, Color) look(int code, bool day) {
    if (code == 0) {
      return day
          ? (Symbols.sunny_rounded, const Color(0xFFF2A93B))
          : (Symbols.clear_night_rounded, const Color(0xFF9DB4FF));
    }
    if (code <= 2) {
      return day
          ? (Symbols.partly_cloudy_day_rounded, const Color(0xFFF2A93B))
          : (Symbols.partly_cloudy_night_rounded, const Color(0xFF9DB4FF));
    }
    if (code == 3) return (Symbols.cloud_rounded, const Color(0xFF9AA4B2));
    if (code == 45 || code == 48) {
      return (Symbols.foggy_rounded, const Color(0xFF9AA4B2));
    }
    if (code >= 51 && code <= 57) {
      return (Symbols.rainy_light_rounded, const Color(0xFF4A90E2));
    }
    if ((code >= 61 && code <= 67) || (code >= 80 && code <= 82)) {
      return (Symbols.rainy_rounded, const Color(0xFF3B7DDD));
    }
    if ((code >= 71 && code <= 77) || code == 85 || code == 86) {
      return (Symbols.weather_snowy_rounded, const Color(0xFF7FB8F0));
    }
    if (code >= 95) {
      return (Symbols.thunderstorm_rounded, const Color(0xFF8A5CF6));
    }
    return (Symbols.cloud_rounded, const Color(0xFF9AA4B2));
  }
}

/// Small glass chip with the local temperature; a tap unfolds the next
/// hours, feels-like and wind.
class WeatherChip extends StatefulWidget {
  const WeatherChip(
      {super.key, required this.lat, required this.lon, this.onSky});
  final double lat, lon;
  final VoidCallback? onSky;

  @override
  State<WeatherChip> createState() => _WeatherChipState();
}

class _WeatherChipState extends State<WeatherChip> {
  Weather? _w;
  Air? _air;
  bool _open = false;
  String _cell = '';
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _load();
    _tick = Timer.periodic(const Duration(minutes: 20), (_) => _load());
  }

  @override
  void didUpdateWidget(WeatherChip old) {
    super.didUpdateWidget(old);
    if (WeatherService.cell(widget.lat, widget.lon) != _cell) _load();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    _cell = WeatherService.cell(widget.lat, widget.lon);
    final cell = _cell;
    final air = AirService.I.at(widget.lat, widget.lon);
    final w = await WeatherService.I.at(widget.lat, widget.lon);
    if (!mounted || cell != _cell) return;
    if (w != null) setState(() => _w = w);
    final a = await air;
    if (mounted && cell == _cell) setState(() => _air = a);
  }

  @override
  Widget build(BuildContext context) {
    final w = _w;
    if (w == null) return const SizedBox.shrink();
    final t = luxThemeOf(context);
    final (icon, color) = WeatherService.look(w.code, w.day);
    final muted = t.onBackground.withValues(alpha: 0.62);
    final air = _air;
    final band = air == null ? null : AirService.band(air.aqi);
    String deg(double v) => '${v.round()}°';
    return LiquidGlass(
      radius: 20,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => setState(() => _open = !_open),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 20, color: color, fill: 1),
                      const SizedBox(width: 6),
                      Text(
                        deg(w.temp),
                        style: TextStyle(
                          color: t.onBackground,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (band != null) ...[
                        const SizedBox(width: 10),
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                              color: band.$1, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '${air!.aqi.round()}',
                          style: TextStyle(
                            color: t.onBackground,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (_open) ...[
                    const SizedBox(height: 8),
                    Text(
                      '↑${deg(w.hi)}  ↓${deg(w.lo)}  ·  ≈${deg(w.feels)}',
                      style: TextStyle(color: muted, fontSize: 12.5),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Symbols.air_rounded, size: 14, color: muted),
                        const SizedBox(width: 4),
                        Text(
                          '${w.wind.round()} ${S.of('kmh')}',
                          style: TextStyle(color: muted, fontSize: 12.5),
                        ),
                      ],
                    ),
                    if (band != null) ...[
                      const SizedBox(height: 2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Symbols.airwave_rounded, size: 14, color: muted),
                          const SizedBox(width: 4),
                          Text(
                            [
                              pt('airNow', {'b': pt(band.$2)}),
                              if (air!.pm25 != null)
                                'PM2.5 ${air.pm25!.round()} µg/m³',
                            ].join(' · '),
                            style: TextStyle(color: muted, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final h in w.hours.skip(1).take(6))
                          Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: Column(
                              children: [
                                Text(
                                  '${h.time.hour}h',
                                  style: TextStyle(color: muted, fontSize: 11),
                                ),
                                const SizedBox(height: 4),
                                Icon(
                                  WeatherService.look(h.code, true).$1,
                                  size: 18,
                                  color: WeatherService.look(h.code, true).$2,
                                  fill: 1,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  deg(h.temp),
                                  style: TextStyle(
                                    color: t.onBackground,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (h.rain >= 30)
                                  Text(
                                    '${h.rain}%',
                                    style: const TextStyle(
                                        color: Color(0xFF3B7DDD), fontSize: 10),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    if (widget.onSky != null) ...[
                      const SizedBox(height: 10),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onSky,
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.fromLTRB(10, 0, 14, 0),
                          decoration: BoxDecoration(
                            color: Night.ground,
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              MoonView(
                                  at: DateTime.now(),
                                  size: 26,
                                  south: widget.lat < 0),
                              const SizedBox(width: 10),
                              Text(
                                pt('skyTitle'),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: Night.text,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
