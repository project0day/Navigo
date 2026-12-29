import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/sky.dart';
import '../core/strings.dart';
import '../places/flyby_alarm.dart';
import '../places/rocket_pass.dart';
import '../places/place_text.dart';
import '../places/space.dart';
import '../places/swarm.dart';
import '../route/nav_notifications.dart';
import 'sky_parts.dart';

enum SpotKind { gps, last, home, map }

/// A place to look at the sky from.
class SkySpot {
  const SkySpot(this.kind, this.lat, this.lon);
  final SpotKind kind;
  final double lat, lon;

  String get title => switch (kind) {
        SpotKind.gps => pt('spotGps'),
        SpotKind.last => pt('spotLast'),
        SpotKind.home => S.of('home'),
        SpotKind.map => pt('spotMap'),
      };

  String get how => pt(switch (kind) {
        SpotKind.gps => 'byGps',
        SpotKind.last => 'byLast',
        SpotKind.home => 'byHome',
        SpotKind.map => 'byMap',
      });
}

/// The places to choose from and the way to their names.
class SkySpots {
  const SkySpots(this.all, this.town);
  final List<SkySpot> all;
  final Future<String?> Function(double lat, double lon) town;
}

/// The next thing to see in the sky with the naked eye: when and where.
class OverheadPage extends StatefulWidget {
  const OverheadPage({super.key, required this.spots});
  final SkySpots spots;

  @override
  State<OverheadPage> createState() => _OverheadPageState();
}

