/// Full-screen street-level viewer: drag to look around a 360° panorama,
/// tap the road or an arrow to walk along the capture sequence.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_state.dart' show LuxPlace;
import '../core/dlog.dart';
import '../core/geo_math.dart';
import '../places/geocoding.dart';
import '../places/photo_cache.dart';
import '../places/place_text.dart';
import '../places/street_photos.dart';

Future<void> openStreetView(
  BuildContext context, {
  required String collection,
  required String id,
  String? host,
  double? heading,
  required double targetLat,
  required double targetLon,
  Offset? revealFrom,
}) =>
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: true,
        transitionDuration:
            Duration(milliseconds: revealFrom == null ? 260 : 620),
        reverseTransitionDuration:
            Duration(milliseconds: revealFrom == null ? 260 : 420),
        pageBuilder: (_, _, _) => StreetViewPage(
          collection: collection,
          id: id,
          host: host,
          heading: heading,
          targetLat: targetLat,
          targetLon: targetLon,
        ),
        transitionsBuilder: (_, a, _, c) => revealFrom == null
            ? FadeTransition(opacity: a, child: c)
            : _Reveal(animation: a, center: revealFrom, child: c),
      ),
    );

final Map<String, Future<_Frame?>> _primed = {};

/// Starts loading the first frame before the viewer opens.
Future<bool> primeStreetView(String collection, String id, String? host) {
  final f = _primed[id] ??= _loadFrame(collection, id, host, 0, {})
      .catchError((Object _) => null);
  return f.then((v) => v != null);
}

class _Reveal extends StatelessWidget {
  const _Reveal(
      {required this.animation, required this.center, required this.child});
  final Animation<double> animation;
  final Offset center;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final v = animation.value;
        if (v >= 1) return child!;
        final size = MediaQuery.sizeOf(context);
        final t = Curves.easeInOutCubicEmphasized.transform(v);
        var far = 0.0;
        for (final c in [
          Offset.zero,
          Offset(size.width, 0),
          Offset(0, size.height),
          Offset(size.width, size.height),
        ]) {
          far = math.max(far, (c - center).distance);
        }
        final r = far * t;
        return Stack(
          fit: StackFit.expand,
          children: [
            ClipPath(
              clipper: _CircleClip(center, r),
              child: Transform.scale(
                scale: 1.16 - 0.16 * t,
                alignment: Alignment.topLeft,
                origin: center,
                child: child,
              ),
            ),
            IgnorePointer(
              child: CustomPaint(painter: _RimPainter(center, r, 1 - t)),
            ),
          ],
        );
      },
    );
  }
}

class _CircleClip extends CustomClipper<Path> {
  _CircleClip(this.c, this.r);
  final Offset c;
  final double r;

  @override
  Path getClip(Size size) =>
      Path()..addOval(Rect.fromCircle(center: c, radius: r));

  @override
  bool shouldReclip(_CircleClip old) => old.r != r || old.c != c;
}

class _RimPainter extends CustomPainter {
  _RimPainter(this.c, this.r, this.a);
  final Offset c;
  final double r, a;

  @override
  void paint(Canvas canvas, Size size) {
    if (a <= 0.01 || r <= 0) return;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Colors.white.withValues(alpha: 0.7 * a)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.r != r || old.a != a;
}

Future<_Frame?> _loadFrame(String collection, String id, String? host,
    int attempt, Map<String, String> phase) async {
  final sw = Stopwatch()..start();
  phase[id] = 'item';
  final it = await StreetPhotos.I.item(collection, id, host: host);
  if (it == null) {
    DLog.w('sv', 'load $id: no item ${sw.elapsedMilliseconds}ms');
    return null;
  }
  phase[id] = 'photo';
  final bytes = await PhotoCache.I.get(it.image, fresh: attempt > 0);
  if (bytes == null) {
    DLog.w('sv', 'load $id: no image ${DLog.host(it.image)} '
        '${sw.elapsedMilliseconds}ms');
    return null;
  }
  try {
    phase[id] = 'decode';
    final codec = await ui.instantiateImageCodec(bytes);
    final img = (await codec.getNextFrame()).image;
    phase[id] = 'shader';
    final program = await (_program ??=
        ui.FragmentProgram.fromAsset('shaders/pano.frag'));
    phase[id] = 'done';
    DLog.w('sv', 'load $id ok ${it.source} pano=${it.pano} '
        '${bytes.length ~/ 1024}KB ${sw.elapsedMilliseconds}ms');
    return _Frame(it, bytes, img, program.fragmentShader());
  } catch (e) {
    DLog.w('sv', 'load $id: decode ${e.runtimeType}');
    return null;
  }
}

class StreetViewPage extends StatefulWidget {
  const StreetViewPage({
    super.key,
    required this.collection,
    required this.id,
    this.host,
    this.heading,
    required this.targetLat,
    required this.targetLon,
  });

