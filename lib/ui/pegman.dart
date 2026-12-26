/// The street-view figure: picked up from its button, carried over the map
/// with a pendulum swing, dropped onto a spot with a landing bounce.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'widgets.dart';

const _amber = Color(0xFFFFB020);
const _amberHi = Color(0xFFFFCB4D);
const _amberLo = Color(0xFFF08C00);
const _lift = 64.0;
const _hover = 30.0;
const _figW = 46.0, _figH = 62.0;

class PegmanFlight {
  PegmanFlight._(this.home, Offset finger)
      : _finger = finger,
        feet = home + const Offset(0, 14);

  final Offset home;
  Offset _finger;
  final Stopwatch _clock = Stopwatch()..start();
  OverlayEntry? _entry;
  int _phase = 0;
  double _at = 0, _last = 0, _angV = 0, _impact = -1;
  Offset _v = Offset.zero, _p0 = Offset.zero, _g = Offset.zero;

  Offset feet;
  double ang = 0, sx = 1, sy = 1, scale = 0.55, alpha = 1, spot = 0;

  /// Once dropped, the figure stands on a map point: this gives its place on
  /// screen while the map moves underneath.
  Offset? Function()? follow;

  /// The map draws the figure now; only the ground rings are left here.
  bool onMap = false;
  double _still = 1;
  void Function(Offset ground)? _onRest;
  Offset _rest = Offset.zero;
  double _restAt = 0;
  bool _rested = false;

  void _watchRest(double now) {
    final g = ground;
    if ((g - _rest).distance > 7) {
      _rest = g;
      _restAt = now;
      _rested = false;
    } else if (!_rested && now - _restAt > 0.16) {
      _rested = true;
      _onRest?.call(g);
    }
  }

  void _track() {
    final g = follow?.call();
    if (g == null || !g.isFinite) return;
    final d = g - _g;
    // Camera reports trail the map by a frame, so the rings hide on the move.
    _still = d.distance > 0.3 ? 0 : math.min(1, _still + 0.06);
    _g = g;
    _p0 += d;
    feet += d;
  }

  bool get held => _phase == 0;
  Offset get ground => _phase == 0 ? _finger + const Offset(0, -_lift) : _g;
  double get _now => _clock.elapsedMicroseconds / 1e6;

  void _set(int p) {
    _phase = p;
    _at = _now;
    _p0 = feet;
  }

  Future<void> drop() {
    _g = ground;
    _set(1);
    return Future.delayed(const Duration(milliseconds: 480));
  }

  /// Takes the figure back from the map, at its exact place.
  void lift(Offset? at) {
    follow = null;
    onMap = false;
    _still = 1;
    if (at == null) return;
    feet += at - _g;
    _g = at;
  }

  Future<void> vanish() {
    _set(2);
    return Future.delayed(const Duration(milliseconds: 300), _remove);
  }

  Future<void> fail() {
    _set(3);
    return Future.delayed(const Duration(milliseconds: 800), _remove);
  }

  void _remove() {
    _entry?.remove();
    _entry = null;
  }

  void _swing(double target, double dt) {
    final a = (target - ang) * 190 - _angV * 12;
    _angV += a * dt;
    ang += _angV * dt;
  }