class _OverheadPageState extends State<OverheadPage> {
  Timer? _tick;
  StreamSubscription<CompassEvent>? _compass;
  final _heading = ValueNotifier<double?>(null);
  final List<Flyby> _all = [];
  Map<DateTime, int> _clouds = const {};
  bool _busy = true, _known = false;
  late SkySpot _spot = widget.spots.all.first;
  String? _town;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _compass = FlutterCompass.events?.listen((e) {
      final h = e.heading;
      if (h == null || h.isNaN) return;
      final was = _heading.value;
      if (was == null) {
        _heading.value = h;
        return;
      }
      // The sensor trembles by a degree or two.
      final d = turnDeg(0, h - was);
      if (d.abs() > 0.8) _heading.value = turnDeg(0, was + d * 0.25);
    }, onError: (_) {});
    _tick = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() {});
    });
    _load();
  }

  void _choose(SkySpot s) {
    if (s == _spot) return;
    setState(() {
      _spot = s;
      _town = null;
      _clouds = const {};
      _all.clear();
      _busy = true;
      _known = false;
    });
    _load();
  }

  Future<void> _load() async {
    final gen = ++_gen, at = _spot;
    unawaited(widget.spots.town(at.lat, at.lon).then((t) {
      if (mounted && gen == _gen) setState(() => _town = t);
    }));
    unawaited(Space.I.clouds(at.lat, at.lon).then((c) {
      if (mounted && gen == _gen) setState(() => _clouds = c);
    }));
    // The stations come at once, the long Starlink list follows.
    await _add(gen, null, await Space.I.stations());
    if (!mounted || gen != _gen) return;
    final rockets = await Space.I.launches();
    if (!mounted || gen != _gen) return;
    if (rockets != null) {
      final got = RocketPass.over(rockets, DateTime.now(), at.lat, at.lon);
      DLog.w('sky', 'rockets ${rockets.length} seen ${got.length}');
      if (got.isNotEmpty) {
        setState(() => _all
          ..addAll(got)
          ..sort((a, b) => a.pass.start.compareTo(b.pass.start)));
      }
    }
    await _add(gen, await Space.I.starlink(), null);
    if (mounted && gen == _gen) setState(() => _busy = false);
  }

  Future<void> _add(int gen, Uint8List? many, Uint8List? stations) async {
    if (!mounted || many == null && stations == null) return;
    final s = await Swarm.start(many, stations);
    final got = mounted
        ? await s?.flybys(DateTime.now(), _spot.lat, _spot.lon)
        : null;
    s?.close();
    if (!mounted || gen != _gen || got == null) return;
    DLog.w('sky', 'flybys ${got.length}');
    setState(() {
      _known = true;
      _all
        ..addAll(got)
        ..sort((a, b) => a.pass.start.compareTo(b.pass.start));
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _compass?.cancel();
    _heading.dispose();
    super.dispose();
  }

  String _to(double az) => pt('dirsTo').split(',')[((az + 22.5) ~/ 45) % 8];

  int? _cover(Flyby f) {
    final u = f.pass.peak.toUtc();
    return _clouds[DateTime.utc(u.year, u.month, u.day, u.hour)];
  }

  String _name(Flyby f) => f.rocket != null ? '${f.name} · ${f.rocket!.payload}' : pt(f.count > 1
      ? 'overTrain'
      : f.name == 'ISS'
          ? 'overIss'
          : 'overCss');

  static String _day(DateTime t) {
    final l = t.toLocal(), n = DateTime.now();
    final d = DateTime.utc(l.year, l.month, l.day)
        .difference(DateTime.utc(n.year, n.month, n.day))
        .inDays;
    return switch (d) {
      0 => pt('overToday'),
      1 => pt('overTomorrow'),
      _ => dayMonth(t),
    };
  }

  static String _wait(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60;
    if (h >= 24) {
      return '${h ~/ 24} ${pt('dayShort')} ${h % 24} ${S.of('h')}';
    }
    return h > 0
        ? '$h ${S.of('h')} $m ${S.of('min')}'
        : '${math.max(1, m)} ${S.of('min')}';
  }

  (String, IconData, Color)? _verdict(int? cover) => cover == null
      ? null
      : cover < 35
          ? (pt('overClear'), Symbols.check_circle_rounded, const Color(0xFF6FE0B0))
          : cover < 70
              ? (pt('overPart'), Symbols.partly_cloudy_night_rounded, Night.warm)
              : (pt('overShut'), Symbols.cloud_rounded, Night.muted);

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final next = [
      for (final f in _all)
        if (f.pass.end.isAfter(now)) f,
    ];
    // The first one the clouds let through.
    final best = next.where((f) => (_cover(f) ?? 0) < 70).firstOrNull ??
        next.firstOrNull;
    const muted = TextStyle(fontSize: 13.5, height: 1.4, color: Night.muted);
    return NightPage(
      child: Stack(
        children: [
          const Positioned.fill(child: StarDust()),
          SafeArea(
            bottom: false,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                  16, 10, 16, 24 + MediaQuery.paddingOf(context).bottom),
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
                          Text(pt('overSub'), style: muted),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _from(),
                const SizedBox(height: 14),
                if (best != null)
                  _hero(best, now)
                else if (_busy)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 90),
                    child: Center(
                        child: CircularProgressIndicator(color: Night.warm)),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 50, 8, 50),
                    child: Text(
                      pt(_known ? 'overNone' : 'issNoData'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 17, height: 1.4, color: Night.text),
                    ),
                  ),
                const _Remind(rockets: false),
                const _Remind(rockets: true),
                if (next.length > 1) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 24, 4, 4),
                    child: Text(
                      pt('overMore'),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: Night.text,
                      ),
                    ),
                  ),
                  for (final f in next.where((f) => f != best).take(6)) _row(f),
                ],
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 20, 4, 0),
                  child: Text(pt('overRocket'), style: muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _from() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(width: 4),
              const Icon(Symbols.location_on_rounded,
                  size: 20, color: Night.warm, fill: 1),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      if ((_town ?? '').isNotEmpty)
                        TextSpan(
                          text: '$_town  ',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Night.text,
                          ),
                        ),
                      TextSpan(text: _spot.how),
                    ],
                  ),
                  style: const TextStyle(
                      fontSize: 13.5, height: 1.35, color: Night.muted),
                ),
              ),
            ],
          ),
          if (widget.spots.all.length > 1) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in widget.spots.all)
                  Semantics(
                    button: true,
                    selected: s == _spot,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _choose(s),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        height: 42,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: s == _spot ? Night.warm : Night.card,
                          borderRadius: BorderRadius.circular(21),
                        ),
                        child: Center(
                          widthFactor: 1,
                          child: Text(
                            s.title,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: s == _spot ? Night.onWarm : Night.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      );

  Widget _hero(Flyby f, DateTime now) {
    final p = f.pass;
    final live = p.start.isBefore(now);
    final a = _to(p.from.az), b = _to(p.to.az);
    final high = p.top.alt < 32 ? 'overLow' : p.top.alt < 62 ? 'overMid' : 'overHigh';
    final mins = (p.end.difference(p.start).inSeconds / 60).round();
    final sky = _verdict(_cover(f));
    const line = TextStyle(fontSize: 15.5, height: 1.4, color: Night.text);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
          color: Night.card, borderRadius: BorderRadius.circular(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _name(f),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: Night.warm,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  live ? pt('overLive') : '${_day(p.start)}, ${hm(p.start)}',
                  style: const TextStyle(
                    fontSize: 30,
                    height: 1.2,
                    letterSpacing: -0.5,
                    fontWeight: FontWeight.w800,
                    color: Night.text,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                if (!live)
                  Text(
                    pt('overIn', {'t': _wait(p.start.difference(now))}),
                    style: const TextStyle(fontSize: 15, color: Night.muted),
                  ),
              ],
            ),
          ),
          _WayPicture(pass: p, train: f.count > 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ValueListenableBuilder(
                      valueListenable: _heading,
                      builder: (_, h, _) => h == null
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: const EdgeInsets.only(right: 14),
                              child: Tooltip(
                                message: pt('overThere'),
                                child: Container(
                                  width: 52,
                                  height: 52,
                                  decoration: const BoxDecoration(
                                      color: Night.cardOn,
                                      shape: BoxShape.circle),
                                  child: Transform.rotate(
                                    angle: (p.from.az - h) * math.pi / 180,
                                    child: const Icon(
                                        Symbols.navigation_rounded,
                                        fill: 1,
                                        size: 28,
                                        color: Night.warm),
                                  ),
                                ),
                              ),
                            ),
                    ),
                    Expanded(
                      child: Text(
                        a == b
                            ? pt('overSame', {'a': a})
                            : pt('overLook', {'a': a, 'b': b}),
                        style: const TextStyle(
                          fontSize: 17,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                          color: Night.text,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('${pt(high)}, ${pt('overLasts', {'m': '${math.max(1, mins)}'})}.',
                    style: line),
                Text(pt(f.count > 1 ? 'overLikeTrain' : 'overLike'),
                    style: line),
                if (sky case (final text, final icon, final tint)) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(icon, size: 22, color: tint, fill: 1),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          text,
                          style: line.copyWith(
                              color: tint, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(Flyby f) {
    final sky = _verdict(_cover(f));
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 4),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Night.line))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _name(f),
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: Night.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sky?.$1 ?? pt('overSame', {'a': _to(f.pass.from.az)}),
                  style: TextStyle(
                      fontSize: 13.5, color: sky?.$3 ?? Night.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '${_day(f.pass.start)}, ${hm(f.pass.start)}',
            style: const TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: Night.text,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Turns the reminder on or off and lets the phone know.
Future<void> switchFlyby(AppState st, bool on, {bool rockets = false}) async {
  if (on) await NavNotifications.askNotify();
  await (rockets ? st.setRockets(on) : st.setFlyby(on));
  await FlybyAlarm.plan(st, force: true);
}

class _Remind extends StatelessWidget {
  const _Remind({required this.rockets});
  final bool rockets;

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 0, 0),
      child: MergeSemantics(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pt(rockets ? 'rocketRemind' : 'flyRemind'),
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: Night.text,
                    ),
                  ),
                  Text(
                    pt('flyRemindSub'),
                    style: const TextStyle(
                        fontSize: 13.5, height: 1.4, color: Night.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Switch(
              value: rockets ? st.rocketsOn : st.flybyOn,
              activeThumbColor: Night.onWarm,
              activeTrackColor: Night.warm,
              onChanged: (v) => switchFlyby(st, v, rockets: rockets),
            ),
          ],
        ),
      ),
    );
  }
}

