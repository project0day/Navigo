/// Route preview card + navigation HUD (single surface family).
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../places/traffic.dart';
import '../map/map_extras.dart';
import '../core/app_state.dart';
import '../core/lux_theme.dart';
import '../core/strings.dart';
import '../places/place_text.dart';
import '../route/route_service.dart' show RouteKind;
import 'climb_view.dart';
import '../route/transit_model.dart';
import 'page_parts.dart';
import 'place_parts.dart';
import 'widgets.dart';

/// Icon per transit mode (GTFS normalised).
IconData transitModeIcon(TransitMode m) => switch (m) {
      TransitMode.walk => Symbols.directions_walk_rounded,
      TransitMode.bus => Symbols.directions_bus_rounded,
      TransitMode.subway => Symbols.directions_subway_rounded,
      TransitMode.tram => Symbols.tram_rounded,
      TransitMode.rail => Symbols.train_rounded,
      TransitMode.ferry => Symbols.directions_boat_rounded,
      TransitMode.other => Symbols.directions_transit_rounded,
    };

/// Local HH:mm for a UTC itinerary timestamp.

class ModeRow extends StatelessWidget {
  const ModeRow({super.key, required this.mode, required this.onPick});
  final TravelMode mode;
  final ValueChanged<TravelMode> onPick;

