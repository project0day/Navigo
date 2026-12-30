/// What moves over the map: the user, the marker of guidance and a chosen
/// place. As symbols of the map each step of theirs would have every label
/// step aside anew.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'gl/gl.dart';
import 'poi_chips.dart' show kChosenDisc;
import 'sprites.dart' show kPinTip;

const _blue = Color(0xFF3D8BFF);

class OverMap extends ChangeNotifier {
  // ── The user ──────────────────────────────────────────────────────────
  /// Pictures of the markers by name.
  final Map<String, ui.Image> pictures = {};

  LatLng? _me, _from, _to;
  double _part = 1;
  Ticker? _glide;
  Duration _last = Duration.zero;

  /// How far off the place may be, in metres.
  double accuracy = 0;

  /// Where the phone or the marker points; null when nobody knows.
  double? bearing;

  /// Where the phone looks while the marker keeps the way it went.
  double? facing;

  /// The marker shown; null for the plain dot.
  String? marker;

  /// The marker stands up from the ground of a tilted map as a solid.
  bool solid = false;

  LatLng? get me => _me;

  /// Shows the user at [at]; null hides them. A short way is glided.
  void showMe(LatLng? at,
      {String? marker, double? bearing, double? facing, double accuracy = 0}) {
    this.marker = marker;
    this.bearing = bearing;
    this.facing = facing;
    this.accuracy = accuracy;
    final now = _me;
    if (at == null || now == null || _far(now, at)) {
      _glide?.stop();
      _me = _to = at;
    } else if (at != _to) {
      _from = now;
      _to = at;
      _part = 0;
      final t = _glide ??= Ticker(_step);
      if (!t.isActive) {
        _last = Duration.zero;
        t.start();
      }
    }
    notifyListeners();
  }

  /// Puts the marker of guidance; its camera moves it frame by frame.
  void put(String marker, LatLng at, double bearing, List<LatLng> tail) {
    _glide?.stop();
    this
      ..marker = marker
      ..bearing = bearing
      ..accuracy = 0;
    _me = _to = at;
    _tail = tail;
    notifyListeners();
  }

  static bool _far(LatLng a, LatLng b) =>
      (a.latitude - b.latitude).abs() > 0.002 ||
      (a.longitude - b.longitude).abs() > 0.003;

  void _step(Duration t) {
    final dt = (t - _last).inMicroseconds / 1e6;
    _last = t;
    final a = _from!, b = _to!;
    _part = math.min(1, _part + dt / 0.95);
    _me = LatLng(a.latitude + (b.latitude - a.latitude) * _part,
        a.longitude + (b.longitude - a.longitude) * _part);
    if (_part >= 1) _glide!.stop();
    notifyListeners();
  }

  /// The road right behind the marker, already driven.
  List<LatLng> _tail = const [];
  Color tailColor = const Color(0xFF5E6B80);

  void clearTail() {
    if (_tail.isEmpty) return;
    _tail = const [];
    notifyListeners();
  }

  // ── A route on its way in ─────────────────────────────────────────────
  List<LatLng> _grow = const [];
  double _grown = 0;
  Color _growColor = _blue, _growCasing = const Color(0xFFFFFFFF);
  Ticker? _growing;
  Completer<void>? _whole;

  /// Draws [line] from its start to its end, then leaves it standing until
  /// [dropGrow].
  Future<void> grow(List<LatLng> line, {required Color color, required Color casing}) {
    dropGrow();
    _growColor = color;
    _growCasing = casing;
    // A few hundred points are plenty for half a second.
    final every = (line.length / 400).ceil();
    _grow = [
      for (var i = 0; i < line.length - 1; i += every) line[i],
      line.last,
    ];
    final whole = _whole = Completer<void>();
    _growing = Ticker((t) {
      final k = math.min(1.0, t.inMicroseconds / 560000);
      _grown = 1 - math.pow(1 - k, 2.4).toDouble();
      if (k >= 1) skipGrow();
      notifyListeners();
    })
      ..start();
    return whole.future;
  }

