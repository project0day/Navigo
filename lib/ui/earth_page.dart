import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/dlog.dart';
import '../core/sky.dart';
import '../core/strings.dart';
import '../places/place_text.dart';
import '../places/space.dart';
import '../places/swarm.dart';
import '../places/world.dart';
import 'sky_parts.dart';

const _rad = math.pi / 180;

String craftName(NamedSat s) => switch (s.name) {
  'ISS' => pt('issName'),
  'Tiangong' => pt('cssName'),
  final n =>
    n
        .split(' ')
        .map((w) => w.length < 4 ? w : _GlobePainter._tidy(w))
        .join(' '),
};

/// The turning Earth with day, night, satellites and launches.
class EarthPage extends StatefulWidget {
  const EarthPage({
    super.key,
    required this.lat,
    required this.lon,
    this.me,
  });
  final double lat, lon;
  final (double, double)? me;

  @override
  State<EarthPage> createState() => _EarthPageState();
}

class _EarthPageState extends State<EarthPage> with TickerProviderStateMixin {
  late double _lat = widget.lat.clamp(-75.0, 75.0), _lon = widget.lon;
  double _zoom = 1, _zoom0 = 1;
  double _pull = 0;
  static const _most = 14.0;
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
  List<NamedSat> _crafts = const [];
  NamedSat? _chased;
  bool _seeking = false;
  String? _fault;

  bool _swarmOn = false, _padsOn = false;
  Swarm? _swarm;
  SwarmFrame? _frame;
  bool _asking = false, _starting = false;
  int? _picked;
  SatTrack? _track;
  List<Launch>? _launches;
  Launch? _pad;