  static final _modes = [
    (TravelMode.car, Symbols.directions_car_rounded, 'car'),
    (TravelMode.bike, Symbols.directions_bike_rounded, 'bike'),
    (TravelMode.foot, Symbols.directions_walk_rounded, 'foot'),
    (TravelMode.transit, Symbols.directions_transit_rounded, 'transitShort'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final idx = _modes.indexWhere((m) => m.$1 == mode).clamp(0, 3);
    final thumb =
        t.isDark ? Color.lerp(t.surface, Colors.white, 0.12)! : Colors.white;
    return Container(
      height: 56,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.isDark
            ? Colors.black.withValues(alpha: 0.28)
            : t.onBackground.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment(-1 + 2 * idx / 3, 0),
            child: FractionallySizedBox(
              widthFactor: 0.25,
              heightFactor: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: thumb,
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x26000000),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final (i, m) in _modes.indexed)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onPick(m.$1),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          m.$2,
                          size: 21,
                          fill: i == idx ? 1 : 0,
                          color: i == idx ? t.primary : t.textMuted,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          S.of(m.$3),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight:
                                i == idx ? FontWeight.w700 : FontWeight.w500,
                            color: i == idx ? t.onBackground : t.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Start and end of the shown route; a tap changes them.
class RouteEnds extends StatelessWidget {
  const RouteEnds({super.key, required this.state, required this.onEdit});
  final AppState state;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final from = state.routeOrigin;
    final stops = state.isTransit ? 0 : state.routeStops.length;
    Widget line(IconData icon, Color color, String text, {bool bold = false}) =>
        Row(
          children: [
            Icon(icon, size: 16, color: color, fill: 1),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.25,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                  color: t.onBackground,
                ),
              ),
            ),
          ],
        );
    return Material(
      color: t.surfaceAlt,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    line(
                      from == null
                          ? Symbols.my_location_rounded
                          : Symbols.trip_origin_rounded,
                      t.primary,
                      from?.name ?? S.of('myLocation'),
                    ),
                    const SizedBox(height: 6),
                    if (stops > 0) ...[
                      line(
                        Symbols.more_vert_rounded,
                        t.textMuted,
                        state.routeStops.map((s) => s.name).join(', '),
                      ),
                      const SizedBox(height: 6),
                    ],
                    line(
                      Symbols.location_on_rounded,
                      const Color(0xFFE0484F),
                      state.destination?.name ?? '',
                      bold: true,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(Symbols.edit_rounded, size: 19, color: t.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Why there is no start button.
class PreviewNote extends StatelessWidget {
  const PreviewNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Symbols.info_rounded, size: 18, color: t.textMuted),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, height: 1.3, color: t.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

class RoutePreviewCard extends StatelessWidget {
  const RoutePreviewCard({
    super.key,
    required this.state,
    required this.onStart,
    required this.onClose,
    required this.onModeChanged,
    this.canStart = true,
    this.onPickAlt,
    required this.onEdit,
    required this.onSteps,
    this.onParking,
    this.onWhenGo,
  });

  final VoidCallback onEdit, onSteps;

  /// Lists car parks around the destination.
  final VoidCallback? onParking;

  /// Compares the hours to leave at.
  final VoidCallback? onWhenGo;

  final AppState state;
  final VoidCallback onStart;
  final VoidCallback onClose;
  final ValueChanged<TravelMode> onModeChanged;

  /// v5.3: false when the route starts at a planner-chosen point that is
  /// far from the device — the preview is shown, guidance is not offered.
  final bool canStart;

  /// v5.5: switch to another route variant (fastest / shorter…).
  final ValueChanged<int>? onPickAlt;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return GlassCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: state.formatDuration(state.routeSeconds),
                            style: TextStyle(
                              fontSize: 26,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              color: t.onBackground,
                            ),
                          ),
                          TextSpan(
                            text: '   ${state.formatDistance(state.routeMeters)}',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: t.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Symbols.flag_rounded,
                            size: 15, color: t.primary, fill: 1),
                        const SizedBox(width: 5),
                        Text(
                          _arrival(state.routeSeconds),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: t.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: t.surfaceAlt,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onClose,
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: Icon(Symbols.close_rounded,
                        size: 20, color: t.textMuted),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          RouteEnds(state: state, onEdit: onEdit),
          const SizedBox(height: 10),
          ModeRow(mode: state.mode, onPick: onModeChanged),
          if (state.mode == TravelMode.car) ...[
            const SizedBox(height: 10),
            _AvoidRow(state: state, onChanged: () => onModeChanged(state.mode)),
            if (onParking != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  if (onWhenGo != null) ...[
                    Expanded(
                      child: _tile(t, Symbols.schedule_rounded, pt('whenGo'),
                          onWhenGo!),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: _tile(
                        t,
                        Symbols.local_parking_rounded,
                        pt(onWhenGo == null ? 'parkNear' : 'parkShort'),
                        onParking!),
                  ),
                ],
              ),
            ],
          ],

          if (state.mode != TravelMode.car && state.routeLine.length > 1)
            ClimbView(state: state, line: state.routeLine),

          if (state.routeAlts.length > 1) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < state.routeAlts.length && i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _AltChip(
                      alt: state.routeAlts[i],
                      index: i,
                      selected: i == state.selectedAlt,
                      onTap: () => onPickAlt?.call(i),
                    ),
                  ),
                ],
              ],
            ),
          ],

          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _badgeCount(state) > 0 ||
                    state.incidentsCount > 0 ||
                    state.traffic.jams.isNotEmpty ||
                    state.traffic.events.isNotEmpty
                ? Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _BadgesRow(state: state),
                  )
                : const SizedBox(width: double.infinity),
          ),

          const SizedBox(height: 12),
          ArrivalNote(
            hours: state.destHours,
            arrival: DateTime.now()
                .add(Duration(seconds: state.routeSeconds.round())),
          ),
          if (canStart) ...[
            PrimaryButton(
              label: S.of('start'),
              icon: Symbols.navigation_rounded,
              onTap: onStart,
            ),
            const SizedBox(height: 4),
            _more(
                Symbols.format_list_bulleted_rounded, S.of('trSteps'), onSteps),
          ] else ...[
            PreviewNote(pt('farStart')),
            PrimaryButton(
              label: S.of('trSteps'),
              icon: Symbols.format_list_bulleted_rounded,
              onTap: onSteps,
            ),
          ],
        ],
      ),
    );
  }

  static Widget _tile(
          LuxTheme t, IconData icon, String label, VoidCallback onTap) =>
      Material(
        color: t.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 19, color: t.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: t.onBackground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  static Widget _more(IconData icon, String text, VoidCallback onTap) =>
      TextButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 20),
        label: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
      );

  static String _arrival(double seconds) {
    final at = DateTime.now().add(Duration(seconds: seconds.round()));
    return '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  }

  static int _badgeCount(AppState state) {
    final alts = state.routeAlts;
    if (state.selectedAlt >= alts.length) return 0;
    final a = alts[state.selectedAlt];
    var n = 0;
    if (a.hasToll) n++;
    if (a.hasHighway) n++;
    if (a.hasFerry) n++;
    return n;
  }
}