  /// Shows the whole route now.
  void skipGrow() {
    if (_grow.isEmpty) return;
    _grown = 1;
    _growing?.dispose();
    _growing = null;
    if (_whole case final w? when !w.isCompleted) w.complete();
    notifyListeners();
  }

  void dropGrow() {
    if (_grow.isEmpty) return;
    skipGrow();
    _grow = const [];
    notifyListeners();
  }

  // ── Arrived ───────────────────────────────────────────────────────────
  LatLng? _pulseAt;
  double _pulse = 0;
  Ticker? _beat;

  /// Three soft rings around the goal.
  void pulse(LatLng at) {
    _beat?.dispose();
    _pulseAt = at;
    _pulse = 0;
    _beat = Ticker((t) {
      _pulse = t.inMicroseconds / 1.3e6;
      if (_pulse >= 3) {
        _pulseAt = null;
        _beat?.dispose();
        _beat = null;
      }
      notifyListeners();
    })
      ..start();
  }

  // ── The ends of the way ───────────────────────────────────────────────
  List<(LatLng, String)> _pins = const [];

  /// Places and the names of their pictures.
  set pins(List<(LatLng, String)> v) {
    _pins = v;
    notifyListeners();
  }

  // ── The chosen place ──────────────────────────────────────────────────
  ui.Image? _chosen;
  LatLng? _chosenAt;
  double _size = 0;

  void showChosen(ui.Image picture, LatLng at) {
    _chosen = picture;
    _chosenAt = at;
    notifyListeners();
  }

  /// From nothing to its full size and a little beyond.
  double get chosenSize => _size;
  set chosenSize(double v) {
    _size = v;
    notifyListeners();
  }

  @override
  void dispose() {
    _glide?.dispose();
    _growing?.dispose();
    _beat?.dispose();
    super.dispose();
  }
}

class OverMapLayer extends StatelessWidget {
  const OverMapLayer({super.key, required this.map, required this.over});
  final MapLibreMapController map;
  final OverMap over;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _Painter(map, over, MediaQuery.devicePixelRatioOf(context)),
          ),
        ),
      );
}

class _Painter extends CustomPainter {
  _Painter(this.c, this.over, this.dpr)
      : super(repaint: Listenable.merge([c.map, over]));
  final MapLibreMapController c;
  final OverMap over;
  final double dpr;

  static const _dot = 8.5, _cone = 46.0;

  @override
  void paint(Canvas canvas, Size size) {
    _grow(canvas);
    _tail(canvas);
    _pulse(canvas);
    _pins(canvas, size);
    _me(canvas, size);
    final img = over._chosen, at = over._chosenAt;
    if (img == null || at == null || over._size <= 0) return;
    final p = c.map.toScreen(at);
    if (p == null || !(Offset.zero & size).inflate(120).contains(p)) return;
    final k = 56 / kChosenDisc * over._size;
    final w = img.width * k, h = img.height * k;
    // Grows out of the very point it marks.
    _picture(canvas, img, Rect.fromLTWH(p.dx - w / 2, p.dy - h, w, h));
  }

  static final _plain = Paint()..filterQuality = FilterQuality.medium;
  static final _side = Paint()
    ..filterQuality = FilterQuality.medium
    ..colorFilter = const ColorFilter.mode(Color(0x66000000), BlendMode.srcATop);
  static final _shadow = Paint()
    ..colorFilter = const ColorFilter.mode(Color(0x40000000), BlendMode.srcIn);

