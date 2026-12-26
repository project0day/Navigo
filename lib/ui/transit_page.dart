/// Choosing a public transport trip and reading it step by step.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/lux_theme.dart';
import '../core/strings.dart';
import '../route/nav_phrases.dart';
import '../route/transit_model.dart';
import 'page_parts.dart';
import 'ride_hud.dart';
import 'route_panel.dart';
import 'widgets.dart';

String _vehicle(TransitMode m) => S.of(switch (m) {
      TransitMode.bus => 'trBus',
      TransitMode.subway => 'trMetro',
      TransitMode.tram => 'trTram',
      TransitMode.rail => 'trTrain',
      TransitMode.ferry => 'trFerry',
      _ => 'trOther',
    });

/// A walk that leads nowhere is not worth a line.
bool _shown(TransitLeg l) =>
    !l.isWalk || l.distanceM >= 40 || l.durationSec >= 90;

class TransitPreviewCard extends StatelessWidget {
  const TransitPreviewCard({
    super.key,
    required this.state,
    required this.onStart,
    required this.onClose,
    required this.onPick,
    required this.onModeChanged,
  });

  final AppState state;
  final VoidCallback onStart;
  final VoidCallback onClose;
  final ValueChanged<int> onPick;
  final ValueChanged<TravelMode> onModeChanged;

  void _steps(BuildContext context) =>
      openLuxPage(context, TransitStepsPage(onStart: onStart));

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final all = state.transitOptions;
    final quick = all.isEmpty
        ? null
        : all.reduce((a, b) => b.arrive.isBefore(a.arrive) ? b : a);
    final lazy =
        all.isEmpty ? null : all.reduce((a, b) => b.walkSec < a.walkSec ? b : a);
    return GlassCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  state.destination?.name ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: t.onBackground,
                  ),
                ),
              ),
              IconButton(
                onPressed: onClose,
                icon: Icon(Symbols.close_rounded, color: t.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ModeRow(mode: state.mode, onPick: onModeChanged),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.32),
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: all.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) => _Option(
                it: all[i],
                state: state,
                selected: identical(state.transitPlan, all[i]),
                tag: all.length < 2
                    ? null
                    : identical(all[i], quick)
                        ? S.of('trBest')
                        : identical(all[i], lazy)
                            ? S.of('trLess')
                            : null,
                onTap: () => identical(state.transitPlan, all[i])
                    ? _steps(context)
                    : onPick(i),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Material(
                  color: t.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _steps(context),
                    child: SizedBox(
                      height: 52,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Symbols.format_list_bulleted_rounded,
                              size: 20, color: t.primary),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              S.of('trSteps'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: t.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PrimaryButton(
                  label: S.of('transitStart'),
                  icon: Symbols.navigation_rounded,
                  onTap: onStart,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.it,
    required this.state,
    required this.selected,
    required this.onTap,
    this.tag,
  });
  final TransitItinerary it;
  final AppState state;
  final bool selected;
  final VoidCallback onTap;
  final String? tag;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final first = it.legs.where((l) => !l.isWalk).firstOrNull;
    final wait = it.depart.difference(DateTime.now()).inMinutes;
    final legs = it.legs.where(_shown).toList();
    return Material(
      color: selected ? t.primary.withValues(alpha: 0.1) : t.surfaceAlt,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? t.primary : Colors.transparent,
          width: 1.6,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(13, 11, 10, 11),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          state.formatDuration(it.durationSec.toDouble()),
                          style: TextStyle(
                            fontSize: 18,
                            height: 1.1,
                            fontWeight: FontWeight.w800,
                            color: t.onBackground,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Text(
                          '${rideClock(it.depart)} – ${rideClock(it.arrive)}',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: t.textMuted,
                          ),
                        ),
                        const Spacer(),
                        if (tag != null) _Tag(tag!, kLuxGreen),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 3,
                      runSpacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (var i = 0; i < legs.length; i++) ...[
                          if (i > 0)
                            Icon(Symbols.chevron_right_rounded,
                                size: 16, color: t.textMuted),
                          if (legs[i].isWalk)
                            _Walk(minutes: (legs[i].durationSec / 60).round())
                          else
                            LineChip(leg: legs[i]),
                        ],
                      ],
                    ),
                    const SizedBox(height: 7),
                    Text(
                      [
                        if (wait > 0 && wait < 60)
                          S.of('trLeaveIn').replaceAll(
                              '{t}', state.formatDuration(wait * 60.0)),
                        if (first != null && first.fromName.isNotEmpty)
                          first.fromName,
                        if (it.transfers <= 0)
                          S.of('transfersZero')
                        else
                          countOf(it.transfers, 'trChanges'),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: t.textMuted),
                    ),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Symbols.chevron_right_rounded
                    : Symbols.radio_button_unchecked_rounded,
                size: 22,
                color: selected ? t.primary : t.textMuted.withValues(alpha: 0.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          text,
          style: TextStyle(
              fontSize: 11, fontWeight: FontWeight.w700, color: color),
        ),
      );
}