  World? _world;
  _Near? _near;
  double _nearMix = 0;
  String _nearKey = '';
  Timer? _nearWait;
  late final AnimationController _nearIn =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 350),
      )..addListener(() {
        _nearMix = _nearIn.value;
        _moved.value++;
      });

  /// The globe alone is drawn anew when it moves, not the page.
  final _moved = ValueNotifier(0);
  final _bar = GlobalKey();
  ui.Image? _lines;

  late final AnimationController _ease;
  (double, double, double) _fromView = (0, 0, 1), _toView = (0, 0, 1);

  @override
  void initState() {
    super.initState();
    _spin = createTicker(_coast);
    _ease = AnimationController(vsync: this)
      ..addListener(() {
        final k = Curves.easeInOutCubic.transform(_ease.value);
        final (a, o, z) = _fromView;
        final (a1, o1, z1) = _toView;
        _lat = a + (a1 - a) * k;
        _lon = turnDeg(0, o + turnDeg(0, o1 - o) * k);
        _zoom = z * math.pow(z1 / z, k);
        _moved.value++;
      });
    final rec = ui.PictureRecorder();
    Canvas(rec);
    final pic = rec.endRecording();
    _blank = pic.toImageSync(1, 1);
    pic.dispose();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _minute != null) return;
      setState(() {});
      _follow();
      _chase();
    });
    _load();
  }

  Future<void> _load() async {
    World.load().then((w) {
      if (!mounted) return;
      setState(() {
        _world = w;
        _lines = w.draw(const (-180, -90, 180, 90), 4096, 2048, 1.7);
      });
    }, onError: (Object e) => DLog.w('sky', 'world $e'));
    Space.I.crafts().then((s) {
      if (mounted) setState(() => _crafts = s);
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

  /// Asks for a sharp picture of the view once the globe rests.
  void _sharpen(Size size) {
    if (_zoom < 1.7) return;
    final box = _Near.boxFor(_lat, _lon, size, _radius);
    final key = '$box';
    if (key == _nearKey) return;
    _nearKey = key;
    _nearWait?.cancel();
    _nearWait = Timer(const Duration(milliseconds: 350), () async {
      final (w, s, e, n) = box;
      final got = await (
        Space.I.ground(w, s, e, n, night: false),
        Space.I.ground(w, s, e, n, night: true),
      ).wait;
      if (!mounted || key != _nearKey) return;
      if (got.$1 == null || got.$2 == null) return;
      try {
        final (a, b) = await (decodeImage(got.$1!), decodeImage(got.$2!)).wait;
        if (!mounted || key != _nearKey) {
          a.dispose();
          b.dispose();
          return;
        }
        final old = _near;
        final lines = _world?.draw(box, a.width, a.height, 2.6);
        setState(() => _near = _Near(box, a, b, lines));
        old?.dispose();
        _nearIn.forward(from: 0);
      } catch (e) {
        DLog.w('sky', 'ground $e');
      }
    });
  }

  void _fly(double lat, double lon, double zoom, int ms) {
    _spin.stop();
    _fromView = (_lat, _lon, _zoom);
    _toView = (lat, lon, zoom);
    _ease
      ..duration = Duration(milliseconds: ms)
      ..forward(from: 0);
  }

  // ── Stations and ships ─────────────────────────────────────────────
  Future<void> _seek() async {
    if (_seeking) return;
    if (_crafts.isEmpty) {
      setState(() => _seeking = true);
      final got = await Space.I.crafts();
      if (!mounted) return;
      setState(() {
        _seeking = false;
        _crafts = got;
      });
    }
    if (_crafts.isEmpty) return _say();
    setState(() => _minute = null);
    unawaited(_follow());
    _hold(_crafts.first);
  }

  void _hold(NamedSat s) {
    final p = s.orbit.at(_at.toUtc());
    if (p == null) return _say();
    if (_picked != null) unawaited(_pick(null));
    setState(() => _chased = s);
    _fly(p.lat, p.lon, _zoom.clamp(1.2, 6.0), 900);
  }

  /// Keeps the chosen craft in the middle.
  void _chase() {
    if (_ease.isAnimating) return;
    final p = _chased?.orbit.at(_at.toUtc());
    if (p == null) return;
    setState(() {
      _lat = p.lat;
      _lon = p.lon;
    });
  }

  void _say() {
    setState(() => _fault = pt('earthNoData'));
    Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _fault = null);
    });
  }

  // ── Starlink ───────────────────────────────────────────────────────
  Future<void> _starlink() async {
    if (_swarm != null || _starting) return;
    _starting = true;
    final b = await Space.I.starlink();
    final s = b == null ? null : await Swarm.start(b, null);
    _starting = false;
    if (!mounted) return s?.close();
    DLog.w('sky', 'starlink ${s?.length}');
    if (s == null || s.length == 0) {
      s?.close();
      _swarmOn = false;
      return _say();
    }
    _swarm = s;
    await _follow();
  }

  /// Keeps the positions close to the time on show.
  Future<void> _follow() async {
    final w = _swarm, f = _frame;
    if (w == null || !_swarmOn || _asking) return;
    final at = _at.toUtc();
    final off = f == null ? 1e9 : at.difference(f.at).inMilliseconds / 1000;
    if (off >= 0 && off < SwarmFrame.spacing) return;
    _asking = true;
    final got = await w.frame(at);
    final p = _picked;
    final t = p == null ? null : await w.track(p, at);
    _asking = false;
    if (!mounted || got == null) return;
    setState(() {
      _frame = got;
      if (p == _picked) _track = t;
    });
    if ((_at.toUtc().difference(at)).inSeconds.abs() > SwarmFrame.spacing) {
      unawaited(_follow());
    }
  }

  Future<void> _pick(int? index) async {
    setState(() {
      _picked = index;
      _track = null;
    });
    if (index == null) return;
    final t = await _swarm?.track(index, _at);
    if (mounted && _picked == index) setState(() => _track = t);
  }

  // ── Launches ───────────────────────────────────────────────────────
  Future<void> _rockets() async {
    final got = _launches ?? await Space.I.launches();
    if (!mounted) return;
    if (got == null || got.isEmpty) {
      _padsOn = false;
      return _say();
    }
    final pads = <String, Launch>{};
    for (final l in got) {
      pads.putIfAbsent('${l.lat.round()}|${l.lon.round()}', () => l);
    }
    setState(() {
      _launches = pads.values.toList();
      _pad = _launches!.first;
      _chased = null;
    });
    _fly(_pad!.lat, _pad!.lon, _zoom, 900);
  }

  void _tap(Offset at) {
    final v = _view;
    if (_padsOn) {
      for (final l in _launches ?? const <Launch>[]) {
        final s = v.spot(l.lat, l.lon);
        if (s.$2 > 0 && (s.$1 - at).distance < 26) {
          return setState(() => _pad = l);
        }
      }
    }
    for (final s in _crafts) {
      final p = s.orbit.at(_at.toUtc());
      if (p == null) continue;
      final q = v.spot(p.lat, p.lon, 1 + p.height / 6371);
      if (!v.hidden(q) && (q.$1 - at).distance < 26) return _hold(s);
    }
    final f = _frame;
    if (!_swarmOn || f == null) return;
    int? best;
    var bd = 24.0;
    v.each(f, _at, (i, p) {
      final d = (p - at).distance;
      if (d < bd) {
        bd = d;
        best = i;
      }
    });
    unawaited(_pick(best));
  }

  DateTime? get _old {
    final e = _swarm?.epoch;
    return e != null && DateTime.now().difference(e).inDays > 4 ? e : null;
  }

  GlobeView get _view => GlobeView(_center, _radius, _lat, _lon);
  Offset _center = Offset.zero;

  @override
  void dispose() {
    _ease.dispose();
    _nearIn.dispose();
    _moved.dispose();
    _lines?.dispose();
    _nearWait?.cancel();
    _near?.dispose();
    _swarm?.close();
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
    return DateTime(
      now.year,
      now.month,
      now.day,
    ).add(Duration(seconds: (m * 60).round()));
  }

  void _turn(double dx, double dy, double r) {
    _lon = turnDeg(
      0,
      _lon - dx / r / _rad / math.max(0.35, math.cos(_lat * _rad)),
    );
    _lat = (_lat + dy / r / _rad).clamp(-85.0, 85.0);
  }

  void _coast(Duration t) {
    final dt = (t - _spunAt).inMicroseconds / 1e6;
    _spunAt = t;
    if (dt <= 0 || dt > 0.1) return;
    _turn(_vx * dt, _vy * dt, _radius);
    _moved.value++;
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
          final base = math.min(w * 0.54, h * 0.33);
          final ready = _shader != null;
          _center = Offset(w / 2, h * 0.40);
          _radius = base * _zoom;
          final dpr = MediaQuery.devicePixelRatioOf(context);
          final inset = MediaQuery.paddingOf(context);
          return Stack(
            fit: StackFit.expand,
            children: [
              const Positioned.fill(child: StarDust()),
              Positioned.fill(
                child: GestureDetector(
                  onTapUp: (d) => _tap(d.localPosition),
                  onScaleStart: (_) {
                    _spin.stop();
                    _ease.stop();
                    _zoom0 = _zoom;
                    _pull = 0;
                  },
                  onScaleUpdate: (d) {
                    void move() {
                      _zoom = (_zoom0 * d.scale).clamp(0.8, _most);
                      if (_chased != null) {
                        _pull += d.focalPointDelta.distance;
                        if (d.pointerCount > 1 || _pull < 30) return;
                        setState(() => _chased = null);
                      }
                      _turn(
                        d.focalPointDelta.dx,
                        d.focalPointDelta.dy,
                        _radius,
                      );
                    }

                    move();
                    _moved.value++;
                  },
                  onScaleEnd: (d) {
                    final v = d.velocity.pixelsPerSecond;
                    if (_chased != null ||
                        v.distance < 60 ||
                        d.pointerCount > 0)
                      return;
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
                            child: ValueListenableBuilder<int>(
                              valueListenable: _moved,
                              builder: (_, _, _) {
                                _radius = base * _zoom;
                                _sharpen(Size(w, h));
                                return CustomPaint(
                                  size: Size.infinite,
                                  painter: _GlobePainter(
                                    shader: _shader!,
                                    day: _day!,
                                    night: _night!,
                                    clouds: _clouds ?? _blank,
                                    fires: _fires ?? _blank,
                                    near: _near,
                                    nearMix: _nearMix,
                                    blank: _blank,
                                    world: _world,
                                    lines: _lines,
                                    dpr: dpr,
                                    clear: Rect.fromLTRB(
                                      0,
                                      inset.top + 66,
                                      w,
                                      h -
                                          20 -
                                          inset.bottom -
                                          (_bar.currentContext?.size?.height ??
                                              240),
                                    ),
                                    lights: _lightsOn,
                                    cloudsOn: _cloudsOn && _clouds != null,
                                    firesOn: _firesOn && _fires != null,
                                    view: _view,
                                    frame: _swarmOn ? _frame : null,
                                    picked: _swarmOn ? _track : null,
                                    pads: _padsOn ? _launches : null,
                                    pad: _pad,
                                    at: at,
                                    crafts: _crafts,
                                    chased: _chased,
                                    me: widget.me,
                                  ),
                                );
                              },
                            ),
                          ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: inset.top + 96,
                child: const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xCC05080F), Color(0x0005080F)],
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
                                _fault ??
                                    (_cloudsOn || _firesOn
                                        ? pt('earthDate', {
                                            'd': dayMonth(
                                              now.subtract(
                                                const Duration(hours: 30),
                                              ),
                                            ),
                                          })
                                        : _swarmOn && _old != null
                                        ? pt('satDate', {'d': dayMonth(_old!)})
                                        : '${dayMonth(at)}, ${hm(at)}'),
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  color: Night.muted,
                                ),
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
                child: KeyedSubtree(key: _bar, child: _panel(at)),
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
                  child: Text('00:00', style: label),
                ),
                Text(
                  pt(_minute == null ? 'earthLive' : 'earthAt', {'t': hm(at)}),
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
                          onTap: () {
                            setState(() => _minute = null);
                            _follow();
                            _chase();
                          },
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
              onChanged: (v) {
                setState(() => _minute = math.min(v, 1439.9));
                _follow();
                _chase();
              },
            ),
          ),
          Row(
            children: [
              _chip(
                pt('earthLights'),
                _lightsOn,
                () => setState(() => _lightsOn = !_lightsOn),
              ),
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
          const SizedBox(height: 4),
          Row(
            children: [
              _chip(
                pt('issName'),
                _chased != null,
                () {
                  if (_chased == null) {
                    _seek();
                  } else {
                    setState(() => _chased = null);
                  }
                },
                busy: _seeking,
                flex: 4,
              ),
              _chip(
                pt('earthStarlink'),
                _swarmOn,
                () {
                  setState(() => _swarmOn = !_swarmOn);
                  if (!_swarmOn) {
                    _pick(null);
                  } else if (_swarm == null) {
                    _starlink();
                  } else {
                    _follow();
                  }
                },
                busy: _swarmOn && _frame == null,
                flex: 5,
              ),
              _chip(
                pt('earthRockets'),
                _padsOn,
                () {
                  setState(() => _padsOn = !_padsOn);
                  if (_padsOn) _rockets();
                },
                busy: _padsOn && _launches == null,
                flex: 8,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(
    String text,
    bool on,
    VoidCallback tap, {
    bool busy = false,
    int flex = 1,
  }) => Expanded(
    flex: flex,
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
                    strokeWidth: 2,
                    color: Night.warm,
                  ),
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

/// A sharp picture of a part of the ground.
class _Near {
  const _Near(this.box, this.day, this.night, this.lines);

  /// West, south, east, north.
  final (double, double, double, double) box;
  final ui.Image day, night;
  final ui.Image? lines;

  void dispose() {
    lines?.dispose();
    day.dispose();
    night.dispose();
  }

  /// The view with some room, in steps, so that small moves need no new one.
  static (double, double, double, double) boxFor(
    double lat,
    double lon,
    Size size,
    double radius,
  ) {
    final seen = math.min(1.0, size.height * 0.45 / radius);
    final half = math.asin(seen) / _rad * 1.15;
    final step = half > 24
        ? 15.0
        : half > 10
        ? 5.0
        : 2.0;
    double down(double v) => (v / step).floorToDouble() * step;
    double up(double v) => (v / step).ceilToDouble() * step;
    final s = math.max(-90.0, down(lat - half));
    final n = math.min(90.0, up(lat + half));
    final side = math.asin(math.min(1.0, size.width / 2 / radius)) / _rad;
    final across = math.min(
      70.0,
      side * 1.15 / math.cos(math.min(70, lat.abs() + half * 0.6) * _rad),
    );
    return (
      math.max(-180.0, down(lon - across)),
      s,
      math.min(180.0, up(lon + across)),
      n,
    );
  }
}

/// Projection of the globe on the screen.
class GlobeView {
  const GlobeView(this.center, this.radius, this.lat, this.lon);
  final Offset center;
  final double radius, lat, lon;

  /// Screen position and depth of a point [up] Earth radii from the centre.
  (Offset, double) spot(double la, double lo, [double up = 1]) {
    final p = la * _rad, o = lo * _rad;
    return _xyz(
      up * math.cos(p) * math.cos(o),
      up * math.cos(p) * math.sin(o),
      up * math.sin(p),
    );
  }

  (Offset, double) _xyz(double x, double y, double z) {
    final c = lat * _rad, l = lon * _rad;
    final h = x * math.cos(l) + y * math.sin(l);
    return (
      center +
          Offset(
                y * math.cos(l) - x * math.sin(l),
                h * math.sin(c) - z * math.cos(c),
              ) *
              radius,
      z * math.sin(c) + h * math.cos(c),
    );
  }

  bool hidden((Offset, double) s) =>
      s.$2 < 0 && (s.$1 - center).distance < radius;

  /// Calls [f] for every satellite on the near side.
  void each(SwarmFrame s, DateTime at, void Function(int i, Offset p) f) {
    final k = (at.difference(s.at).inMilliseconds / 1000 / SwarmFrame.spacing)
        .clamp(0.0, 1.0);
    final a = s.from, b = s.to;
    final cc = math.cos(lat * _rad), sc = math.sin(lat * _rad);
    final cl = math.cos(lon * _rad), sl = math.sin(lon * _rad);
    for (var i = 0, j = 0; j < a.length; i++, j += 3) {
      final x = a[j] + (b[j] - a[j]) * k;
      if (x.isNaN) continue;
      final y = a[j + 1] + (b[j + 1] - a[j + 1]) * k;
      final z = a[j + 2] + (b[j + 2] - a[j + 2]) * k;
      final h = x * cl + y * sl;
      final px = y * cl - x * sl, py = z * cc - h * sc;
      if (z * sc + h * cc < 0 && px * px + py * py < 1) continue;
      f(i, Offset(center.dx + px * radius, center.dy - py * radius));
    }
  }
}

class _GlobePainter extends CustomPainter {
  _GlobePainter({
    required this.shader,
    required this.day,
    required this.night,
    required this.clouds,
    required this.fires,
    required this.near,
    required this.nearMix,
    required this.blank,
    required this.world,
    required this.lines,
    required this.dpr,
    required this.clear,
    required this.lights,
    required this.cloudsOn,
    required this.firesOn,
    required this.view,
    required this.frame,
    required this.picked,
    required this.pads,
    required this.pad,
    required this.at,
    required this.crafts,
    required this.chased,
    required this.me,
  });

  final ui.FragmentShader shader;
  final ui.Image day, night, clouds, fires;
  final _Near? near;
  final double nearMix;
  final ui.Image blank;
  final World? world;
  final ui.Image? lines;
  final double dpr;

  /// The part of the screen no controls cover.
  final Rect clear;
  final bool lights, cloudsOn, firesOn;
  final GlobeView view;
  final SwarmFrame? frame;
  final SatTrack? picked;
  final List<Launch>? pads;
  final Launch? pad;
  final DateTime at;
  final List<NamedSat> crafts;
  final NamedSat? chased;
  final (double, double)? me;

  static int _waySec = 0;
  static NamedSat? _wayOf;
  static List<SatPlace?> _way = const [];

  static const _other = Color(0xFFC9B2FF);
  static const _rocket = Color(0xFFFF8A5C);

  @override
  void paint(Canvas canvas, Size size) {
    final (sLat, sLon) = under(sunAt(at), at);
    var i = 0;
    for (final v in [
      view.center.dx, view.center.dy, view.radius, //
      view.lat * _rad, view.lon * _rad,
      sLat * _rad, sLon * _rad,
      lights ? 1.0 : 0.0, cloudsOn ? 1.0 : 0.0, firesOn ? 1.0 : 0.0,
      near?.box.$1 ?? 0,
      near?.box.$2 ?? 0,
      near?.box.$3 ?? 1,
      near?.box.$4 ?? 1,
      near == null ? 0.0 : nearMix,
    ]) {
      shader.setFloat(i++, v);
    }
    for (final (k, img) in [
      day, night, clouds, fires, near?.day ?? blank, near?.night ?? blank,
      lines ?? blank, near?.lines ?? lines ?? blank, //
    ].indexed) {
      shader.setImageSampler(k, img, filterQuality: FilterQuality.medium);
    }
    canvas.drawRect(
      Rect.fromCircle(
        center: view.center,
        radius: view.radius * 1.17,
      ).intersect(Offset.zero & size),
      Paint()..shader = shader,
    );

    if (world case final w?) {
      _names(canvas, size, w);
    }
    if (me case (final a, final b)) {
      final s = view.spot(a, b);
      if (s.$2 > 0) {
        canvas.drawCircle(s.$1, 6, Paint()..color = Colors.white);
        canvas.drawCircle(s.$1, 4.2, Paint()..color = Night.route);
      }
    }
    if (frame case final f?) _swarm(canvas, f);
    for (final s in crafts) {
      if (s != chased) _craft(canvas, size, s);
    }
    if (chased case final s?) _craft(canvas, size, s);
    if (picked case final t?) _orbit(canvas, size, t);
    _launches(canvas, size);
  }

  /// Names as ready pictures: a blurred shadow is dear to draw anew.
  static final Map<String, (ui.Image, Size)> _tags = {};
  static String _tagKey = '';

  (ui.Image, Size) _tag(Country c, String lang) {
    final big = c.rank <= 2;
    final t = TextPainter(
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
      maxLines: 3,
      text: TextSpan(
        text: c.name(lang),
        style: TextStyle(
          fontSize: big ? 13.5 : 12,
          height: 1.1,
          fontWeight: big ? FontWeight.w800 : FontWeight.w600,
          color: Colors.white,
          shadows: const [Shadow(blurRadius: 5), Shadow(blurRadius: 2)],
        ),
      ),
    )..layout();
    // Lines break between words only.
    t.layout(maxWidth: math.max(100, t.minIntrinsicWidth + 1));
    final size = Size(t.width + 12, t.height + 12);
    final rec = ui.PictureRecorder();
    t.paint(Canvas(rec)..scale(dpr), const Offset(6, 6));
    t.dispose();
    final pic = rec.endRecording();
    final img = pic.toImageSync(
      (size.width * dpr).ceil(),
      (size.height * dpr).ceil(),
    );
    pic.dispose();
    return (img, size);
  }

  void _names(Canvas canvas, Size size, World w) {
    final lang = S.current.languageCode;
    if (_tagKey != '$lang$dpr') {
      for (final t in _tags.values) {
        t.$1.dispose();
      }
      _tags.clear();
      _tagKey = '$lang$dpr';
    }
    final zoom = math.log(view.radius * math.pi / 256) / math.ln2;
    final taken = <Rect>[];
    final paint = Paint()..filterQuality = FilterQuality.low;
    for (final c in w.countries) {
      if (c.from > zoom + 0.8) break;
      final s = view.spot(c.lat, c.lon);
      if (s.$2 < 0.3 || !clear.contains(s.$1)) continue;
      final (img, box) = _tags[c.names[1]] ??= _tag(c, lang);
      final at = Rect.fromCenter(
        center: s.$1,
        width: box.width,
        height: box.height,
      );
      if (taken.any(at.deflate(3).overlaps)) continue;
      taken.add(at);
      canvas.drawImageRect(
        img,
        Offset.zero & Size(img.width.toDouble(), img.height.toDouble()),
        at.topLeft & Size(img.width / dpr, img.height / dpr),
        paint,
      );
    }
  }

  void _swarm(Canvas canvas, SwarmFrame f) {
    final pts = Float32List(f.from.length ~/ 3 * 2);
    var n = 0;
    view.each(f, at, (_, p) {
      pts[n++] = p.dx;
      pts[n++] = p.dy;
    });
    canvas.drawRawPoints(
      ui.PointMode.points,
      Float32List.sublistView(pts, 0, n),
      Paint()
        ..color = const Color(0xFFCFE0FF).withValues(alpha: 0.8)
        ..strokeWidth = (1.5 * math.sqrt(view.radius / 210)).clamp(1.3, 3.0)
        ..strokeCap = StrokeCap.round,
    );
  }

  /// Dots of a way round the Earth, fainter where it has been already.
  void _dots(
    Canvas canvas,
    int half,
    Color color,
    (Offset, double)? Function(int m) at,
  ) {
    final dot = Paint();
    for (var m = -half; m <= half; m++) {
      if (m.abs() < 2) continue;
      final s = at(m);
      if (s == null || view.hidden(s)) continue;
      dot.color = color.withValues(
        alpha: m < 0 ? 0.25 + 0.3 * (1 + m / half) : 0.85,
      );
      canvas.drawCircle(s.$1, m < 0 ? 1.1 : 1.5, dot);
    }
  }

  void _mark(Canvas canvas, Size size, Offset p, Color color, String text) {
    canvas.drawCircle(p, 13, Paint()..color = color.withValues(alpha: 0.25));
    canvas.drawCircle(p, 6, Paint()..color = color);
    _label(canvas, size, p, text);
  }

  void _orbit(Canvas canvas, Size size, SatTrack t) {
    final p = t.points;
    (Offset, double)? spot(int i) =>
        p[i * 3].isNaN ? null : view._xyz(p[i * 3], p[i * 3 + 1], p[i * 3 + 2]);
    _dots(canvas, t.now, Night.cool, (m) => spot(t.now + m));
    final a = spot(t.now), b = spot(t.now + 1);
    if (a == null || b == null || view.hidden(a)) return;
    final k = frame == null
        ? 0.0
        : (at.difference(frame!.at).inMilliseconds / 30000).clamp(0.0, 2.0);
    _mark(
      canvas,
      size,
      a.$1 + (b.$1 - a.$1) * k,
      Night.cool,
      pt('satTag', {'n': _tidy(t.name), 'h': '${t.height.round()}'}),
    );
  }

  static String _tidy(String s) => s
      .split('-')
      .map((w) => w.isEmpty ? w : w[0] + w.substring(1).toLowerCase())
      .join('-');

  void _craft(Canvas canvas, Size size, NamedSat craft) {
    final sat = craft.orbit, t = at.toUtc();
    final here = sat.at(t);
    if (here == null) return;
    final color = craft.name == 'ISS' ? Night.warm : _other;
    final up = 1 + here.height / 6371;
    final sec = t.millisecondsSinceEpoch ~/ 1000;
    if (craft == (chased ?? crafts.first) &&
        (_waySec != sec || _wayOf != craft)) {
      _waySec = sec;
      _wayOf = craft;
      _way = [
        for (var m = -92; m <= 92; m++)
          sat.at(t.add(Duration(seconds: m * 30))),
      ];
    }
    (Offset, double)? spot(int m) {
      final p = _way[m + 92];
      return p == null ? null : view.spot(p.lat, p.lon, up);
    }

    if (craft == (chased ?? crafts.first)) {
      _dots(canvas, 92, color, spot);
      for (final m in const [15, 30, 45]) {
        final s = spot(m * 2);
        if (s == null || view.hidden(s)) continue;
        canvas.drawCircle(s.$1, 3.4, Paint()..color = color);
        final text = TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(
            text: pt('plusMin', {'m': '$m'}),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: color,
              shadows: const [Shadow(blurRadius: 4), Shadow(blurRadius: 4)],
            ),
          ),
        )..layout();
        text.paint(canvas, s.$1 + const Offset(7, 3));
        text.dispose();
      }
    }
    final s = view.spot(here.lat, here.lon, up);
    if (view.hidden(s) || !(Offset.zero & size).contains(s.$1)) return;
    final v =
        (math.sqrt(398600.4418 / (6371 + here.height)) * 36).round() * 100;
    canvas.drawCircle(s.$1, 13, Paint()..color = color.withValues(alpha: 0.25));
    canvas.drawCircle(s.$1, 6, Paint()..color = color);
    _label(
      canvas,
      size,
      s.$1,
      pt('craftTag', {
        'n': craftName(craft),
        'v': '$v'.replaceAllMapped(
          RegExp(r'(\d)(?=(\d{3})+$)'),
          (m) => '${m[1]} ',
        ),
      }),
      craft == chased
          ? pt('craftUp', {
              't': '${hm(at)}:${'${at.second}'.padLeft(2, '0')}',
              'h': '${here.height.round()}',
            })
          : null,
    );
  }

  void _launches(Canvas canvas, Size size) {
    for (final l in pads ?? const <Launch>[]) {
      final s = view.spot(l.lat, l.lon);
      if (s.$2 <= 0) continue;
      canvas.drawCircle(s.$1, 13, Paint()..color = _rocket);
      final icon = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(Symbols.rocket_launch_rounded.codePoint),
          style: TextStyle(
            fontSize: 17,
            height: 1,
            fontFamily: Symbols.rocket_launch_rounded.fontFamily,
            package: Symbols.rocket_launch_rounded.fontPackage,
            color: Night.onWarm,
          ),
        ),
      )..layout();
      icon.paint(canvas, s.$1 - Offset(icon.width / 2, icon.height / 2));
      icon.dispose();
      if (l != pad) continue;
      _label(
        canvas,
        size,
        s.$1,
        l.rocket == l.payload ? l.rocket : '${l.rocket}: ${l.payload}',
        l.exact
            ? pt('padWhen', {'d': dayMonth(l.at), 't': hm(l.at)})
            : pt('padSoon', {'d': dayMonth(l.at)}),
      );
    }
  }

  void _label(
    Canvas canvas,
    Size size,
    Offset at,
    String text, [
    String? second,
  ]) {
    final t = TextPainter(
      textDirection: TextDirection.ltr,
      maxLines: second == null ? 1 : 2,
      ellipsis: '…',
      text: TextSpan(
        text: text,
        style: const TextStyle(
          fontSize: 12.5,
          height: 1.35,
          fontWeight: FontWeight.w700,
          color: Night.text,
        ),
        children: [
          if (second != null)
            TextSpan(
              text: '\n$second',
              style: const TextStyle(
                fontWeight: FontWeight.w500,
                color: Night.muted,
              ),
            ),
        ],
      ),
    )..layout(maxWidth: math.max(60, size.width - 60));
    final box = Size(t.width + 24, t.height + 12);
    final o = Offset(
      (at.dx + 14).clamp(8.0, math.max(8.0, size.width - box.width - 8)),
      at.dy - box.height - 18,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(o & box, const Radius.circular(14)),
      Paint()..color = Night.card.withValues(alpha: 0.92),
    );
    t.paint(canvas, o + const Offset(12, 6));
    t.dispose();
  }

  @override
  bool shouldRepaint(_GlobePainter o) => true;
}