/// The way over the roofs as the eye sees it, facing its highest point.
class _WayPicture extends StatefulWidget {
  const _WayPicture({required this.pass, required this.train});
  final SatPass pass;
  final bool train;

  @override
  State<_WayPicture> createState() => _WayPictureState();
}

class _WayPictureState extends State<_WayPicture>
    with SingleTickerProviderStateMixin {
  late final AnimationController _run;

  @override
  void initState() {
    super.initState();
    _run = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 5200))
      ..repeat();
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: SizedBox(
          height: 190,
          child: CustomPaint(
            painter: _WayPainter(widget.pass, widget.train, _run,
                DefaultTextStyle.of(context).style.fontFamily),
          ),
        ),
      );
}

class _WayPainter extends CustomPainter {
  _WayPainter(this.pass, this.train, this.run, this.font) : super(repaint: run);
  final SatPass pass;
  final bool train;
  final Animation<double> run;
  final String? font;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, floor = h - 40;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, h),
            const [Color(0xFF0A1330), Color(0xFF27457E)]),
    );
    final r = math.Random(3), star = Paint();
    for (var i = 0; i < 46; i++) {
      star.color = Colors.white.withValues(alpha: 0.15 + r.nextDouble() * 0.4);
      canvas.drawCircle(
          Offset(r.nextDouble() * w, r.nextDouble() * floor), 0.9, star);
    }

    final away = turnDeg(0, pass.to.az - pass.top.az);
    final came = turnDeg(0, pass.from.az - pass.top.az);
    // Left to right or back, spread out enough to be read.
    final right = away - came >= 0 ? 1.0 : -1.0;
    double y(SkyPoint p) => floor - 14 - p.alt / 90 * (floor - 44);
    final a = Offset(w / 2 - right * w * 0.36, y(pass.from));
    final b = Offset(w / 2 + right * w * 0.36, y(pass.to));
    final whole = pass.end.difference(pass.start).inSeconds;
    final part = whole <= 0
        ? 0.5
        : (pass.peak.difference(pass.start).inSeconds / whole).clamp(0.0, 1.0);
    final top = Offset(a.dx + (b.dx - a.dx) * part, y(pass.top));
    // Runs through the highest point, wherever in the pass that is.
    Offset at(double t) {
      double eased(double k) => math.sin(k * math.pi / 2);
      final v = t <= part
          ? a.dy + (top.dy - a.dy) * (part == 0 ? 1 : eased(t / part))
          : b.dy + (top.dy - b.dy) * eased((1 - t) / (1 - part));
      return Offset(a.dx + (b.dx - a.dx) * t, v);
    }

    final dot = Paint()..color = Night.warm.withValues(alpha: 0.6);
    for (var i = 0; i <= 44; i++) {
      canvas.drawCircle(at(i / 44), 1.4, dot);
    }

    final roofs = Path()..moveTo(0, h);
    const heights = [12, 20, 9, 26, 15, 8, 22, 13, 28, 11, 18, 9, 24, 14];
    final step = w / heights.length;
    for (final (i, v) in heights.indexed) {
      roofs
        ..lineTo(i * step, floor + 14 - v * 0.55)
        ..lineTo((i + 0.5) * step, floor + 8 - v)
        ..lineTo((i + 1) * step, floor + 14 - v * 0.55);
    }
    roofs
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(roofs, Paint()..color = const Color(0xFF060A15));

    final k = (run.value * 1.15).clamp(0.0, 1.0);
    for (var i = 0; i < (train ? 9 : 1); i++) {
      final t = k - i * 0.022;
      if (t < 0) break;
      final p = at(t);
      if (!train) {
        canvas.drawCircle(
            p, 11, Paint()..color = Colors.white.withValues(alpha: 0.22));
      }
      canvas.drawCircle(p, train ? 2.6 : 5, Paint()..color = Colors.white);
    }

    final names = pt('dirs').split(',');
    String dir(double az) => names[((az + 22.5) ~/ 45) % 8];
    _text(canvas, '${hm(pass.start)}  ${dir(pass.from.az)}',
        Offset(a.dx, h - 15), w);
    _text(canvas, '${hm(pass.end)}  ${dir(pass.to.az)}',
        Offset(b.dx, h - 15), w);
    if (part > 0.25 && part < 0.75) {
      _text(canvas, hm(pass.peak), top - const Offset(0, 17), w);
    }
  }

  void _text(Canvas canvas, String s, Offset at, double w) {
    final t = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontFamily: font,
          fontSize: 14,
          fontWeight: FontWeight.w800,
          color: Night.text,
        ),
      ),
    )..layout();
    t.paint(
        canvas,
        Offset((at.dx - t.width / 2).clamp(8.0, w - t.width - 8),
            at.dy - t.height / 2));
    t.dispose();
  }

  @override
  bool shouldRepaint(_WayPainter o) => o.pass != pass;
}
