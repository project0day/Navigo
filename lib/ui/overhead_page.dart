import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/dlog.dart';
import '../core/sky.dart';
import '../places/place_text.dart';
import '../places/space.dart';
import '../places/swarm.dart';
import 'sky_parts.dart';

/// The sky above the user right now and the passes worth looking up for.
class OverheadPage extends StatefulWidget {
  const OverheadPage({super.key, required this.lat, required this.lon});
  final double lat, lon;

  @override
  State<OverheadPage> createState() => _OverheadPageState();
}

class _OverheadPageState extends State<OverheadPage> {
  Swarm? _swarm;
  Timer? _tick;
  StreamSubscription<CompassEvent>? _compass;
  final _heading = ValueNotifier<double>(0);
  final _above = ValueNotifier<List<Overhead>>(const []);
  final _count = ValueNotifier<int?>(null);
  List<Flyby>? _next;
  Map<DateTime, int> _clouds = const {};
  bool _busy = false, _failed = false;

  @override
  void initState() {
    super.initState();
    _compass = FlutterCompass.events?.listen((e) {
      final h = e.heading;
      if (h == null || h.isNaN) return;
      // The sensor trembles by a degree or two.
      final d = turnDeg(0, h - _heading.value);
      if (d.abs() > 0.8) _heading.value = turnDeg(0, _heading.value + d * 0.25);
    }, onError: (_) {});
    _load();
  }

  Future<void> _load() async {
    unawaited(Space.I.clouds(widget.lat, widget.lon).then((c) {
      if (mounted) setState(() => _clouds = c);
    }));
    final (a, b) = await (Space.I.starlink(), Space.I.stations()).wait;
    if (!mounted) return;
    if (a == null && b == null) return setState(() => _failed = true);
    final s = await Swarm.start(a, b);
    if (!mounted) return s?.close();
    _swarm = s;
    await _look();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _look());
    final n = await s?.flybys(DateTime.now(), widget.lat, widget.lon);
    if (!mounted) return;
    DLog.w('sky', 'overhead ${s?.length} passes ${n?.length}');
    setState(() => _next = n ?? const []);
  }

  Future<void> _look() async {
    if (_busy || !mounted) return;
    _busy = true;
    final got = await _swarm?.above(DateTime.now(), widget.lat, widget.lon);
    _busy = false;
    if (!mounted || got == null) return;
    _above.value = got;
    _count.value = got.where((o) => o.index >= 0).length;
  }

  @override
  void dispose() {
    _tick?.cancel();
    _compass?.cancel();
    _swarm?.close();
    _heading.dispose();
    _above.dispose();
    _count.dispose();
    super.dispose();
  }

  String _dir(double az) => pt('dirs').split(',')[((az + 22.5) ~/ 45) % 8];

  int? _cover(DateTime t) {
    final u = t.toUtc();
    return _clouds[DateTime.utc(u.year, u.month, u.day, u.hour)];
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final side = math.min(w - 40, 420.0);
    const muted = TextStyle(fontSize: 13.5, height: 1.4, color: Night.muted);
    return NightPage(
      child: Stack(
        children: [
          const Positioned.fill(child: StarDust()),
          SafeArea(
            bottom: false,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                  20, 10, 20, 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                Row(
                  children: [
                    const NightBack(),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pt('overTitle'),
                            style: const TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              color: Night.text,
                            ),
                          ),
                          ValueListenableBuilder(
                            valueListenable: _count,
                            builder: (_, n, _) => Text(
                              _failed
                                  ? pt('issNoData')
                                  : n == null
                                      ? '…'
                                      : pt('overCount', {'n': '$n'}),
                              style: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Center(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size.square(side),
                      painter: _DomePainter(
                          _above, _heading, widget.lat, widget.lon),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(pt('overHelp'), style: muted),
                const SizedBox(height: 22),
                Text(
                  pt('overNext'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Night.text,
                  ),
                ),
                const SizedBox(height: 4),
                if (_next == null && !_failed)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Center(
                      child: SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(
                            strokeWidth: 2.4, color: Night.warm),
                      ),
                    ),
                  )
                else if (_next?.isEmpty ?? true)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(pt(_failed ? 'issNoData' : 'overNone'),
                        style: muted),
                  )
                else
                  for (final f in _next!) _row(f),
                const SizedBox(height: 12),
                Text(pt('overOnly'), style: muted),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(Flyby f) {
    final p = f.pass;
    final cover = _cover(p.peak);
    final today = p.start.toLocal().day == DateTime.now().day;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Night.line))),
      child: Row(
        children: [
          Icon(
            f.count > 1
                ? Symbols.more_horiz_rounded
                : Symbols.satellite_alt_rounded,
            size: 24,
            color: f.count > 1 ? Night.cool : Night.warm,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  f.count > 1 ? pt('overTrain', {'n': '${f.count}'}) : f.name,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: Night.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    pt('overWay', {
                      'a': _dir(p.from.az),
                      'b': _dir(p.to.az),
                      'h': '${p.top.alt.round()}',
                    }),
                    if (cover != null) pt('overCloud', {'p': '$cover'}),
                  ].join(', '),
                  style: const TextStyle(fontSize: 13.5, color: Night.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                hm(p.start),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Night.text,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (!today)
                Text(dayMonth(p.start),
                    style: const TextStyle(fontSize: 12, color: Night.muted)),
            ],
          ),
        ],
      ),
    );
  }
}

