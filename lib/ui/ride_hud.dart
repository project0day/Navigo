/// Public transport guidance: what to do now on top, the trip below.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_state.dart';
import '../core/lux_theme.dart';
import '../core/strings.dart';
import '../places/place_text.dart';
import '../route/nav_phrases.dart';
import '../route/transit_model.dart';
import '../route/transit_session.dart';
import 'nav_hud.dart';
import 'route_panel.dart';
import 'widgets.dart';

/// Title and details of the current moment of the ride.
(String, String) rideText(AppState st) {
  final r = st.ride;
  final plan = st.transitPlan;
  if (r == null || plan == null) return ('', '');
  final leg = plan.legs[r.index];
  switch (r.phase) {
    case RidePhase.walk:
      return (
        '${S.of('inWalk')} · ${st.formatDistance(leg.distanceM)}',
        leg.toName,
      );
    case RidePhase.wait:
      final wait = r.departs.difference(DateTime.now()).inSeconds;
      return (
        wait > 45
            ? '${S.of('rideDeparts')} ${rideClock(r.departs)} · '
                '${st.formatDuration(wait.toDouble())}'
            : '${S.of('rideDeparts')} ${rideClock(r.departs)}',
        [
          if (r.lateMin >= 1) '${pt('lateBy', {'n': '${r.lateMin}'})} ·',
          leg.fromName,
          if (leg.headsign.isNotEmpty) '→ ${leg.headsign}',
        ].join(' '),
      );
    case RidePhase.ride:
      return (
        r.stopsLeft <= 1
            ? S.of('exitAt')
            : countOf(r.stopsLeft, 'stopsCount'),
        '${S.of('rideExit')}: ${leg.toName}',
      );
  }
}

String rideClock(DateTime at) {
  final l = at.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:'
      '${l.minute.toString().padLeft(2, '0')}';
}

class RideBanner extends StatelessWidget {
  const RideBanner({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final r = state.ride, plan = state.transitPlan;
    if (r == null || plan == null) return const SizedBox.shrink();
    if (r.phase == RidePhase.walk && r.guided) {
      return ManeuverBanner(state: state);
    }
    final leg = plan.legs[r.index];
    final (title, sub) = rideText(state);
    final alert = r.phase == RidePhase.ride && r.stopsLeft <= 1;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
      decoration: BoxDecoration(
        color: alert ? const Color(0xFFB3541E) : const Color(0xFF1F2A37),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          LineBadge(leg: leg, size: 46),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 21,
                    height: 1.12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: Colors.white,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  sub,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.86),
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

/// The line in its own colour, or the icon of the vehicle.
class LineBadge extends StatelessWidget {
  const LineBadge({super.key, required this.leg, this.size = 34});
  final TransitLeg leg;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final walk = leg.isWalk;
    final fg = walk ? t.onPrimary : transitTextColor(leg);
    final short = leg.line.isNotEmpty && leg.line.length <= 4;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.12),
      decoration: BoxDecoration(
        color: walk ? t.primary : transitColor(leg),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: short && !walk
            ? Text(
                leg.line,
                style: TextStyle(
                  fontSize: size * 0.5,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  color: fg,
                ),
              )
            : Icon(transitModeIcon(leg.mode),
                size: size * 0.62, color: fg, fill: 1),
      ),
    );
  }
}

class RideHud extends StatefulWidget {
  const RideHud({
    super.key,
    required this.state,
    required this.onStop,
    required this.onOverview,
    required this.onToggleSound,
    required this.onLeg,
    this.overviewActive = false,
  });

  final AppState state;
  final VoidCallback onStop, onOverview, onToggleSound;

  /// The rider says which leg it is.
  final ValueChanged<int> onLeg;
  final bool overviewActive;

  @override
  State<RideHud> createState() => _RideHudState();
}

class _RideHudState extends State<RideHud> {
  late final Timer _clock = Timer.periodic(
      const Duration(seconds: 10), (_) => mounted ? setState(() {}) : null);

  @override
  void initState() {
    super.initState();
    _clock.isActive;
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final st = widget.state;
    final r = st.ride, plan = st.transitPlan;
    if (r == null || plan == null) return const SizedBox.shrink();
    final left = r.eta.difference(DateTime.now()).inSeconds.toDouble();
    return NavSheetFrame(
      builder: (context, expanded) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 14, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rideClock(r.eta),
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
                        '${S.of('leftLabel')} '
                        '${st.formatDuration(left < 0 ? 0 : left)}',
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
                  icon: widget.overviewActive
                      ? Symbols.near_me_rounded
                      : Symbols.map_rounded,
                  tooltip:
                      S.of(widget.overviewActive ? 'followMe' : 'overview'),
                  onTap: widget.onOverview,
                ),
                const SizedBox(width: 8),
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
                  color: const Color(0xFFD93025),
                  onTap: widget.onStop,
                ),
              ],
            ),
            const SizedBox(height: 12),
            _strip(t, plan, r),
            if (expanded) ...[
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 250),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (var i = 0; i < plan.legs.length; i++)
                        _row(t, st, plan.legs[i], i, r),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// All legs in one bar, the finished part in full colour.
  Widget _strip(LuxTheme t, TransitItinerary plan, RideView r) => Row(
        children: [
          for (var i = 0; i < plan.legs.length; i++)
            Expanded(
              flex: plan.legs[i].durationSec.clamp(60, 100000),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.5),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    minHeight: 6,
                    value: i < r.index ? 1 : (i == r.index ? r.legProgress : 0),
                    color: plan.legs[i].isWalk
                        ? t.primary
                        : transitColor(plan.legs[i]),
                    backgroundColor: (plan.legs[i].isWalk
                            ? t.primary
                            : transitColor(plan.legs[i]))
                        .withValues(alpha: 0.25),
                  ),
                ),
              ),
            ),
        ],
      );

  Widget _row(LuxTheme t, AppState st, TransitLeg leg, int i, RideView r) {
    final now = i == r.index;
    final dim = i < r.index;
    return Opacity(
      opacity: dim ? 0.45 : 1,
      child: Material(
        color: now ? t.primary.withValues(alpha: 0.1) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: now ? null : () => widget.onLeg(i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                LineBadge(leg: leg, size: 32),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        leg.isWalk
                            ? '${S.of('inWalk')} · '
                                '${st.formatDistance(leg.distanceM)}'
                            : leg.fromName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: t.onBackground,
                        ),
                      ),
                      Text(
                        leg.isWalk
                            ? leg.toName
                            : '→ ${leg.toName} · '
                                '${countOf(leg.stops.length + 1, 'stopsCount')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: t.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  rideClock(leg.depart),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: t.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
