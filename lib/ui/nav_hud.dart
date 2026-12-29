/// The driver's screen: next maneuver on top, speed and arrival below.
library;

import 'dart:async';

import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'sky_parts.dart';
import '../route/detour.dart';
import '../route/sun_glare.dart';
import '../core/app_state.dart';
import '../core/strings.dart';
import '../route/maneuver_text.dart';
import '../route/route_service.dart';
import '../route/speed_cameras.dart';
import '../places/photo_cache.dart';
import '../places/place_text.dart';
import '../route/nav_notifications.dart';
import '../map/map_extras.dart';
import '../places/traffic.dart';
import 'ride_hud.dart';
import 'route_panel.dart';
import 'widgets.dart';

const _red = Color(0xFFD93025);

/// A distance split in number and unit, rounded so it does not flicker.
(String, String) navDistance(AppState st, double m) {
  final double shown;
  if (m >= 1000) {
    shown = m;
  } else if (m >= 250) {
    shown = (m / 50).round() * 50;
  } else {
    shown = (m / 10).round() * 10;
  }
  final t = st.formatDistance(shown).split(' ');
  return (t.first, t.length > 1 ? t[1] : '');
}

/// A small picture of the turn ahead; takes no room until it is there.
class _TurnShot extends StatefulWidget {
  const _TurnShot(this.url, {super.key});
  final String url;

  @override
  State<_TurnShot> createState() => _TurnShotState();
}

class _TurnShotState extends State<_TurnShot> {
  late final Future<Uint8List?> _bytes = PhotoCache.I.get(widget.url);

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _bytes,
        builder: (context, snap) {
          final b = snap.data;
          if (b == null) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(left: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(
                b,
                width: 104,
                height: 74,
                fit: BoxFit.cover,
                cacheWidth: (104 * MediaQuery.devicePixelRatioOf(context)).round(),
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          );
        },
      );
}

class ManeuverBanner extends StatelessWidget {
  const ManeuverBanner({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final nav = state.navView;
    final bg = t.isDark ? const Color(0xFF12573C) : const Color(0xFF0E7A4E);
    const fg = Colors.white;
    final lost = state.navPhase == NavPhase.rerouting || nav.offRoute;
    final (num, unit) = navDistance(state, nav.distance);
    final lanes = !lost && nav.distance < 900 ? nav.lanes : const <Lane>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: BoxDecoration(
            color: lost ? const Color(0xFF3C4043) : bg,
            borderRadius: BorderRadius.vertical(
              top: const Radius.circular(22),
              bottom: Radius.circular(lanes.isEmpty && nav.then == null ? 22 : 16),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 16,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: lost
                      ? _lost(fg)
                      : Row(
                          children: [
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              child: Icon(
                                maneuverIcon(nav.key),
                                key: ValueKey(nav.key),
                                color: fg,
                                size: 52,
                                weight: 600,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(child: _what(nav, num, unit, fg)),
                            if (nav.exit.isNotEmpty) _exit(nav.exit),
                            if (nav.photo case final u?) _TurnShot(u, key: ValueKey(u)),
                          ],
                        ),
                ),
                if (lanes.isNotEmpty) _lanes(lanes),
              ],
            ),
          ),
        ),
        if (!lost && nav.then != null) _then(nav.then!, bg, fg),
      ],
    );
  }

  Widget _what(NavView nav, String num, String unit, Color fg) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: num),
                TextSpan(
                  text: ' $unit',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            style: TextStyle(
              fontSize: 32,
              height: 1.05,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              color: fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 3),
          Text(
            nav.road.isEmpty ? maneuverTitle(nav.key) : nav.road,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 17,
              height: 1.15,
              fontWeight: FontWeight.w600,
              color: fg.withValues(alpha: 0.95),
            ),
          ),
        ],
      );

  Widget _lost(Color fg) => Row(
        children: [
          SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(strokeWidth: 3, color: fg),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              S.of(state.navView.offline ? 'noNetRoute' : 'rerouting'),
              maxLines: 2,
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w700, color: fg),
            ),
          ),
        ],
      );

  Widget _exit(String no) => Container(
        margin: const EdgeInsets.only(left: 10),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white, width: 1.6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Symbols.ramp_right_rounded, size: 16, color: Colors.white),
            const SizedBox(width: 3),
            Text(
              no,
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: Colors.white),
            ),
          ],
        ),
      );

  Widget _lanes(List<Lane> lanes) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.2),
          borderRadius:
              const BorderRadius.vertical(bottom: Radius.circular(16)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < lanes.length; i++) ...[
                if (i > 0)
                  Container(
                    width: 1.2,
                    height: 24,
                    margin: const EdgeInsets.symmetric(horizontal: 7),
                    color: Colors.white.withValues(alpha: 0.28),
                  ),
                for (final d in lanes[i].dirs.isEmpty
                    ? const ['straight']
                    : lanes[i].dirs)
                  Icon(
                    maneuverIcon('turn|$d'),
                    size: 28,
                    weight: lanes[i].valid ? 700 : 400,
                    color: Colors.white
                        .withValues(alpha: lanes[i].valid ? 1 : 0.35),
                  ),
              ],
            ],
          ),
        ),
      );

  Widget _then(String key, Color bg, Color fg) => Container(
        margin: const EdgeInsets.only(left: 14),
        padding: const EdgeInsets.fromLTRB(14, 6, 12, 7),
        decoration: BoxDecoration(
          color: Color.lerp(bg, Colors.black, 0.22),
          borderRadius:
              const BorderRadius.vertical(bottom: Radius.circular(14)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              S.of('thenShort'),
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w600, color: fg),
            ),
            const SizedBox(width: 6),
            Icon(maneuverIcon(key), size: 22, color: fg, weight: 600),
          ],
        ),
      );
}

