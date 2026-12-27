import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/night.dart';
import '../core/strings.dart';
import '../places/dark_places.dart';
import '../places/geocoding.dart';
import '../places/place_text.dart';
import '../places/space.dart';
import '../route/route_service.dart';
import 'sky_parts.dart';

/// The nearest dark sky on the map of city lights. Pops with the place.
class StarsPage extends StatefulWidget {
  const StarsPage({
    super.key,
    required this.lat,
    required this.lon,
    required this.routes,
  });
  final double lat, lon;
  final RouteService routes;

  @override
  State<StarsPage> createState() => _StarsPageState();
}

enum _Stage { looking, failed, none, here, found }

class _StarsPageState extends State<StarsPage> {
  _Stage _stage = _Stage.looking;
  LightMap? _map;
  DarkSpot? _spot;
  String _town = '';
  LuxRoute? _route;
  Map<DateTime, int> _clouds = const {};
  final Map<int, StarNight?> _nights = {};
  int _day = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _map?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final lat = widget.lat, lon = widget.lon;
    final map = await LightMap.around(lat, lon);
    if (!mounted) return map?.dispose();
    if (map == null) return setState(() => _stage = _Stage.failed);
    setState(() => _map = map);
    try {
      final (home, spots) = await map.search(lat, lon);
      DLog.w('sky', 'glow ${home.toStringAsFixed(3)} spots ${spots.length}');
      if (!mounted) return;
      if (home < 0.06) {
        setState(() {
          _stage = _Stage.here;
          _spot = DarkSpot('', lat, lon, home);
        });
        return _forecast(lat, lon);
      }
      final spot = await darkParking(map, spots, lat, lon);
      if (!mounted) return;
      if (spot == null || spot.glow > home * 0.7) {
        return setState(() => _stage = _Stage.none);
      }
      setState(() {
        _spot = spot;
        _stage = _Stage.found;
      });
      await Future.wait([
        _forecast(spot.lat, spot.lon),
        _way(spot),
        _name(spot),
      ]);
    } catch (e) {
      DLog.w('sky', 'stars $e');
      if (mounted && _spot == null) setState(() => _stage = _Stage.failed);
    }
  }

  Future<void> _forecast(double lat, double lon) async {
    final c = await Space.I.clouds(lat, lon);
    if (!mounted) return;
    setState(() {
      _clouds = c;
      _nights.clear();
      // The first clear night of the three.
      for (var i = 0; i < 3; i++) {
        final n = _night(i);
        if (n?.clouds != null && n!.clouds! < 45) {
          _day = i;
          break;
        }
      }
    });
  }

  Future<void> _way(DarkSpot s) async {
    try {
      final r = await widget.routes.fetchRoute(
        mode: TravelMode.car,
        fromLat: widget.lat,
        fromLon: widget.lon,
        toLat: s.lat,
        toLon: s.lon,
      );
      if (mounted) setState(() => _route = r);
    } catch (e) {
      DLog.w('sky', 'stars route ${e.runtimeType}');
    }
  }

  Future<void> _name(DarkSpot s) async {
    try {
      final p = await Geocoding().reverse(s.lat, s.lon);
      if (mounted) {
        setState(() => _town = p.subtitle
            .split(RegExp('[,·]'))
            .first
            .replaceFirst(RegExp(r'^\s*\d{4,6}\s+'), '')
            .trim());
      }
    } catch (_) {}
  }

  StarNight? _night(int i) {
    final s = _spot;
    if (s == null) return null;
    return _nights.putIfAbsent(
        i, () => starNight(DateTime.now(), s.lat, s.lon, i, _clouds));
  }

  String _drive(LuxRoute r) {
    final m = (r.seconds / 60).round();
    final time = m < 60
        ? '$m ${S.of('min')}'
        : '${m ~/ 60} ${S.of('h')} ${(m % 60).toString().padLeft(2, '0')}';
    return '$time · ${(r.meters / 1000).round()} ${S.of('km')}';
  }

  @override
  Widget build(BuildContext context) {
    final spot = _spot;
    return NightPage(
      child: Stack(
        children: [
          Positioned.fill(
            child: _map == null
                ? const StarDust()
                : RepaintBoundary(
                    child: CustomPaint(
                      painter: _LightsPainter(
                        _map!,
                        (widget.lat, widget.lon),
                        _stage == _Stage.found ? (spot!.lat, spot.lon) : null,
                        _route?.line,
                      ),
                    ),
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Row(
                children: [
                  const NightBack(),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 11),
                      decoration: BoxDecoration(
                        color: Night.card.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(23),
                      ),
                      child: Text(
                        pt('starsTitle'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                          color: Night.text,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(
                  20, 20, 20, 16 + MediaQuery.paddingOf(context).bottom),
              decoration: const BoxDecoration(
                color: Night.ground,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: AnimatedSize(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: _panel(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panel() {
    const body = TextStyle(fontSize: 15, height: 1.4, color: Night.text);
    switch (_stage) {
      case _Stage.looking:
        return Row(
          children: [
            const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                  strokeWidth: 2.4, color: Night.warm),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(pt('starsLooking'), style: body)),
          ],
        );
      case _Stage.failed:
        return Text(pt('starsFail'), style: body);
      case _Stage.none:
        return Text(pt('starsNone'), style: body);
      case _Stage.here || _Stage.found:
    }
    final s = _spot!, here = _stage == _Stage.here, r = _route;
    final n = _night(_day);
    final milky = milkyWay(s.glow);
    final leave = n == null || r == null
        ? null
        : n.from.subtract(Duration(seconds: r.seconds.round() + 300));
    final cloudy = (n?.clouds ?? 0) > 65;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          here
              ? pt('starsHere')
              : s.name.isEmpty
                  ? pt('starsPark')
                  : s.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 22,
            height: 1.15,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            color: Night.text,
          ),
        ),
        if (!here) ...[
          const SizedBox(height: 5),
          Text(
            [if (r != null) _drive(r), if (_town.isNotEmpty) _town].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14.5, color: Night.muted),
          ),
        ],
        const SizedBox(height: 16),
        Row(children: [for (var i = 0; i < 3; i++) _nightChip(i)]),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _fact(pt('starsClouds'), n?.clouds == null ? '…' : '${n!.clouds}%'),
            _fact(
                pt('starsMoon'),
                n?.moonrise == null
                    ? pt('moonOff')
                    : pt('moonAt', {'t': hm(n!.moonrise!)})),
            _fact(pt('starsMilky'), pt('milky$milky')),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          n == null
              ? pt('starsNoNight')
              : cloudy
                  ? pt('starsCloudy')
                  : leave != null && leave.isAfter(DateTime.now())
                      ? pt('starsLeave',
                          {'t': hm(leave), 'a': hm(n.from), 'b': hm(n.to)})
                      : pt('starsDark', {'a': hm(n.from), 'b': hm(n.to)}),
          style: body,
        ),
        if (!here) ...[
          const SizedBox(height: 16),
          NightButton(
            text: pt('starsBuild'),
            onTap: () => Navigator.of(context).pop(LuxPlace(
              name: s.name.isEmpty ? pt('starsPark') : s.name,
              subtitle: _town,
              lat: s.lat,
              lon: s.lon,
            )),
          ),
        ],
      ],
    );
  }

  Widget _nightChip(int i) {
    final on = i == _day, c = _night(i)?.clouds;
    final d = DateTime.now().add(Duration(days: i));
    return Expanded(
      child: Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _day = i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            margin: EdgeInsets.only(right: i < 2 ? 8 : 0),
            constraints: const BoxConstraints(minHeight: 46),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: on ? Night.cardOn : Night.card,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    i == 0 ? pt('today') : dayMonth(d),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: on ? Night.text : Night.muted,
                    ),
                  ),
                ),
                if (c != null) ...[
                  const SizedBox(width: 6),
                  Icon(
                    c < 45
                        ? Icons.nightlight_round
                        : c <= 65
                            ? Icons.nights_stay_rounded
                            : Icons.cloud_rounded,
                    size: 15,
                    color: c < 45 ? Night.warm : Night.muted,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _fact(String title, String value) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: Night.muted)),
            const SizedBox(height: 3),
            Text(value,
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  color: Night.text,
                )),
          ],
        ),
      );
}