  final String collection, id;
  final String? host;
  final double? heading;
  final double targetLat, targetLon;

  @override
  State<StreetViewPage> createState() => _StreetViewPageState();
}

typedef _Link = ({String id, double lat, double lon});

const _kGroundPitch = -24.0;

Future<ui.FragmentProgram>? _program;

class _Frame {
  _Frame(this.item, this.sd, this.tex, this.shader);
  final StreetItem item;
  final Uint8List sd;
  ui.Image tex;
  final ui.FragmentShader shader;
  bool hd = false, sharp = false, upgrading = false;

  void dispose() {
    tex.dispose();
    shader.dispose();
  }
}

class _View extends ChangeNotifier {
  double heading = 0, pitch = 0, fov = 90;

  void set({double? heading, double? pitch, double? fov}) {
    if (heading != null) this.heading = heading % 360;
    if (pitch != null) this.pitch = pitch.clamp(-85.0, 85.0);
    if (fov != null) this.fov = fov.clamp(30.0, 110.0);
    notifyListeners();
  }
}

class _StreetViewPageState extends State<StreetViewPage>
    with TickerProviderStateMixin {
  final _view = _View();
  late final AnimationController _walk = AnimationController(vsync: this);
  late final Ticker _fling = createTicker(_onFling);
  final Map<String, Future<_Frame?>> _loading = {};
  final Map<String, _Frame> _ready = {};
  _Frame? _frame, _next, _ahead;
  final ValueNotifier<double> _flatX = ValueNotifier(0);
  Timer? _slowTimer;
  bool _slow = false;

  void _armSlow() {
    _slowTimer?.cancel();
    _slow = false;
    _slowTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _slow = true);
    });
  }
  Future<void> _hdQueue = Future.value();
  Offset _origin = Offset.zero;
  int _mode = 0;
  double _stepZ = 1.9;
  bool _busy = true, _failed = false, _walking = false, _headed = false;
  bool _closed = false;
  Offset _lastFocal = Offset.zero;
  double _fovAtStart = 90;
  Offset _vel = Offset.zero;
  Duration _flingLast = Duration.zero;
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    _program ??= ui.FragmentProgram.fromAsset('shaders/pano.frag');
    _first();
  }

  @override
  void dispose() {
    _closed = true;
    _fling.dispose();
    _walk.dispose();
    for (final f in _ready.values) {
      f.dispose();
    }
    _ready.clear();
    _view.dispose();
    _flatX.dispose();
    _slowTimer?.cancel();
    _whereTimer?.cancel();
    super.dispose();
  }

  Future<_Frame?> _get(String collection, String id, String? host) {
    final hit = _ready[id];
    if (hit != null) return Future.value(hit);
    Future<_Frame?> attempt(int n) => _load(collection, id, host, n)
            .timeout(Duration(seconds: n == 0 ? 5 : 9), onTimeout: () {
          DLog.w('sv', 'load $id try $n timeout in ${_phase[id]}');
          return null;
        }).catchError((Object e) {
          DLog.w('sv', 'load $id try $n error ${e.runtimeType}');
          return null;
        });
    final primed = _primed.remove(id);
    final first = primed == null
        ? attempt(0)
        : primed.timeout(const Duration(seconds: 6), onTimeout: () => null);
    return _loading[id] ??= first
        .then<_Frame?>((f) => f ?? (_closed ? null : attempt(1)))
        .then((_Frame? f) {
      _loading.remove(id);
      if (f == null) return null;
      if (_closed) {
        f.dispose();
        return null;
      }
      return _ready[id] = f;
    });
  }

  final Map<String, String> _phase = {};

  Future<_Frame?> _load(
          String collection, String id, String? host, int attempt) =>
      _loadFrame(collection, id, host, attempt, _phase);

  Future<void> _first() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    DLog.w('sv', 'open ${widget.collection} ${widget.id} host=${widget.host}');
    final f = await _get(widget.collection, widget.id, widget.host);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failed = f == null;
      _frame = f;
    });
    _armSlow();
    if (f != null) _settle(f);
  }

  final Geocoding _geo = Geocoding();
  Timer? _whereTimer;
  LuxPlace? _where;
  double _whereLat = 0, _whereLon = 0;

  /// The address of the photo; while walking on it is asked every 12 m.
  void _locate(double lat, double lon) {
    if (_where != null && distanceM(lat, lon, _whereLat, _whereLon) < 12) {
      return;
    }
    _whereTimer?.cancel();
    _whereTimer = Timer(Duration(milliseconds: _where == null ? 0 : 450), () {
      _geo.reverse(lat, lon).then((p) {
        if (!mounted || _frame == null) return;
        final it = _frame!.item;
        if (distanceM(it.lat, it.lon, lat, lon) > 60) return;
        _whereLat = lat;
        _whereLon = lon;
        setState(() => _where = p);
      }).catchError((Object e) {
        DLog.w('sv', 'address $e');
        if (mounted && distanceM(lat, lon, _whereLat, _whereLon) > 150) {
          setState(() => _where = null);
        }
      });
    });
  }

  Future<void> _settle(_Frame f) async {
    final it = f.item;
    _locate(it.lat, it.lon);
    if (!_headed) {
      _headed = true;
      final near =
          distanceM(it.lat, it.lon, widget.targetLat, widget.targetLon) < 8;
      _view.set(
        heading: widget.heading ??
            (near
                ? it.azimuth
                : bearingDeg(
                    it.lat, it.lon, widget.targetLat, widget.targetLon)),
      );
    }
    _ahead = null;
    await StreetPhotos.I.warm(it);
    if (!mounted || !identical(f, _frame)) return;
    StreetPhotos.I.smooth(it);
    final branched = StreetPhotos.I.branch(it).then((added) {
      if (added && mounted && identical(f, _frame)) setState(() {});
      return added;
    });
    if (it.next == null || it.prev == null) {
      await Future.any(
          [branched, Future<void>.delayed(const Duration(seconds: 6))]);
    }
    if (!mounted || !identical(f, _frame)) return;
    final links = it.links
      ..sort((a, b) => _off(it, a).compareTo(_off(it, b)));
    final near = [for (final n in links.take(3)) StreetPhotos.I.reach(it, n)];
    final keep = {it.id, for (final n in near) n.id};
    for (final id in _ready.keys.where((k) => !keep.contains(k)).toList()) {
      final old = _ready.remove(id)!;
      SchedulerBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    final framesF = Future.wait(
        [for (final n in near) _get(it.collection, n.id, it.host)]);
    for (final n in links) {
      for (final u in StreetPhotos.I.imagesAfter(it, n)) {
        unawaited(PhotoCache.I.get(u));
      }
    }
    final hd = _upgrade(f);
    final frames = await framesF;
    if (!mounted || !identical(f, _frame)) return;
    final ahead = frames.firstOrNull;
    _ahead = ahead;
    if (ahead != null) unawaited(StreetPhotos.I.branch(ahead.item));
    await hd;
    if (!mounted || !identical(f, _frame)) return;
    if (ahead != null) await _upgrade(ahead, facing: _view.heading);
  }

  double _off(StreetItem it, _Link n) {
    var d = (it.dirOf(n) - _view.heading) % 360;
    if (d > 180) d = 360 - d;
    return d.abs();
  }

  bool _wanted(_Frame f) =>
      mounted && (identical(f, _frame) || identical(f, _ahead));

  Future<void> _upgrade(_Frame f, {double? facing}) {
    if (f.hd || f.upgrading || !f.item.pano) return Future.value();
    f.upgrading = true;
    final job = _hdQueue.then((_) => _runUpgrade(f, facing));
    _hdQueue = job.catchError((_) {});
    return job;
  }

  void _setTex(_Frame f, ui.Image img, bool full) {
    if (!_wanted(f)) {
      img.dispose();
      return;
    }
    final old = f.tex;
    setState(() {
      f.tex = img;
      f.sharp = true;
      f.hd = full;
    });
    SchedulerBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  Future<void> _runUpgrade(_Frame f, double? facing) async {
    try {
      if (!_wanted(f)) return;
      final hdUrl = f.item.hdUrl;
      if (f.item.tileBase == null && hdUrl != null) {
        final img = await StreetPhotos.fullImage(hdUrl, maxW: 4096);
        if (img != null) _setTex(f, img, true);
        return;
      }
      final low = f.tex.clone();
      await StreetPhotos.panoramaHd(
        f.item,
        low,
        facing: (facing ?? _view.heading) - f.item.azimuth,
        alive: () => _wanted(f),
        onImage: (img, full) => _setTex(f, img, full),
      );
      low.dispose();
    } finally {
      f.upgrading = false;
    }
  }

  int _stepMs = 720;

  /// Street and town under the title, without the coordinates.
  String get _town => (_where?.subtitle ?? '')
      .split(' · ')
      .where((e) => !RegExp(r'^-?\d+\.\d+, ').hasMatch(e))
      .join(' · ');

  Future<void> _step(_Link? to, Offset at) async {
    final cur = _frame;
    if (to == null || cur == null || _walking) return;
    _walking = true;
    _fling.stop();
    final it = cur.item;
    StreetPhotos.I.smooth(it);
    final dir = it.dirOf(to);
    final dest = StreetPhotos.I.reach(it, to);
    DLog.w('sv', 'step ${it.id} -> ${dest.id} '
        '${distanceM(it.lat, it.lon, dest.lat, dest.lon).toStringAsFixed(1)}m '
        'dir=${dir.round()} fwd=${to.id == it.next?.id} '
        'ready=${_ready.containsKey(dest.id)}');
    final dist = distanceM(it.lat, it.lon, dest.lat, dest.lon);
    to = dest;
    final center = _size.center(Offset.zero);
    var mode = 0;
    var origin = center;
    if (it.pano) {
      final vp = _project(dir, 0);
      if (vp != null) {
        mode = 1;
        origin = Offset(vp.dx.clamp(40, _size.width - 40),
            vp.dy.clamp(80, _size.height - 80));
      } else {
        mode = -1;
      }
    } else {
      var rel = (dir - _flatAhead(it)) % 360;
      if (rel > 180) rel -= 360;
      mode = rel.abs() < 60 ? 2 : 0;
    }
    setState(() {
      _mode = mode;
      _origin = origin;
      _stepZ = (1.22 + dist / 120).clamp(1.22, 1.4);
      _stepMs = (620 + dist * 12).clamp(660, 900).round();
    });
    var next = _ready[to.id];
    if (next == null) {
      final waiting = _walk.animateTo(0.12,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeInOutSine);
      next = await _get(it.collection, to.id, it.host);
      await waiting;
      if (!mounted) return;
      if (next == null) {
        await _walk.animateBack(0,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
        _walking = false;
        return;
      }
    }
    setState(() => _next = next);
    final left = 1 - _walk.value;
    await _walk.animateTo(1,
        duration: Duration(milliseconds: (_stepMs * left).round()),
        curve: Curves.easeInOutSine);
    if (!mounted) return;
    setState(() {
      _frame = next;
      _next = null;
      _walk.value = 0;
    });
    _armSlow();
    _flatX.value = 0;
    _walking = false;
    _settle(next);
  }

  Offset? _project(double bearing, double pitch) {
    final s = _size;
    if (s.isEmpty) return null;
    final v = _view;
    final f = s.height / 2 / math.tan(v.fov * math.pi / 360);
    final b = (bearing - v.heading) * math.pi / 180;
    final e = pitch * math.pi / 180;
    final x = math.cos(e) * math.sin(b);
    final y0 = math.sin(e);
    final z0 = math.cos(e) * math.cos(b);
    final p = v.pitch * math.pi / 180;
    final y = y0 * math.cos(p) - z0 * math.sin(p);
    final z = y0 * math.sin(p) + z0 * math.cos(p);
    if (z < 0.2) return null;
    return Offset(s.width / 2 + f * x / z, s.height / 2 - f * y / z);
  }

  ({double bearing, double pitch}) _unproject(Offset at) {
    final s = _size;
    final v = _view;
    final f = s.height / 2 / math.tan(v.fov * math.pi / 360);
    var x = at.dx - s.width / 2, y = -(at.dy - s.height / 2), z = f;
    final n = math.sqrt(x * x + y * y + z * z);
    x /= n;
    y /= n;
    z /= n;
    final p = v.pitch * math.pi / 180;
    final y1 = y * math.cos(p) + z * math.sin(p);
    final z1 = -y * math.sin(p) + z * math.cos(p);
    return (
      bearing: v.heading + math.atan2(x, z1) * 180 / math.pi,
      pitch: math.asin(y1.clamp(-1.0, 1.0)) * 180 / math.pi,
    );
  }

  void _tapAt(Offset at) {
    final it = _frame?.item;
    if (it == null) return;
    if (!it.pano) {
      _step(it.toward(_flatAhead(it), within: 45), at);
      return;
    }
    final d = _unproject(at);
    final to = it.toward(d.bearing);
    if (to == null) return;
    _step(to, at);
  }

  double get _degPerPx {
    final h = _size.height == 0 ? 1.0 : _size.height;
    return _view.fov / h;
  }

  void _onScaleStart(ScaleStartDetails d) {
    _fling.stop();
    _lastFocal = d.localFocalPoint;
    _fovAtStart = _view.fov;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    final delta = d.localFocalPoint - _lastFocal;
    _lastFocal = d.localFocalPoint;
    final k = _degPerPx;
    _view.set(
      heading: _view.heading - delta.dx * k,
      pitch: _view.pitch + delta.dy * k,
      fov: d.pointerCount > 1 ? _fovAtStart / d.scale : null,
    );
  }

  void _flatPan(ScaleUpdateDetails d) {
    final f = _frame;
    if (f == null || _size.isEmpty) return;
    final shown = _size.height * f.tex.width / f.tex.height;
    final over = shown - _size.width;
    if (over <= 1) return;
    _flatX.value =
        (_flatX.value - 2 * d.focalPointDelta.dx / over).clamp(-1.0, 1.0);
  }

  void _onScaleEnd(ScaleEndDetails d) {
    if (d.pointerCount > 0) return;
    _vel = d.velocity.pixelsPerSecond;
    if (_vel.distance < 80) return;
    _flingLast = Duration.zero;
    _fling.start();
  }

  void _onFling(Duration t) {
    final dt = (t - _flingLast).inMicroseconds / 1e6;
    _flingLast = t;
    if (dt <= 0 || dt > 0.1) return;
    final k = _degPerPx;
    _view.set(
      heading: _view.heading - _vel.dx * dt * k,
      pitch: _view.pitch + _vel.dy * dt * k,
    );
    _vel *= math.exp(-dt * 4.5);
    if (_vel.distance < 20) _fling.stop();
  }

  Widget _layer(_Frame f, double scale, double opacity) {
    if (!f.item.pano && scale < 1) scale = 1;
    Widget child = f.item.pano
        ? CustomPaint(
            painter: _PanoPainter(f, _view, scale, _origin),
            size: Size.infinite,
          )
        : ValueListenableBuilder<double>(
            valueListenable: _flatX,
            builder: (_, x, _) => RawImage(
              image: f.tex,
              fit: BoxFit.cover,
              alignment: Alignment(identical(f, _frame) ? x : 0, 0),
              filterQuality: FilterQuality.medium,
            ),
          );
    if (!f.item.pano && scale != 1) {
      child = Transform(
        transform: Matrix4.identity()
          ..translateByDouble(_origin.dx, _origin.dy, 0, 1)
          ..scaleByDouble(scale, scale, 1, 1)
          ..translateByDouble(-_origin.dx, -_origin.dy, 0, 1),
        child: child,
      );
    }
    if (opacity < 1) child = Opacity(opacity: opacity.clamp(0, 1), child: child);
    return child;
  }

  Widget _arrows(StreetItem it) {
    return AnimatedBuilder(
      animation: _view,
      builder: (_, _) {
        final kids = <Widget>[];
        for (final n in it.links) {
          final b = it.dirOf(n);
          final at = _project(b, _kGroundPitch);
          if (at == null) continue;
          final turn = (b - _view.heading) * math.pi / 180;
          kids.add(Positioned(
            left: at.dx - 36,
            top: at.dy - 36,
            width: 72,
            height: 72,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _step(n, at),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.002)
                  ..rotateX(0.95)
                  ..rotateZ(turn),
                child: Center(
                  child: Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.92),
                      shape: BoxShape.circle,
                      boxShadow: const [
                        BoxShadow(color: Color(0x66000000), blurRadius: 14),
                      ],
                    ),
                    child: const Icon(Symbols.keyboard_arrow_up_rounded,
                        size: 44, color: Color(0xFF1D2129), weight: 700),
                  ),
                ),
              ),
            ),
          ));
        }
        return Stack(children: kids);
      },
    );
  }

  double _flatAhead(StreetItem it) {
    final f = it.forward;
    if (f == null) return it.azimuth;
    var d = (f - it.azimuth) % 360;
    if (d < 0) d += 360;
    return d <= 90 || d >= 270 ? f : (f + 180) % 360;
  }

  Widget _flatArrows(StreetItem it) {
    final ahead = _flatAhead(it);
    final fwd = it.toward(ahead, within: 45);
    final back = it.toward(ahead + 180, within: 45);
    final left = it.toward(ahead - 90, within: 44);
    final right = it.toward(ahead + 90, within: 44);
    final bottom = MediaQuery.paddingOf(context).bottom;
    Widget btn(_Link? to, IconData icon) => Opacity(
          opacity: to == null ? 0.3 : 1,
          child: GestureDetector(
            onTap: to == null
                ? null
                : () => _step(to, _size.center(Offset.zero)),
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.92),
                shape: BoxShape.circle,
                boxShadow: const [
                  BoxShadow(color: Color(0x66000000), blurRadius: 14),
                ],
              ),
              child: Icon(icon, size: 34, color: const Color(0xFF1D2129)),
            ),
          ),
        );
    if (fwd == null && back == null && left == null && right == null) {
      return const SizedBox.shrink();
    }
    return Positioned(
      left: 0,
      right: 0,
      bottom: bottom + 28,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (left != null) ...[
            btn(left, Symbols.keyboard_arrow_left_rounded),
            const SizedBox(width: 18),
          ],
          btn(back, Symbols.keyboard_arrow_down_rounded),
          const SizedBox(width: 18),
          btn(fwd, Symbols.keyboard_arrow_up_rounded),
          if (right != null) ...[
            const SizedBox(width: 18),
            btn(right, Symbols.keyboard_arrow_right_rounded),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = _frame;
    final it = f?.item;
    final top = MediaQuery.paddingOf(context).top;

    Widget body;
    if (f == null) {
      body = Center(
        child: _failed
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Symbols.image_not_supported_rounded,
                      size: 40, color: Colors.white70),
                  const SizedBox(height: 14),
                  FilledButton.tonal(
                    onPressed: _first,
                    child: Text(pt('retry')),
                  ),
                ],
              )
            : const CircularProgressIndicator(
                strokeWidth: 2.4, color: Colors.white),
      );
    } else {
      body = LayoutBuilder(builder: (context, c) {
        _size = c.biggest;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: f.item.pano ? _onScaleStart : null,
          onScaleUpdate: f.item.pano ? _onScaleUpdate : _flatPan,
          onScaleEnd: f.item.pano ? _onScaleEnd : null,
          onTapUp: (d) => _tapAt(d.localPosition),
          child: AnimatedBuilder(
            animation: _walk,
            builder: (_, _) {
              final t = _walk.value;
              final n = _next;
              final u = Curves.easeInOut
                  .transform(((t - 0.12) / 0.76).clamp(0.0, 1.0));
              double z(double p) => math.pow(_stepZ, p).toDouble();
              final (outS, inS) = switch (_mode) {
                1 => (z(t), z(t - 1)),
                -1 => (z(-t), z(1 - t)),
                2 => (z(t), 1.05 - 0.05 * u),
                _ => (1.0, 1.05 - 0.05 * u),
              };
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (n != null)
                    KeyedSubtree(
                      key: ValueKey(n.item.id),
                      child: _layer(n, inS, 1),
                    ),
                  KeyedSubtree(
                    key: ValueKey(f.item.id),
                    child: _layer(f, outS, n == null ? 1 : 1 - u),
                  ),
                  if (t < 0.2)
                    TweenAnimationBuilder<double>(
                      key: ValueKey('a${f.item.id}'),
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOut,
                      builder: (_, a, child) => Opacity(
                        opacity: (a * (1 - t * 5)).clamp(0.0, 1.0),
                        child: child,
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          f.item.pano ? _arrows(f.item) : _flatArrows(f.item),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        );
      });
    }

    final when = it?.when;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(child: body),
          Positioned(
            left: 12,
            right: 12,
            top: top + 8,
            child: Row(
              children: [
                _Glass(
                  onTap: () => Navigator.of(context).pop(),
                  child: const Icon(Symbols.close_rounded,
                      color: Colors.white, size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 9, 14, 9),
                    color: Colors.black.withValues(alpha: 0.34),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                    Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _where?.name ?? pt('street'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (_town.isNotEmpty)
                          Text(
                            _town,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        Text(
                          [
                            if (when != null)
                              '${when.day.toString().padLeft(2, '0')}.'
                                  '${when.month.toString().padLeft(2, '0')}.'
                                  '${when.year}',
                            it?.source == 'mly' ? 'Mapillary' : 'Panoramax',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 11.5),
                        ),
                      ],
                    ),
                    ),
                    const SizedBox(width: 10),
                    if (it != null)
                      ListenableBuilder(
                        listenable: _view,
                        builder: (_, _) =>
                            _Compass(it.pano ? _view.heading : it.azimuth),
                      ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: AnimatedOpacity(
                        opacity: f != null &&
                                f.item.pano &&
                                !f.sharp &&
                                !_busy &&
                                _slow
                            ? 1
                            : 0,
                        duration: const Duration(milliseconds: 260),
                        child: const CircularProgressIndicator(
                            strokeWidth: 1.8, color: Colors.white70),
                      ),
                    ),
                      ],
                    ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Which way the photo looks.
class _Compass extends StatelessWidget {
  const _Compass(this.heading);
  final double heading;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Transform.rotate(
            angle: heading * math.pi / 180,
            child: const Icon(Symbols.navigation_rounded,
                size: 17, color: Colors.white, fill: 1),
          ),
          const SizedBox(width: 4),
          SizedBox(
            width: 22,
            child: Text(
              pt('compass8').split('|')[((heading % 360) / 45).round() % 8],
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      );
}

class _PanoPainter extends CustomPainter {
  _PanoPainter(this.frame, this.view, this.scale, this.origin)
      : super(repaint: view);
  final _Frame frame;
  final _View view;
  final double scale;
  final Offset origin;

  @override
  void paint(Canvas canvas, Size size) {
    final it = frame.item;
    final s = frame.shader;
    final focal = size.height / 2 / math.tan(view.fov * math.pi / 360);
    s
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, (view.heading - it.azimuth) * math.pi / 180)
      ..setFloat(3, view.pitch * math.pi / 180)
      ..setFloat(4, focal)
      ..setFloat(5, origin.dx)
      ..setFloat(6, origin.dy)
      ..setFloat(7, scale)
      ..setImageSampler(0, frame.tex, filterQuality: FilterQuality.medium);
    canvas.drawRect(Offset.zero & size, Paint()..shader = s);
  }

  @override
  bool shouldRepaint(_PanoPainter old) => true;
}

class _Glass extends StatelessWidget {
  const _Glass({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ClipOval(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Material(
          color: Colors.black.withValues(alpha: 0.34),
          child: InkWell(
            onTap: onTap,
            child: SizedBox(width: 48, height: 48, child: Center(child: child)),
          ),
        ),
      ),
    );
  }
}