class _Walk extends StatelessWidget {
  const _Walk({required this.minutes});
  final int minutes;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Symbols.directions_walk_rounded, size: 20, color: t.primary),
        Text(
          '${minutes < 1 ? 1 : minutes}',
          style: TextStyle(
              fontSize: 12, fontWeight: FontWeight.w700, color: t.primary),
        ),
      ],
    );
  }
}

/// Vehicle and line number in the colours of the line.
class LineChip extends StatelessWidget {
  const LineChip({super.key, required this.leg, this.big = false});
  final TransitLeg leg;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final fg = transitTextColor(leg);
    final size = big ? 16.0 : 13.0;
    return Container(
      constraints: const BoxConstraints(maxWidth: 150),
      padding: EdgeInsets.fromLTRB(5, big ? 4 : 3, 8, big ? 4 : 3),
      decoration: BoxDecoration(
        color: transitColor(leg),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(transitModeIcon(leg.mode), size: size + 4, color: fg, fill: 1),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              leg.line.isEmpty ? _vehicle(leg.mode) : leg.line,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: size,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  color: fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// The whole trip as plain instructions: walk, get on, ride, get off.
class TransitStepsPage extends StatelessWidget {
  const TransitStepsPage({super.key, this.onStart});

  /// Null while the ride is running.
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final st = context.watch<AppState>();
    final plan = st.transitPlan;
    if (plan == null) return Scaffold(backgroundColor: t.background);
    final legs = plan.legs;
    final now = st.ride?.index;
    final rides = legs.where((l) => !l.isWalk).length;
    var number = 0;
    final rows = <Widget>[
      _end(t, Symbols.my_location_rounded, S.of('trHere'),
          rideClock(plan.depart), t.primary),
    ];
    var seen = 0;
    for (var i = 0; i < legs.length; i++) {
      final leg = legs[i];
      if (!leg.isWalk) seen++;
      final change = leg.isWalk && seen > 0 && seen < rides;
      if (!change && !_shown(leg)) continue;
      if (!leg.isWalk && i > 0 && !legs[i - 1].isWalk) {
        rows.add(_stay(t, leg, ++number));
      }
      rows.add(leg.isWalk
          ? _walk(t, st, leg, ++number, change: change, now: now == i)
          : _RideStep(leg: leg, number: ++number, now: now == i));
    }
    rows.add(_end(t, Symbols.sports_score_rounded,
        st.destination?.name ?? '', rideClock(plan.arrive), kLuxRed));

    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  LuxPageHeader(
                    title: S.of('trSteps'),
                    subtitle: [
                      '${rideClock(plan.depart)} – ${rideClock(plan.arrive)}',
                      st.formatDuration(plan.durationSec.toDouble()),
                      '${S.of('inWalk')} '
                          '${st.formatDuration(plan.walkSec.toDouble())}',
                      if (plan.transfers <= 0)
                        S.of('transfersZero')
                      else
                        countOf(plan.transfers, 'trChanges'),
                    ].join(' · '),
                  ),
                  ...rows,
                ],
              ),
            ),
            if (onStart != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: PrimaryButton(
                  label: S.of('transitStart'),
                  icon: Symbols.navigation_rounded,
                  onTap: () {
                    Navigator.of(context).pop();
                    onStart!();
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  static Widget _end(
          LuxTheme t, IconData icon, String text, String time, Color color) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: Icon(icon, size: 27, color: color, fill: 1),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: t.onBackground,
                ),
              ),
            ),
            _time(t, time),
          ],
        ),
      );

  /// A change without a walk between the lines.
  static Widget _stay(LuxTheme t, TransitLeg next, int number) => _StepFrame(
        number: number,
        color: t.primary,
        dotted: true,
        child: Row(
          children: [
            Icon(Symbols.transfer_within_a_station_rounded,
                size: 24, color: t.primary, fill: 1),
            const SizedBox(width: 8),
            Expanded(
              child: Text('${S.of('trChange')} · ${next.fromName}',
                  style: _title(t)),
            ),
          ],
        ),
      );

  static Widget _walk(LuxTheme t, AppState st, TransitLeg leg, int number,
          {required bool change, required bool now}) =>
      _StepFrame(
        number: number,
        color: t.primary,
        dotted: true,
        now: now,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  change
                      ? Symbols.transfer_within_a_station_rounded
                      : Symbols.directions_walk_rounded,
                  size: 24,
                  color: t.primary,
                  fill: 1,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    [
                      S.of(change ? 'trChange' : 'trWalk'),
                      if (leg.distanceM >= 20) st.formatDistance(leg.distanceM),
                    ].join(' · '),
                    style: _title(t),
                  ),
                ),
                _time(t, st.formatDuration(leg.durationSec.toDouble())),
              ],
            ),
            if (leg.toName.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('${S.of('trTo')} ${leg.toName}', style: _body(t)),
            ],
          ],
        ),
      );

  static TextStyle _title(LuxTheme t) => TextStyle(
      fontSize: 16.5,
      height: 1.2,
      fontWeight: FontWeight.w800,
      color: t.onBackground);

  static TextStyle _body(LuxTheme t) => TextStyle(
      fontSize: 14.5,
      height: 1.3,
      fontWeight: FontWeight.w500,
      color: t.onBackground.withValues(alpha: 0.82));

  static Widget _time(LuxTheme t, String text) => Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: t.textMuted,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      );
}