/// Camera ahead: limit sign, countdown and what to do.
/// Accident, closure or jam ahead, with the way that is left to it.
class RoadCard extends StatelessWidget {
  const RoadCard({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final r = state.camAlert == null && state.detour == null
        ? state.roadAhead
        : null;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      layoutBuilder: (now, old) =>
          Stack(alignment: Alignment.topLeft, children: [...old, ?now]),
      child: r == null ? const SizedBox.shrink() : _card(context, r),
    );
  }

  Widget _card(BuildContext context, RoadAhead r) {
    final t = luxThemeOf(context);
    final (icon, tint) = MapExtras.eventLook(r.kind);
    final inside = r.distance <= 0 && r.length > 0;
    final (num, unit) = navDistance(state, inside ? r.length : r.distance);
    final sub = [
      if (r.length > 0 && !inside)
        pt('roadLong', {'d': state.formatDistance(r.length)}),
      if (r.minutes > 0) pt('roadLost', {'m': '${r.minutes}'}),
    ].join(', ');
    return Container(
      key: ValueKey(r.id),
      padding: const EdgeInsets.fromLTRB(10, 9, 18, 9),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.outline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.24),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
            child: Icon(icon, color: Colors.white, size: 27, fill: 1),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  inside ? pt('roadLeft', {'d': '$num $unit'}) : '$num $unit',
                  style: TextStyle(
                    fontSize: 20,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: t.onBackground,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [pt('ev_${r.kind.name}'), if (sub.isNotEmpty) sub].join(', '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: t.textMuted,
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

String detourText(Detour d) => d.saved < 1
    ? pt('detourShut')
    : pt(d.closed ? 'detourShutSay' : 'detourSay', {'m': '${d.saved}'});

/// A faster way: take it or stay.
class DetourCard extends StatelessWidget {
  const DetourCard(
      {super.key,
      required this.state,
      required this.onTake,
      required this.onStay});
  final AppState state;
  final VoidCallback onTake, onStay;

  @override
  Widget build(BuildContext context) {
    final d = state.detour;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      layoutBuilder: (now, old) =>
          Stack(alignment: Alignment.topLeft, children: [...old, ?now]),
      child: d == null ? const SizedBox.shrink() : _card(context, d),
    );
  }

  Widget _card(BuildContext context, Detour d) {
    final t = luxThemeOf(context);
    final far = state.formatDistance(d.extra.abs());
    final sub = [
      pt(d.closed ? 'detourClosed' : 'detourJam'),
      if (d.extra.abs() >= 300) d.extra > 0 ? '+$far' : '−$far',
    ].join(', ');
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
    Text label(String key) => Text(pt(key),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700));
    return Container(
      key: ValueKey(d),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: t.outline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.24),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration:
                    BoxDecoration(color: t.primary, shape: BoxShape.circle),
                child: Icon(Symbols.alt_route_rounded,
                    color: t.onPrimary, size: 27),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.saved < 1
                          ? pt('detourShut')
                          : pt('detourWin', {'m': '${d.saved}'}),
                      style: TextStyle(
                        fontSize: 19,
                        height: 1.15,
                        fontWeight: FontWeight.w800,
                        color: t.onBackground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sub,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: t.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: onStay,
                  style: TextButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    backgroundColor: t.surfaceAlt,
                    foregroundColor: t.onBackground,
                    shape: shape,
                  ),
                  child: label('detourStay'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: onTake,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    backgroundColor: t.primary,
                    foregroundColor: t.onPrimary,
                    shape: shape,
                  ),
                  child: label('detourTake'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Warns that a low sun will shine into the eyes. A tap puts it away.
class SunCard extends StatelessWidget {
  const SunCard({super.key, required this.state, required this.onHush});
  final AppState state;
  final VoidCallback onHush;

  @override
  Widget build(BuildContext context) {
    final g = state.camAlert == null &&
            state.roadAhead == null &&
            state.detour == null
        ? state.sunAlert
        : null;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      layoutBuilder: (now, old) =>
          Stack(alignment: Alignment.topLeft, children: [...old, ?now]),
      child: g == null
          ? const SizedBox.shrink()
          : GestureDetector(
              key: ValueKey(g.to.round()),
              onTap: onHush,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
                decoration: BoxDecoration(
                  color: Night.warm,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const Icon(Symbols.wb_sunny_rounded,
                        size: 27, fill: 1, color: Night.onWarm),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _title(g),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Night.onWarm,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            pt('sunLen', {
                              'd': state.formatDistance(g.length),
                              't': hm(g.end),
                            }),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: Night.onWarm,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  static String _title(Glare g) {
    final wait = g.start.difference(DateTime.now()).inSeconds;
    return wait < 25
        ? pt('sunNow')
        : pt('sunSoon', {'t': '${(wait / 60).ceil()} ${S.of('min')}'});
  }
}

/// The road to the finish: driven part, slow traffic and low sun.
class _TripBar extends CustomPainter {
  _TripBar(this.done, this.left, this.jams, this.glares, this.ink, this.back);
  final double done, left;
  final List<(double, double, int)> jams;
  final List<Glare> glares;
  final Color ink, back;

  @override
  void paint(Canvas canvas, Size size) {
    final all = done + left;
    if (all <= 0) return;
    void bar(double a, double b, Color c) {
      final x = (a / all).clamp(0.0, 1.0) * size.width;
      final y = (b / all).clamp(0.0, 1.0) * size.width;
      if (y - x < 0.5) return;
      canvas.drawRect(Rect.fromLTRB(x, 0, y, size.height), Paint()..color = c);
    }

    canvas.clipRRect(RRect.fromRectAndRadius(
        Offset.zero & size, Radius.circular(size.height / 2)));
    bar(0, all, back);
    for (final g in glares) {
      bar(g.from, g.to, Night.warm);
    }
    for (final (a, b, level) in jams) {
      bar(a, b, level > 1 ? const Color(0xFFE5402F) : const Color(0xFFF6A02D));
    }
    bar(0, done, ink);
  }

  @override
  bool shouldRepaint(_TripBar o) =>
      o.done != done || o.jams != jams || o.glares != glares || o.ink != ink;
}

class CameraCard extends StatelessWidget {
  const CameraCard({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final a = state.camAlert;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutBack,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween(begin: const Offset(-0.12, 0), end: Offset.zero)
              .animate(anim),
          child: child,
        ),
      ),
      layoutBuilder: (now, old) =>
          Stack(alignment: Alignment.topLeft, children: [...old, ?now]),
      child: a == null
          ? const SizedBox.shrink()
          : _card(context, a, key: ValueKey('${a.cam.lat},${a.cam.lon}')),
    );
  }

  Widget _card(BuildContext context, CamAlert a, {Key? key}) {
    final t = luxThemeOf(context);
    final hot = a.speeding;
    final fg = hot ? Colors.white : t.onBackground;
    final (num, unit) = navDistance(state, a.distanceM);
    final showLimit = a.limit != null && a.cam.kind != CamKind.redLight;
    return AnimatedContainer(
      key: key,
      duration: const Duration(milliseconds: 240),
      padding: const EdgeInsets.fromLTRB(10, 9, 16, 9),
      decoration: BoxDecoration(
        color: hot ? _red : t.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
            color: hot ? const Color(0xFFB3261C) : t.outline, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.24),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 52,
            height: 52,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(
                        end: (a.distanceM / a.leadM).clamp(0.0, 1.0)),
                    duration: const Duration(milliseconds: 900),
                    builder: (_, v, _) => CircularProgressIndicator(
                      value: v,
                      strokeWidth: 3.4,
                      strokeCap: StrokeCap.round,
                      color: hot ? Colors.white : _red,
                      backgroundColor: fg.withValues(alpha: 0.14),
                    ),
                  ),
                ),
                if (showLimit)
                  LimitSign(limit: a.limit!, size: 42)
                else
                  Icon(
                    a.cam.kind == CamKind.redLight
                        ? Symbols.traffic_rounded
                        : Symbols.speed_camera_rounded,
                    size: 27,
                    color: hot ? Colors.white : _red,
                    fill: 1,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 11),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Symbols.speed_camera_rounded,
                      size: 15, color: hot ? Colors.white : _red, fill: 1),
                  const SizedBox(width: 4),
                  Text(
                    hot ? S.of('slowDown') : S.of('camChip'),
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: fg.withValues(alpha: hot ? 1 : 0.75)),
                  ),
                ],
              ),
              Text(
                '$num $unit',
                style: TextStyle(
                  fontSize: 22,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  color: fg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The round road sign.
class LimitSign extends StatelessWidget {
  const LimitSign({super.key, required this.limit, this.size = 50});
  final int limit;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: _red, width: size * 0.115),
        ),
        child: Text(
          '$limit',
          style: TextStyle(
            fontSize: size * (limit > 99 ? 0.34 : 0.42),
            height: 1,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
            color: const Color(0xFF17181A),
          ),
        ),
      );
}

class NavHud extends StatefulWidget {
  const NavHud({
    super.key,
    required this.state,
    required this.onStop,
    required this.onOverview,
    required this.onToggleSound,
    this.overviewActive = false,
  });
  final AppState state;
  final VoidCallback onStop;
  final VoidCallback onOverview;
  final VoidCallback onToggleSound;
  final bool overviewActive;

  @override
  State<NavHud> createState() => _NavHudState();
}

class _NavHudState extends State<NavHud> {
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  String get _arrival {
    final at = DateTime.now()
        .add(Duration(seconds: widget.state.remainingSeconds.round()));
    return '${at.hour.toString().padLeft(2, '0')}:'
        '${at.minute.toString().padLeft(2, '0')}';
  }

  String get _elapsed {
    final start = widget.state.navStartedAt;
    return widget.state.formatDuration(start == null
        ? 0
        : DateTime.now().difference(start).inSeconds.toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final st = widget.state;
    return NavSheetFrame(
      builder: (context, expanded) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _Speed(state: st),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _arrival,
                        style: TextStyle(
                          fontSize: 25,
                          height: 1.05,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                          color: t.onBackground,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${st.formatDuration(st.remainingSeconds)} · '
                        '${st.formatDistance(st.remainingMeters)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: t.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                NavRoundButton(
                  icon: st.voiceOn
                      ? Symbols.volume_up_rounded
                      : Symbols.volume_off_rounded,
                  tooltip: S.of('sound'),
                  onTap: widget.onToggleSound,
                ),
                const SizedBox(width: 8),
                NavRoundButton(
                  icon: Symbols.close_rounded,
                  tooltip: S.of('stop'),
                  color: _red,
                  onTap: widget.onStop,
                ),
              ],
            ),
            if (expanded) ...[
              const SizedBox(height: 14),
              CustomPaint(
                size: const Size(double.infinity, 6),
                painter: _TripBar(
                  math.max(0, st.routeMeters - st.remainingMeters),
                  st.remainingMeters,
                  st.traffic.jams,
                  st.glares,
                  t.primary,
                  t.surfaceAlt,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Symbols.schedule_rounded, size: 17, color: t.textMuted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${S.of('elapsed')} $_elapsed',
                      style: TextStyle(fontSize: 13.5, color: t.textMuted),
                    ),
                  ),
                  IconButton(
                    tooltip: S.of('share'),
                    onPressed: () => NavNotifications.shareText(
                      S.of('share'),
                      pt('tripNote', {
                        'p': st.destination?.name ?? '',
                        't': _arrival,
                      }),
                    ),
                    icon: Icon(Symbols.ios_share_rounded,
                        size: 20, color: t.primary),
                  ),
                  TextButton.icon(
                    onPressed: widget.onOverview,
                    icon: Icon(
                      widget.overviewActive
                          ? Symbols.near_me_rounded
                          : Symbols.map_rounded,
                      size: 20,
                    ),
                    label: Text(S.of(
                        widget.overviewActive ? 'followMe' : 'overview')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class NavRoundButton extends StatelessWidget {
  const NavRoundButton({
    super.key,
    required this.icon,
    required this.onTap,
    required this.tooltip,
    this.color,
  });
  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: color ?? t.surfaceAlt,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(icon,
                size: 24, color: color == null ? t.onBackground : Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Live speed with the limit sign on its shoulder.
class _Speed extends StatelessWidget {
  const _Speed({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final over = state.isOverspeed;
    final lim = state.speedLimitKmh;
    final v = state.metric ? state.speedKmh : state.speedKmh / 1.609344;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          width: 60,
          height: 60,
          decoration: BoxDecoration(
            color: over ? _red : t.surfaceAlt,
            shape: BoxShape.circle,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${v.round().clamp(0, 299)}',
                style: TextStyle(
                  fontSize: 23,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  color: over ? Colors.white : t.onBackground,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                state.metric ? S.of('kmh') : 'mph',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: over
                      ? Colors.white.withValues(alpha: 0.85)
                      : t.textMuted,
                ),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          child: lim == null
              ? const SizedBox(height: 46)
              : Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: LimitSign(
                    limit: state.metric ? lim : (lim / 1.609344).round(),
                    size: 46,
                  ),
                ),
        ),
      ],
    );
  }
}

/// Guidance in the small picture-in-picture window.
class MiniNav extends StatelessWidget {
  const MiniNav({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final nav = state.navView;
    final done = state.navPhase == NavPhase.arrived;
    final ride = state.ride;
    final lost = (ride == null || ride.guided) &&
        (state.navPhase == NavPhase.rerouting || nav.offRoute);
    final riding = ride != null && !ride.guided;
    final leg = riding ? state.transitPlan?.legs[ride.index] : null;
    final (rideTitle, rideSub) = riding ? rideText(state) : ('', '');
    final (num, unit) = navDistance(state, nav.distance);
    final eta = DateTime.now()
        .add(Duration(seconds: state.remainingSeconds.round()));
    final at = '${eta.hour.toString().padLeft(2, '0')}:'
        '${eta.minute.toString().padLeft(2, '0')}';
    const white = TextStyle(color: Colors.white, fontWeight: FontWeight.w700);
    return MediaQuery.withNoTextScaling(
      child: LayoutBuilder(
        builder: (_, box) {
          final k = (box.maxWidth / 200).clamp(0.6, 1.6);
          return Column(
            children: [
              Container(
                width: double.infinity,
                color: lost
                    ? const Color(0xFF3C4043)
                    : leg != null
                        ? const Color(0xFF1F2A37)
                        : const Color(0xFF0E7A4E),
                padding: EdgeInsets.symmetric(horizontal: 10 * k, vertical: 7 * k),
                child: Row(
                  children: [
                    Icon(
                      done
                          ? Symbols.sports_score_rounded
                          : lost
                              ? Symbols.sync_rounded
                              : leg != null
                                  ? transitModeIcon(leg.mode)
                                  : maneuverIcon(nav.key),
                      color: Colors.white,
                      size: 34 * k,
                      weight: 600,
                    ),
                    SizedBox(width: 8 * k),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            done
                                ? S.of('arrived')
                                : lost
                                    ? S.of(nav.offline ? 'noNetRoute' : 'rerouting')
                                    : riding
                                        ? rideTitle
                                        : '$num $unit',
                            maxLines: lost || done || riding ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: white.copyWith(
                                fontSize: (lost || done || riding ? 13 : 21) * k,
                                height: 1.1),
                          ),
                          if (!lost && !done)
                            Text(
                              riding
                                  ? rideSub
                                  : nav.road.isEmpty
                                      ? maneuverTitle(nav.key)
                                      : nav.road,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: white.copyWith(
                                  fontSize: 11.5 * k,
                                  fontWeight: FontWeight.w600),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (!done)
                Container(
                  width: double.infinity,
                  color: const Color(0xE6202124),
                  padding:
                      EdgeInsets.symmetric(horizontal: 10 * k, vertical: 5 * k),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '$at  ·  ${state.formatDuration(state.remainingSeconds)}'
                      '${ride == null ? '  ·  ${state.formatDistance(state.remainingMeters)}' : ''}',
                      style: white.copyWith(fontSize: 12.5 * k),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