/// What the car route keeps away from; a tap plans it again.
class _AvoidRow extends StatelessWidget {
  const _AvoidRow({required this.state, required this.onChanged});
  final AppState state;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final rows = [
      (Symbols.toll_rounded, 'noTolls', state.avoidTolls, state.setAvoidTolls),
      (
        Symbols.add_road_rounded,
        'noMotorways',
        state.avoidMotorways,
        state.setAvoidMotorways
      ),
      (
        Symbols.directions_boat_rounded,
        'noFerries',
        state.avoidFerries,
        state.setAvoidFerries
      ),
    ];
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final (icon, name, on, set) in rows)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: LuxChoice(
                icon: icon,
                label: S.of(name),
                active: on,
                onTap: () {
                  set(!on);
                  onChanged();
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _AltChip extends StatelessWidget {
  const _AltChip({
    required this.alt,
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final RouteAlt alt;
  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final state = context.read<AppState>();
    final label = switch (alt.kind) {
      RouteKind.fast => S.of('altFastest'),
      RouteKind.free => S.of('altTollFree'),
      RouteKind.freeShort || RouteKind.short => S.of('altShortest'),
      RouteKind.lessToll => pt('lessToll'),
      RouteKind.flat => pt('flatWay'),
      RouteKind.other => pt('otherWay'),
    };
    final paid = alt.tollM >= 300 || alt.hasToll;
    final free = !paid && state.routeAlts.any((a) => a.tollM >= 300);
    return Material(
      color: selected ? t.primary.withValues(alpha: 0.14) : t.surfaceAlt,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? t.primary : Colors.transparent,
              width: 1.6,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected ? t.primary : t.textMuted,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                state.formatDuration(alt.seconds),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: selected ? t.primary : t.onBackground,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                state.formatDistance(alt.meters),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: t.textMuted),
              ),
              if (paid || free) ...[
                const SizedBox(height: 3),
                Text(
                  paid
                      ? pt('tollKm', {'d': state.formatDistance(alt.tollM)})
                      : pt('tollNone'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: paid ? const Color(0xFFE07B00) : t.primary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BadgesRow extends StatelessWidget {
  const _BadgesRow({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final alts = state.routeAlts;
    final a = state.selectedAlt < alts.length ? alts[state.selectedAlt] : null;
    final chips = <Widget>[
      if (a != null && a.hasToll)
        _badge(Symbols.toll_rounded, S.of('badgeToll'),
            Colors.deepOrange.shade400),
      if (a != null && a.hasHighway)
        _badge(Symbols.speed_rounded, S.of('badgeHighway'),
            Colors.blueGrey.shade400),
      if (a != null && a.hasFerry)
        _badge(Symbols.directions_boat_rounded, S.of('badgeFerry'),
            Colors.teal.shade300),
      if (state.traffic.jams.isNotEmpty)
        _badge(
          Symbols.traffic_rounded,
          state.traffic.minutes < 1
              ? '${pt('traffic')}: ${state.formatDistance(state.traffic.jams.fold(0.0, (a, j) => a + j.$2 - j.$1))}'
              : '${pt('traffic')}: +${state.traffic.minutes} ${S.of('min')}',
          const Color(0xFFD9502F),
        ),
      for (final k in {for (final e in state.traffic.events) e.$2.kind})
        if (k != RoadEventKind.works)
          _badge(MapExtras.eventLook(k).$1, pt('ev_${k.name}'),
              MapExtras.eventLook(k).$2),
      if (state.incidentsCount > 0)
        _badge(
          Symbols.construction_rounded,
          '${S.of('incidentsWorks')}: ${state.incidentsCount}',
          const Color(0xFFC77700),
        ),
    ];
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: chips,
    );
  }

  Widget _badge(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Big maneuver glyph for the HUD.
IconData maneuverIcon(String key) {
  final parts = key.split('|');
  final mod = parts.length > 1 ? parts[1] : '';
  final left = mod.contains('left');
  switch (parts[0]) {
    case 'roundabout' || 'rotary':
      return Symbols.roundabout_right_rounded;
    case 'arrive':
      return Symbols.sports_score_rounded;
    case 'ferry':
      return Symbols.directions_boat_rounded;
    case 'merge':
      return Symbols.merge_rounded;
    case 'fork' when mod != 'straight':
      return left ? Symbols.fork_left_rounded : Symbols.fork_right_rounded;
    case 'on ramp' || 'off ramp' when mod != 'straight':
      return left ? Symbols.ramp_left_rounded : Symbols.ramp_right_rounded;
  }
  return switch (mod) {
    'left' => Symbols.turn_left_rounded,
    'right' => Symbols.turn_right_rounded,
    'sharp left' => Symbols.turn_sharp_left_rounded,
    'sharp right' => Symbols.turn_sharp_right_rounded,
    'slight left' => Symbols.turn_slight_left_rounded,
    'slight right' => Symbols.turn_slight_right_rounded,
    'uturn' => Symbols.u_turn_left_rounded,
    _ => Symbols.straight_rounded,
  };
}

class NavSheetFrame extends StatefulWidget {
  const NavSheetFrame({super.key, required this.builder});

  /// Builds the sheet content for the current expansion state.
  final Widget Function(BuildContext context, bool expanded) builder;

  @override
  State<NavSheetFrame> createState() => _NavSheetFrameState();
}

class _NavSheetFrameState extends State<NavSheetFrame> {
  bool _expanded = false;

  void _toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final bottomPad = MediaQuery.of(context).viewPadding.bottom;
    return Container(
      decoration: BoxDecoration(
        color: t.isDark ? t.surface.withValues(alpha: 0.98) : t.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(color: t.outline.withValues(alpha: 0.8)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: t.isDark ? 0.5 : 0.16),
            blurRadius: 26,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The handle: tap toggles, drag up/down expands/collapses.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggle,
            onVerticalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              if (v < -60 && !_expanded) _toggle();
              if (v > 60 && _expanded) _toggle();
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 9),
              alignment: Alignment.center,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: _expanded ? 34 : 44,
                height: 4.5,
                decoration: BoxDecoration(
                  color: t.outline,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.bottomCenter,
            child: widget.builder(context, _expanded),
          ),
          SizedBox(height: bottomPad > 0 ? bottomPad : 8),
        ],
      ),
    );
  }
}

class ArrivalSummaryCard extends StatelessWidget {
  const ArrivalSummaryCard({
    super.key,
    required this.state,
    required this.onClose,
    this.onSave,
    this.onShare,
    this.onCar,
  });

  final AppState state;
  final VoidCallback onClose;
  final VoidCallback? onCar;
  final VoidCallback? onSave;
  final VoidCallback? onShare;

  static double _avg(AppState st) =>
      st.tripSeconds < 5 ? 0 : st.tripMeters / st.tripSeconds * 3.6;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return GlassCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.35, end: 1.0),
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeOutBack,
                builder: (context, s, child) =>
                    Transform.scale(scale: s, child: child),
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: const Color(0xFF22A35F),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: const Icon(
                    Symbols.check_rounded,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      S.of('arrived'),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      state.destination?.name ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: t.textMuted),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onClose,
                icon: Icon(Symbols.close_rounded, color: t.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ArrivalStat(
                  icon: Symbols.schedule_rounded,
                  label: S.of('tripDuration'),
                  value: state.tripSeconds,
                  format: state.formatDuration,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ArrivalStat(
                  icon: Symbols.straighten_rounded,
                  label: S.of('tripDistance'),
                  value: state.tripMeters,
                  format: state.formatDistance,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ArrivalStat(
                  icon: Symbols.speed_rounded,
                  label: S.of('avgSpeed'),
                  value: _avg(state),
                  format: (v) => v <= 0 ? '—' : '${v.round()} ${S.of('kmh')}',
                ),
              ),
            ],
          ),
          if (state.mode == TravelMode.car && state.car != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Symbols.directions_car_rounded,
                    size: 19, fill: 1, color: t.primary),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    pt('carKept'),
                    style: TextStyle(fontSize: 13.5, color: t.onBackground),
                  ),
                ),
                FilledButton.tonal(
                  onPressed: onCar,
                  child: Text(state.spot?.short.isNotEmpty ?? false
                      ? state.spot!.short
                      : pt('carAdd')),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              if (onSave != null)
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: t.outline),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      minimumSize: const Size.fromHeight(46),
                    ),
                    onPressed: onSave,
                    icon: const Icon(Symbols.star_rounded, size: 19),
                    label: Text(S.of('savePlace')),
                  ),
                ),
              if (onSave != null) const SizedBox(width: 8),
              if (onShare != null)
                _HudRoundBtn(
                  icon: Symbols.share_rounded,
                  tooltip: S.of('share'),
                  onTap: onShare!,
                ),
              if (onShare != null) const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: t.primary,
                    foregroundColor: t.onPrimary,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: onClose,
                  child: Text(S.of('done')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One stat tile of the arrival card.
class _ArrivalStat extends StatelessWidget {
  const _ArrivalStat({
    required this.icon,
    required this.label,
    required this.value,
    required this.format,
  });
  final IconData icon;
  final String label;
  final double value;
  final String Function(double) format;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: t.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.outline.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: t.textMuted),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: t.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: value),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (_, v, _) => Text(
              format(v),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// v5.7: compact round button inside the HUD row (overview toggle).
class _HudRoundBtn extends StatelessWidget {
  const _HudRoundBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: t.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            width: 46,
            height: 46,
            child: Icon(icon, size: 21, color: t.onBackground),
          ),
        ),
      ),
    );
  }
}

Color transitColor(TransitLeg leg) {
  final c = leg.color;
  if (c.length >= 7) {
    try {
      return Color(int.parse(c.substring(1), radix: 16) | 0xFF000000);
    } catch (_) {}
  }
  return const Color(0xFF5C7FA3);
}

Color transitTextColor(TransitLeg leg) {
  final c = leg.textColor;
  if (c.length >= 7) {
    try {
      return Color(int.parse(c.substring(1), radix: 16) | 0xFF000000);
    } catch (_) {}
  }
  return Colors.white;
}