  void _tick() {
    final now = _now;
    final dt = (now - _last).clamp(0.0, 1 / 30);
    _last = now;
    final t = now - _at;
    if (_phase == 0) {
      _watchRest(now);
    } else if (_phase < 3) {
      _track();
    }
    switch (_phase) {
      case 0:
        final target = _finger + const Offset(0, -_lift - _hover);
        _v += ((target - feet) * 420.0 - _v * 34.0) * dt;
        feet += _v * dt;
        scale = 0.55 +
            0.45 * Curves.easeOutBack.transform((now / 0.26).clamp(0.0, 1.0));
        _swing((_v.dx / 2400).clamp(-0.6, 0.6), dt);
        spot = ((now - 0.06) / 0.22).clamp(0.0, 1.0);
      case 1:
        const d = 0.19;
        final u = (t / d).clamp(0.0, 1.0);
        feet = Offset(
          ui.lerpDouble(_p0.dx, _g.dx, Curves.easeOut.transform(u))!,
          ui.lerpDouble(_p0.dy, _g.dy, u * u)!,
        );
        scale = 1;
        _swing(0, dt);
        if (u >= 1) {
          if (_impact < 0) {
            _impact = now;
            HapticFeedback.lightImpact();
          }
          final w = ((t - d) / 0.32).clamp(0.0, 1.0);
          final sq = 0.24 * (1 - w) * (1 - w) * math.cos(3 * math.pi * w);
          sy = 1 - sq;
          sx = 1 + sq * 0.6;
        }
      case 2:
        final u = Curves.easeIn.transform((t / 0.28).clamp(0.0, 1.0));
        scale = 1 - 0.75 * u;
        alpha = 1 - u;
        spot = 1 - u;
      case 3:
        if (t < 0.3) {
          ang = 0.24 * math.sin(t / 0.3 * 3 * math.pi) * (1 - t / 0.3);
        } else {
          final u = Curves.easeInOutCubic
              .transform(((t - 0.3) / 0.45).clamp(0.0, 1.0));
          feet = Offset.lerp(_p0, home + const Offset(0, 14), u)!;
          ang = 0;
          sx = sy = 1;
          scale = 1 - 0.45 * u;
          alpha = 1 - 0.9 * u;
          spot = 1 - u;
        }
    }
  }
}

class PegmanButton extends StatefulWidget {
  const PegmanButton({
    super.key,
    required this.active,
    required this.onTap,
    required this.onPick,
    required this.onDrop,
    this.onRest,
  });

  final bool active;
  final VoidCallback onTap;
  final VoidCallback onPick;
  final Future<void> Function(PegmanFlight flight) onDrop;

  /// The figure is held still over a spot: a good moment to look ahead.
  final void Function(Offset ground)? onRest;

  @override
  State<PegmanButton> createState() => _PegmanButtonState();
}

class _PegmanButtonState extends State<PegmanButton> {
  PegmanFlight? _flight;

  void _start(DragStartDetails d) {
    if (_flight != null) return;
    final box = context.findRenderObject()! as RenderBox;
    final f = PegmanFlight._(
        box.localToGlobal(box.size.center(Offset.zero)), d.globalPosition);
    f._onRest = widget.onRest;
    f._entry = OverlayEntry(builder: (_) => _FlightView(flight: f));
    Overlay.of(context).insert(f._entry!);
    HapticFeedback.selectionClick();
    setState(() => _flight = f);
    widget.onPick();
  }

  Future<void> _end() async {
    final f = _flight;
    if (f == null || !f.held) return;
    try {
      await widget.onDrop(f);
    } finally {
      if (mounted) setState(() => _flight = null);
    }
  }

  Future<void> _cancel() async {
    final f = _flight;
    if (f == null || !f.held) return;
    f._g = f.feet;
    await f.fail();
    if (mounted) setState(() => _flight = null);
  }

  @override
  void dispose() {
    _flight?._remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onPanStart: _start,
      onPanUpdate: (d) => _flight?._finger = d.globalPosition,
      onPanEnd: (_) => _end(),
      onPanCancel: _cancel,
      child: AnimatedOpacity(
        opacity: _flight != null ? 0.4 : 1,
        duration: const Duration(milliseconds: 180),
        child: RoundFab(
          icon: Symbols.directions_walk_rounded,
          active: widget.active,
          onTap: widget.onTap,
        ),
      ),
    );
  }
}

class _FlightView extends StatefulWidget {
  const _FlightView({required this.flight});
  final PegmanFlight flight;

  @override
  State<_FlightView> createState() => _FlightViewState();
}