  /// A soft light the way the phone looks, under a marker that does not turn.
  static void _beam(Canvas canvas, Offset p, double flat, double turn, double r) {
    const half = 0.5;
    canvas
      ..save()
      ..translate(p.dx, p.dy)
      ..scale(1, flat)
      ..rotate(turn)
      ..drawPath(
          Path()
            ..moveTo(0, 0)
            ..arcTo(Rect.fromCircle(center: Offset.zero, radius: r), -math.pi / 2 - half,
                half * 2, false)
            ..close(),
          Paint()
            ..shader = ui.Gradient.radial(Offset.zero, r, [
              _blue.withValues(alpha: 0.5),
              _blue.withValues(alpha: 0),
            ]))
      ..restore();
  }

  static void _picture(Canvas canvas, ui.Image img, Rect to) => canvas.drawImageRect(
      img,
      Offset.zero & Size(img.width.toDouble(), img.height.toDouble()),
      to,
      Paint()..filterQuality = FilterQuality.medium);

  void _pins(Canvas canvas, Size size) {
    for (final (at, name) in over._pins) {
      final img = over.pictures[name], p = c.map.toScreen(at);
      if (img == null || p == null) continue;
      final w = img.width / dpr, h = img.height / dpr;
      if (!(Offset.zero & size).inflate(h).contains(p)) continue;
      final centred = name == 'lux-pin-start';
      // The tip is a little above the edge of the picture, over its shadow.
      final top = centred ? h / 2 : h * (1 - kPinTip);
      _picture(canvas, img, Rect.fromLTWH(p.dx - w / 2, p.dy - top, w, h));
    }
  }

  double _width() {
    final z = c.map.camera.zoom;
    return z < 15
        ? ui.lerpDouble(6.5, 8.5, ((z - 12) / 3).clamp(0, 1))!
        : ui.lerpDouble(8.5, 12, ((z - 15) / 2).clamp(0, 1))!;
  }

  void _grow(Canvas canvas) {
    final line = over._grow;
    if (line.length < 2 || over._grown <= 0) return;
    final pts = <Offset>[];
    for (final p in line) {
      final o = c.map.toScreen(p);
      if (o != null) pts.add(o);
    }
    if (pts.length < 2) return;
    var all = 0.0;
    for (var i = 1; i < pts.length; i++) {
      all += (pts[i] - pts[i - 1]).distance;
    }
    var left = all * over._grown;
    final path = Path()..moveTo(pts[0].dx, pts[0].dy);
    for (var i = 1; i < pts.length && left > 0; i++) {
      final step = pts[i] - pts[i - 1], d = step.distance;
      final to = d <= left ? pts[i] : pts[i - 1] + step * (left / d);
      path.lineTo(to.dx, to.dy);
      left -= d;
    }
    final w = _width();
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas
      ..drawPath(
          path,
          brush
            ..color = over._growCasing.withValues(alpha: 0.9)
            ..strokeWidth = w + 3.5)
      ..drawPath(
          path,
          brush
            ..color = over._growColor
            ..strokeWidth = w);
  }

