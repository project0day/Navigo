import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/dlog.dart';
import '../core/sky.dart';
import '../places/place_text.dart';
import '../places/space.dart';
import 'sky_parts.dart';

const _rad = math.pi / 180;

/// The turning Earth with day, night and the station. Pops with the latitude
/// and longitude to open on the map, if asked.
class EarthPage extends StatefulWidget {
  const EarthPage({super.key, required this.lat, required this.lon, this.me});
  final double lat, lon;
  final (double, double)? me;

  @override
  State<EarthPage> createState() => _EarthPageState();
}

class _EarthPageState extends State<EarthPage>
    with SingleTickerProviderStateMixin {
  late double _lat = widget.lat.clamp(-75.0, 75.0), _lon = widget.lon;
  double _zoom = 1, _zoom0 = 1;
  double _vx = 0, _vy = 0;
  late final Ticker _spin;
  Duration _spunAt = Duration.zero;

  /// Minutes of the local day, null follows the clock.
  double? _minute;
  Timer? _clock;

  ui.FragmentShader? _shader;
  ui.Image? _day, _night, _clouds, _fires;
  late final ui.Image _blank;
  bool _lightsOn = true, _cloudsOn = false, _firesOn = false;
  Satellite? _iss;

  @override
  void initState() {
    super.initState();
    _spin = createTicker(_coast);
    final rec = ui.PictureRecorder();
    Canvas(rec);
    final pic = rec.endRecording();
    _blank = pic.toImageSync(1, 1);
    pic.dispose();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _minute == null) setState(() {});
    });
    _load();
  }

  Future<void> _load() async {
    Space.I.station().then((s) {
      if (mounted) setState(() => _iss = s);
    });
    try {
      final (program, day, night) = await (
        ui.FragmentProgram.fromAsset('shaders/earth.frag'),
        assetImage('assets/sky/earth.jpg'),
        assetImage('assets/sky/night.jpg'),
      ).wait;
      if (!mounted) {
        day.dispose();
        night.dispose();
        return;
      }
      setState(() {
        _shader = program.fragmentShader();
        _day = day;
        _night = night;
      });
    } catch (e) {
      DLog.w('sky', 'globe $e');
    }
  }

  Future<void> _picture(bool clouds) async {
    if ((clouds ? _clouds : _fires) != null) return;
    final b = await (clouds ? Space.I.cloudPicture() : Space.I.firePicture());
    if (b == null || !mounted) return;
    try {
      final img = await decodeImage(b);
      if (!mounted) return img.dispose();
      setState(() => clouds ? _clouds = img : _fires = img);
    } catch (e) {
      DLog.w('sky', 'picture $e');
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    _spin.dispose();
    _shader?.dispose();
    for (final i in [_day, _night, _clouds, _fires, _blank]) {
      i?.dispose();
    }
    super.dispose();
  }

  DateTime get _at {
    final now = DateTime.now(), m = _minute;
    if (m == null) return now;
    return DateTime(now.year, now.month, now.day)
        .add(Duration(seconds: (m * 60).round()));
  }

  void _turn(double dx, double dy, double r) {
    _lon = turnDeg(0, _lon - dx / r / _rad / math.max(0.35, math.cos(_lat * _rad)));
    _lat = (_lat + dy / r / _rad).clamp(-85.0, 85.0);
  }

  void _coast(Duration t) {
    final dt = (t - _spunAt).inMicroseconds / 1e6;
    _spunAt = t;
    if (dt <= 0 || dt > 0.1) return;
    setState(() => _turn(_vx * dt, _vy * dt, _radius));
    final k = math.exp(-dt / 0.55);
    _vx *= k;
    _vy *= k;
    if (_vx.abs() + _vy.abs() < 6) _spin.stop();
  }

  double _radius = 200;

  @override
  Widget build(BuildContext context) {
    final at = _at;
    final now = DateTime.now();
    return NightPage(
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth, h = box.maxHeight;
          _radius = math.min(w * 0.54, h * 0.33) * _zoom;
          final center = Offset(w / 2, h * 0.43);
          final ready = _shader != null;
          return Stack(
            fit: StackFit.expand,
            children: [
              const Positioned.fill(child: StarDust()),
              Positioned.fill(
                child: GestureDetector(
                  onScaleStart: (_) {
                    _spin.stop();
                    _zoom0 = _zoom;
                  },
                  onScaleUpdate: (d) => setState(() {
                    _zoom = (_zoom0 * d.scale).clamp(0.8, 3.4);
                    _turn(d.focalPointDelta.dx, d.focalPointDelta.dy, _radius);
                  }),
                  onScaleEnd: (d) {
                    final v = d.velocity.pixelsPerSecond;
                    if (v.distance < 60 || d.pointerCount > 0) return;
                    _vx = v.dx.clamp(-2600.0, 2600.0);
                    _vy = v.dy.clamp(-2600.0, 2600.0);
                    _spunAt = Duration.zero;
                    if (!_spin.isActive) _spin.start();
                  },
                  child: AnimatedOpacity(
                    opacity: ready ? 1 : 0,
                    duration: const Duration(milliseconds: 500),
                    child: !ready
                        ? const SizedBox.expand()
                        : RepaintBoundary(
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _GlobePainter(
                                shader: _shader!,
                                day: _day!,
                                night: _night!,
                                clouds: _clouds ?? _blank,
                                fires: _fires ?? _blank,
                                lights: _lightsOn,
                                cloudsOn: _cloudsOn && _clouds != null,
                                firesOn: _firesOn && _fires != null,
                                center: center,
                                radius: _radius,
                                lat: _lat,
                                lon: _lon,
                                at: at,
                                iss: _iss,
                                me: widget.me,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.topCenter,
                child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Row(
                    children: [
                      const NightBack(),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              pt('earthTitle'),
                              style: const TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                color: Night.text,
                              ),
                            ),
                            Text(
                              _cloudsOn || _firesOn
                                  ? pt('earthDate', {
                                      'd': dayMonth(now.subtract(
                                          const Duration(hours: 30))),
                                    })
                                  : '${dayMonth(at)}, ${hm(at)}',
                              style: const TextStyle(
                                  fontSize: 13.5, color: Night.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 14 + MediaQuery.paddingOf(context).bottom,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _panel(at),
                    const SizedBox(height: 10),
                    NightButton(
                      icon: Symbols.map_rounded,
                      text: pt('earthOpen'),
                      onTap: () => Navigator.of(context).pop((_lat, _lon)),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _panel(DateTime at) {
    const label = TextStyle(
      fontSize: 13,
      color: Night.muted,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: Night.card.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 26,
            child: Stack(
              alignment: Alignment.center,
              children: [
                const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('00:00', style: label)),
                Text(
                  hm(at),
                  style: label.copyWith(
                    color: Night.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: _minute == null
                      ? const Text('24:00', style: label)
                      : GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _minute = null),
                          child: Padding(
                            padding: const EdgeInsets.only(left: 20),
                            child: Text(
                              pt('earthNow'),
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: Night.warm,
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 5,
              activeTrackColor: Night.cool,
              inactiveTrackColor: Night.cardOn,
              thumbColor: Night.warm,
              overlayColor: Night.warm.withValues(alpha: 0.16),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
            ),
            child: Slider(
              max: 1440,
              value: (at.hour * 60 + at.minute + at.second / 60)
                  .clamp(0, 1440)
                  .toDouble(),
              onChanged: (v) => setState(() => _minute = math.min(v, 1439.9)),
            ),
          ),
          Row(
            children: [
              _chip(pt('earthLights'), _lightsOn,
                  () => setState(() => _lightsOn = !_lightsOn)),
              _chip(pt('earthClouds'), _cloudsOn, () {
                setState(() => _cloudsOn = !_cloudsOn);
                _picture(true);
              }, busy: _cloudsOn && _clouds == null),
              _chip(pt('earthFires'), _firesOn, () {
                setState(() => _firesOn = !_firesOn);
                _picture(false);
              }, busy: _firesOn && _fires == null),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(String text, bool on, VoidCallback tap, {bool busy = false}) =>
      Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: tap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 44,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? Night.cardOn : Night.cardOn.withValues(alpha: 0),
                borderRadius: BorderRadius.circular(22),
              ),
              child: busy
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Night.warm),
                    )
                  : Text(
                      text,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: on ? Night.text : Night.muted,
                      ),
                    ),
            ),
          ),
        ),
      );
}

class _GlobePainter extends CustomPainter {
  _GlobePainter({
    required this.shader,
    required this.day,
    required this.night,
    required this.clouds,
    required this.fires,
    required this.lights,
    required this.cloudsOn,
    required this.firesOn,
    required this.center,
    required this.radius,
    required this.lat,
    required this.lon,
    required this.at,
    required this.iss,
    required this.me,
  });

  final ui.FragmentShader shader;
  final ui.Image day, night, clouds, fires;
  final bool lights, cloudsOn, firesOn;
  final Offset center;
  final double radius, lat, lon;
  final DateTime at;
  final Satellite? iss;
  final (double, double)? me;

  /// Screen position and depth of a point [up] Earth radii from the centre.
  (Offset, double) _spot(double la, double lo, [double up = 1]) {
    final p = la * _rad, d = (lo - lon) * _rad, c = lat * _rad;
    final x = math.cos(p) * math.sin(d) * up;
    final y0 = math.sin(p) * up, z0 = math.cos(p) * math.cos(d) * up;
    final y = y0 * math.cos(c) - z0 * math.sin(c);
    final z = y0 * math.sin(c) + z0 * math.cos(c);
    return (center + Offset(x, -y) * radius, z);
  }

  bool _hidden((Offset, double) s) =>
      s.$2 < 0 && (s.$1 - center).distance < radius;

  @override
  void paint(Canvas canvas, Size size) {
    final (sLat, sLon) = under(sunAt(at), at);
    var i = 0;
    for (final v in [
      center.dx, center.dy, radius, lat * _rad, lon * _rad, //
      sLat * _rad, sLon * _rad,
      lights ? 1.0 : 0.0, cloudsOn ? 1.0 : 0.0, firesOn ? 1.0 : 0.0,
    ]) {
      shader.setFloat(i++, v);
    }
    for (final (k, img) in [day, night, clouds, fires].indexed) {
      shader.setImageSampler(k, img, filterQuality: FilterQuality.medium);
    }
    canvas.drawRect(
      Rect.fromCircle(center: center, radius: radius * 1.17)
          .intersect(Offset.zero & size),
      Paint()..shader = shader,
    );

    if (me case (final a, final b)) {
      final s = _spot(a, b);
      if (s.$2 > 0) {
        canvas.drawCircle(s.$1, 6, Paint()..color = Colors.white);
        canvas.drawCircle(s.$1, 4.2, Paint()..color = Night.route);
      }
    }

    final sat = iss;
    final here = sat?.at(at.toUtc());
    if (sat == null || here == null) return;
    final up = 1 + here.height / 6371;
    final dot = Paint()..color = Night.warm.withValues(alpha: 0.85);
    // Half an orbit behind and ahead, as evenly spaced dots.
    for (var m = -92; m <= 92; m++) {
      if (m.abs() < 2) continue;
      final p = sat.at(at.toUtc().add(Duration(seconds: m * 30)));
      if (p == null) continue;
      final s = _spot(p.lat, p.lon, up);
      if (_hidden(s)) continue;
      dot.color =
          Night.warm.withValues(alpha: m < 0 ? 0.25 + 0.3 * (1 + m / 92) : 0.85);
      canvas.drawCircle(s.$1, m < 0 ? 1.1 : 1.5, dot);
    }
    final s = _spot(here.lat, here.lon, up);
    if (_hidden(s)) return;
    canvas.drawCircle(
        s.$1, 13, Paint()..color = Night.warm.withValues(alpha: 0.25));
    canvas.drawCircle(s.$1, 6, Paint()..color = Night.warm);

    final r = 6371 + here.height;
    final v = (math.sqrt(398600.4418 / r) * 36).round() * 100;
    final t = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: pt('issTag', {
          'v': '$v'.replaceAllMapped(
              RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]} '),
        }),
        style: const TextStyle(
            fontSize: 12.5, fontWeight: FontWeight.w700, color: Night.text),
      ),
    )..layout();
    final box = Size(t.width + 22, 28);
    final at0 = Offset(
      (s.$1.dx + 14).clamp(8.0, math.max(8.0, size.width - box.width - 8)),
      s.$1.dy - 46,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(at0 & box, const Radius.circular(14)),
      Paint()..color = Night.card.withValues(alpha: 0.92),
    );
    t.paint(canvas, at0 + Offset(11, (box.height - t.height) / 2));
    t.dispose();
  }

  @override
  bool shouldRepaint(_GlobePainter o) => true;
}