class _FlightViewState extends State<_FlightView>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((_) {
    widget.flight._tick();
    setState(() {});
  });

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.flight;
    final s = f.scale;
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _GroundPainter(f),
        child: Stack(
          children: [
            Positioned(
              left: f.feet.dx - _figW / 2,
              top: f.feet.dy - _figH,
              child: Opacity(
                opacity: f.onMap ? 0 : f.alpha.clamp(0.0, 1.0),
                child: Transform.rotate(
                  angle: f.ang,
                  alignment: const Alignment(0, -0.3),
                  child: Transform(
                    alignment: Alignment.bottomCenter,
                    transform: Matrix4.diagonal3Values(f.sx * s, f.sy * s, 1),
                    child: const _Figure(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroundPainter extends CustomPainter {
  _GroundPainter(this.f);
  final PegmanFlight f;

  @override
  void paint(Canvas canvas, Size size) {
    final g = f.ground;
    final now = f._now;
    final h = (g.dy - f.feet.dy).clamp(0.0, 120.0);
    final k = f.spot * (f.held ? 1 : f._still);
    if (k <= 0) return;

    if (f.held) {
      final p = 1 + 0.07 * math.sin(now * 2 * math.pi * 1.1);
      final r = Rect.fromCenter(center: g, width: 38 * p, height: 15 * p);
      canvas.drawOval(
          r, Paint()..color = _amber.withValues(alpha: 0.22 * k));
      canvas.drawOval(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = _amber.withValues(alpha: 0.95 * k),
      );
    }

    final w = 26 * (1 - h / 220) * f.scale;
    canvas.drawOval(
      Rect.fromCenter(center: g, width: w, height: w * 0.38),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.34 * (1 - h / 160) * k)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );

    if (f._impact < 0) return;
    final since = now - f._impact;
    void ring(double t0, double dur, double r0, double r1, double a0) {
      final u = (since - t0) / dur;
      if (u < 0 || u > 1) return;
      final e = Curves.easeOutCubic.transform(u);
      final r = ui.lerpDouble(r0, r1, e)!;
      canvas.drawOval(
        Rect.fromCenter(center: g, width: r * 2, height: r * 0.84),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6 * (1 - u) + 0.6
          ..color = _amber.withValues(alpha: a0 * (1 - u) * k),
      );
    }

    ring(0, 0.62, 10, 62, 0.85);
    ring(0.14, 0.62, 8, 44, 0.6);
    if (f._phase == 1 && since > 0.6) {
      final loop = (since - 0.6) % 1.1;
      ring(since - loop, 1.1, 10, 40, 0.55);
    }
  }

  @override
  bool shouldRepaint(_GroundPainter old) => true;
}

class _Figure extends StatelessWidget {
  const _Figure();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: _figW,
      height: _figH,
      child: CustomPaint(
        painter: _PinPainter(),
        child: Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: EdgeInsets.only(top: 8),
            child: Icon(Symbols.directions_walk_rounded,
                size: 29, color: Colors.white, fill: 1, weight: 600),
          ),
        ),
      ),
    );
  }
}

/// The standing figure as a picture for the map; its tip is the bottom edge.
Future<Uint8List> pegmanPng(double dpr) async {
  const pad = 8.0;
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec)
    ..scale(dpr)
    ..translate(pad, pad);
  const _PinPainter().paint(canvas, const Size(_figW, _figH));
  const icon = Symbols.directions_walk_rounded;
  final tp = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontSize: 29,
        height: 1,
        color: Colors.white,
        fontVariations: const [
          ui.FontVariation('FILL', 1),
          ui.FontVariation('wght', 600),
        ],
      ),
    ),
  )..layout();
  tp.paint(canvas, Offset((_figW - tp.width) / 2, 8));
  final img = await rec.endRecording().toImage(
      ((_figW + pad * 2) * dpr).round(), ((_figH + pad) * dpr).round());
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return data!.buffer.asUint8List();
}

class _PinPainter extends CustomPainter {
  const _PinPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, 22.5);
    const r = 21.0;
    final tip = Offset(size.width / 2, size.height - 1);
    final a = math.asin(r / (tip.dy - c.dy));
    final pin = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(c.dx - r * math.cos(a), c.dy + r * math.sin(a))
      ..arcTo(Rect.fromCircle(center: c, radius: r), math.pi - a,
          math.pi + 2 * a, false)
      ..close();
    canvas.drawShadow(pin, Colors.black, 5, false);
    canvas.drawPath(
      pin,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_amberHi, _amber, _amberLo],
          stops: [0, 0.5, 1],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      pin,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_PinPainter old) => false;
}