class _LightsPainter extends CustomPainter {
  _LightsPainter(this.map, this.home, this.goal, this.line);
  final LightMap map;
  final (double, double) home;
  final (double, double)? goal;
  final List<List<double>>? line;

  @override
  void paint(Canvas canvas, Size size) {
    final (hx, hy) = lightCell(home.$1, home.$2);
    final view = Rect.fromLTRB(56, 130, size.width - 56, size.height * 0.52);
    var box = Rect.fromCenter(center: Offset(hx, hy), width: 0.9, height: 0.9);
    if (goal case (final a, final b)) {
      final (gx, gy) = lightCell(a, b);
      box = Rect.fromPoints(Offset(hx, hy), Offset(gx, gy));
      for (final p in line ?? const <List<double>>[]) {
        final (x, y) = lightCell(p[0], p[1]);
        box = box.expandToInclude(Rect.fromLTWH(x, y, 0, 0));
      }
    }
    final k = math
        .min(view.width / math.max(box.width, 0.05),
            view.height / math.max(box.height, 0.05))
        // The picture must cover the page and stay readable.
        .clamp(size.longestSide / 3.0, 1100.0);
    Offset at(double x, double y) =>
        view.center + (Offset(x, y) - box.center) * k;

    canvas.clipRect(Offset.zero & size);
    final p = Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter =
          const ColorFilter.mode(Color(0xFFD2D4E6), BlendMode.modulate);
    map.tiles.forEach((c, img) {
      final a = at(c.$1.toDouble(), c.$2.toDouble());
      canvas.drawImageRect(
        img,
        const Rect.fromLTWH(0, 0, 256, 256),
        Rect.fromLTWH(a.dx, a.dy, k + 0.6, k + 0.6),
        p,
      );
    });

    final h = at(hx, hy);
    if (goal case (final a, final b)) {
      final (gx, gy) = lightCell(a, b);
      final g = at(gx, gy);
      if (line case final l? when l.length > 1) {
        final path = Path();
        for (final (i, q) in l.indexed) {
          final (x, y) = lightCell(q[0], q[1]);
          final o = at(x, y);
          i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
        }
        final pen = Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round;
        canvas.drawPath(
            path,
            pen
              ..color = Night.ground
              ..strokeWidth = 8);
        canvas.drawPath(
            path,
            pen
              ..color = Night.route
              ..strokeWidth = 4.6);
      }
      canvas.drawCircle(
          g, 28, Paint()..color = Night.cool.withValues(alpha: 0.22));
      canvas.drawCircle(
          g,
          28,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = Night.cool);
      canvas.drawCircle(g, 7, Paint()..color = Night.warm);
    }
    canvas.drawCircle(h, 13, Paint()..color = Night.ground);
    canvas.drawCircle(h, 9.5, Paint()..color = Colors.white);
    canvas.drawCircle(h, 6.4, Paint()..color = Night.route);
  }

  @override
  bool shouldRepaint(_LightsPainter o) =>
      o.map != map || o.goal != goal || o.line != line;
}