  void _pulse(Canvas canvas) {
    final at = over._pulseAt;
    final p = at == null ? null : c.map.toScreen(at);
    if (p == null) return;
    final k = over._pulse % 1, out = 1 - (1 - k) * (1 - k);
    canvas
      ..drawCircle(p, 12 + 54 * out,
          Paint()..color = const Color(0xFF22A35F).withValues(alpha: 0.26 * (1 - k)))
      ..drawCircle(
          p,
          12 + 54 * out,
          Paint()
            ..color = const Color(0xFF22A35F).withValues(alpha: 0.7 * (1 - k))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
  }

  void _tail(Canvas canvas) {
    if (over._tail.length < 2) return;
    final pts = [for (final p in over._tail) ?c.map.toScreen(p)];
    if (pts.length != over._tail.length) return;
    final w = _width();
    canvas.drawPath(
      Path()..addPolygon(pts, false),
      Paint()
        ..color = over.tailColor
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = w,
    );
  }

  void _me(Canvas canvas, Size size) {
    final at = over._me;
    if (at == null) return;
    final p = c.map.toScreen(at);
    if (p == null) return;
    final cam = c.map.camera;
    final flat = math.cos(cam.pitch * math.pi / 180);
    final img = over.pictures[over.marker];
    final turn = ((over.bearing ?? 0) - cam.bearing) * math.pi / 180;
    final seen = (Offset.zero & size).inflate(_cone).contains(p);

    // Lies on the ground, turned and tilted with it.
    void ground(void Function() paint) {
      canvas
        ..save()
        ..translate(p.dx, p.dy)
        ..scale(1, flat)
        ..rotate(turn);
      paint();
      canvas.restore();
    }

    if (img != null) {
      if (!seen) return;
      // Smaller once the map is far out, as a car is no use over a country.
      final k = ((cam.zoom - 6) / 8).clamp(0.0, 1.0) * 0.5 + 0.5;
      final to = Rect.fromCenter(
          center: Offset.zero, width: img.width / dpr * k, height: img.height / dpr * k);
      final lift = over.solid ? 7 * k * math.sin(cam.pitch * math.pi / 180) : 0.0;
      if (lift < 1.5) {
        if (over.facing case final f?) _beam(canvas, p, flat, (f - cam.bearing) * math.pi / 180, to.longestSide * 0.95);
        ground(() => _picture(canvas, img, to));
        return;
      }
      final src = Offset.zero & Size(img.width.toDouble(), img.height.toDouble());
      if (over.facing case final f?) _beam(canvas, p, flat, (f - cam.bearing) * math.pi / 180, to.longestSide * 0.95);
      ground(() => canvas.drawImageRect(img, src, to.shift(const Offset(0, 2)), _shadow));
      const steps = 5;
      for (var i = 0; i <= steps; i++) {
        canvas
          ..save()
          ..translate(0, -lift * i / steps);
        ground(() => canvas.drawImageRect(img, src, to, i == steps ? _plain : _side));
        canvas.restore();
      }
      return;
    }
    final perPixel = 40075016.7 *
        math.cos(at.latitude * math.pi / 180) /
        (512 * math.pow(2, cam.zoom));
    final reach = over.accuracy / perPixel;
    if (reach > _dot + 6 &&
        (Offset.zero & size).inflate(reach).contains(p) &&
        reach < size.longestSide * 2) {
      ground(() => canvas
        ..drawCircle(Offset.zero, reach, Paint()..color = _blue.withValues(alpha: 0.13))
        ..drawCircle(
            Offset.zero,
            reach,
            Paint()
              ..color = _blue.withValues(alpha: 0.35)
              ..style = PaintingStyle.stroke));
    }
    if (!seen) return;
    if (over.bearing != null) {
      const half = 0.52;
      ground(() => canvas.drawPath(
            Path()
              ..moveTo(0, 0)
              ..arcTo(Rect.fromCircle(center: Offset.zero, radius: _cone),
                  -math.pi / 2 - half, half * 2, false)
              ..close(),
            Paint()
              ..shader = ui.Gradient.radial(Offset.zero, _cone, [
                _blue.withValues(alpha: 0.6),
                _blue.withValues(alpha: 0),
              ]),
          ));
    }
    canvas
      ..drawCircle(
          p.translate(0, 1.5),
          _dot + 8,
          Paint()
            ..shader = ui.Gradient.radial(p.translate(0, 1.5), _dot + 8,
                const [Color(0x73000000), Color(0x00000000)], const [0.55, 1]))
      ..drawCircle(p, _dot + 3, Paint()..color = const Color(0xFFFFFFFF))
      ..drawCircle(
          p,
          _dot,
          Paint()
            ..shader = ui.Gradient.linear(p.translate(0, -_dot), p.translate(0, _dot),
                const [Color(0xFF63A6FF), Color(0xFF1F6FEB)]));
  }

  @override
  bool shouldRepaint(_Painter old) =>
      old.c != c || old.over != over || old.dpr != dpr;
}