/// A numbered card with the line of the trip running along its left side.
class _StepFrame extends StatelessWidget {
  const _StepFrame({
    required this.number,
    required this.color,
    required this.child,
    this.dotted = false,
    this.now = false,
  });
  final int number;
  final Color color;
  final Widget child;
  final bool dotted, now;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return CustomPaint(
      painter: _Rail(color: color, dotted: dotted),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 44,
            child: Padding(
              padding: const EdgeInsets.only(top: 17),
              child: Center(
                child: Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: t.background, width: 2.5),
                  ),
                  child: Text(
                    '$number',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1,
                      fontWeight: FontWeight.w800,
                      color: color.computeLuminance() > 0.5
                          ? Colors.black
                          : Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 5),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: now ? t.primary : Colors.transparent,
                  width: 1.6,
                ),
              ),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

class _Rail extends CustomPainter {
  const _Rail({required this.color, required this.dotted});
  final Color color;
  final bool dotted;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 6
      ..strokeCap = dotted ? StrokeCap.round : StrokeCap.butt;
    if (!dotted) {
      canvas.drawLine(const Offset(22, 0), Offset(22, size.height), p);
      return;
    }
    for (var y = 5.0; y < size.height; y += 11) {
      canvas.drawCircle(Offset(22, y), 3, p);
    }
  }

  @override
  bool shouldRepaint(_Rail old) => old.color != color || old.dotted != dotted;
}

class _RideStep extends StatefulWidget {
  const _RideStep({
    required this.leg,
    required this.number,
    required this.now,
  });
  final TransitLeg leg;
  final int number;
  final bool now;

  @override
  State<_RideStep> createState() => _RideStepState();
}

class _RideStepState extends State<_RideStep> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final st = context.read<AppState>();
    final leg = widget.leg;
    final to = leg.headsign.isNotEmpty ? leg.headsign : leg.toName;
    final stops = leg.stops.length + 1;
    return _StepFrame(
      number: widget.number,
      color: transitColor(leg),
      now: widget.now,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('${S.of('trTake')} ${_vehicle(leg.mode)}',
                  style: TransitStepsPage._title(t)),
              const SizedBox(width: 8),
              Flexible(child: LineChip(leg: leg, big: true)),
            ],
          ),
          const SizedBox(height: 6),
          Text('${S.of('trToward')} $to', style: TransitStepsPage._body(t)),
          const SizedBox(height: 10),
          _stop(
            t,
            leg.fromName,
            leg.depart,
            note: leg.platform.isEmpty
                ? (leg.realTime ? S.of('transitLiveOk') : null)
                : '${S.of('trPlatform')} ${leg.platform}',
          ),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: leg.stops.isEmpty
                ? null
                : () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 20,
                    child: leg.stops.isEmpty
                        ? null
                        : Icon(
                            _open
                                ? Symbols.expand_less_rounded
                                : Symbols.expand_more_rounded,
                            size: 20,
                            color: t.primary),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${S.of('trRide')} ${countOf(stops, 'stopsCount')} · '
                      '${st.formatDuration(leg.durationSec.toDouble())}',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: t.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_open)
            for (final s in leg.stops)
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 3, 0, 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.name,
                        style: TextStyle(fontSize: 13.5, color: t.textMuted),
                      ),
                    ),
                    if (s.time != null)
                      Text(
                        rideClock(s.time!),
                        style: TextStyle(fontSize: 13, color: t.textMuted),
                      ),
                  ],
                ),
              ),
          _stop(t, '${S.of('trGetOff')}: ${leg.toName}', leg.arrive),
        ],
      ),
    );
  }

  Widget _stop(LuxTheme t, String text, DateTime at, {String? note}) => Row(
        children: [
          SizedBox(
            width: 20,
            child: Center(
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border:
                      Border.all(color: transitColor(widget.leg), width: 3.2),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 15,
                height: 1.25,
                fontWeight: FontWeight.w700,
                color: t.onBackground,
              ),
            ),
          ),
          if (note != null) ...[
            const SizedBox(width: 6),
            _Tag(note, kLuxGreen),
          ],
          TransitStepsPage._time(t, rideClock(at)),
        ],
      );
}