class _DomePainter extends CustomPainter {
  _DomePainter(this.above, this.heading, this.lat, this.lon)
      : super(repaint: Listenable.merge([above, heading]));
  final ValueNotifier<List<Overhead>> above;
  final ValueNotifier<double> heading;
  final double lat, lon;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2 - 16;
    Offset spot(SkyPoint p) {
      final a = (p.az - heading.value) * math.pi / 180;
      final d = (1 - p.alt.clamp(0, 90) / 90) * r;
      return c + Offset(math.sin(a), -math.cos(a)) * d;
    }

    final now = DateTime.now();
    final sun = sunPoint(now, lat, lon);
    final day = ((sun.alt + 8) / 14).clamp(0.0, 1.0);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = ui.Gradient.radial(c, r, [
          Color.lerp(const Color(0xFF0C1428), const Color(0xFF1E4C86), day)!,
          Color.lerp(const Color(0xFF16233F), const Color(0xFF4F86BE), day)!,
        ]),
    );
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.white.withValues(alpha: 0.12);
    for (final k in const [1 / 3, 2 / 3]) {
      canvas.drawCircle(c, r * k, ring);
    }
    canvas.drawCircle(
        c, r, ring..color = Colors.white.withValues(alpha: 0.3));

    final dim = <double>[], lit = <double>[];
    for (final o in above.value) {
      if (o.index < 0) continue;
      final p = spot(o.at);
      (o.lit ? lit : dim)
        ..add(p.dx)
        ..add(p.dy);
    }
    void dots(List<double> l, double w, double alpha) => canvas.drawRawPoints(
          ui.PointMode.points,
          Float32List.fromList(l),
          Paint()
            ..strokeWidth = w
            ..strokeCap = StrokeCap.round
            ..color = Colors.white.withValues(alpha: alpha),
        );
    dots(dim, 2.2, 0.3);
    dots(lit, 2.8, 0.85);

    if (sun.alt > 0) {
      canvas.drawCircle(spot(sun), 9, Paint()..color = Night.warm);
    }
    final moon = moonPoint(now, lat, lon);
    if (moon.alt > 0) {
      canvas.drawCircle(
          spot(moon), 7.5, Paint()..color = const Color(0xFFDDE3EE));
    }
    for (final o in above.value) {
      if (o.index >= 0) continue;
      final p = spot(o.at);
      canvas.drawCircle(
          p, 12, Paint()..color = Night.warm.withValues(alpha: 0.28));
      canvas.drawCircle(p, 5.5, Paint()..color = Night.warm);
      _text(canvas, o.index == -1 ? 'ISS' : 'Tiangong', p - const Offset(0, 22),
          Night.text, 12.5);
    }

    final names = pt('dirs').split(',');
    for (var i = 0; i < 4; i++) {
      final a = (i * 90 - heading.value) * math.pi / 180;
      final p = c + Offset(math.sin(a), -math.cos(a)) * r;
      canvas.drawCircle(p, 14, Paint()..color = Night.card);
      _text(canvas, names[i * 2], p, i == 0 ? Night.warm : Night.text, 14);
    }
  }

  void _text(Canvas canvas, String s, Offset at, Color color, double size) {
    final t = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: s,
        style: TextStyle(
            fontSize: size, fontWeight: FontWeight.w800, color: color),
      ),
    )..layout();
    t.paint(canvas, at - Offset(t.width / 2, t.height / 2));
    t.dispose();
  }

  @override
  bool shouldRepaint(_DomePainter o) => o.above != above;
}
