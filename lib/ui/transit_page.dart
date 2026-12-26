/// Choosing a public transport trip and reading it step by step.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/desk.dart';
import '../core/lux_theme.dart';
import '../core/strings.dart';
import '../places/place_text.dart';
import '../route/nav_phrases.dart';
import '../route/nav_notifications.dart';
import '../route/transit_model.dart';
import 'page_parts.dart';
import 'place_parts.dart';
import 'ride_hud.dart';
import 'route_panel.dart';
import 'widgets.dart';

String vehicleName(TransitMode m) => S.of(switch (m) {
      TransitMode.bus => 'trBus',
      TransitMode.subway => 'trMetro',
      TransitMode.tram => 'trTram',
      TransitMode.rail => 'trTrain',
      TransitMode.ferry => 'trFerry',
      _ => 'trOther',
    });

/// A walk that leads nowhere is not worth a line.
bool isShownLeg(TransitLeg l) =>
    !l.isWalk || l.distanceM >= 40 || l.durationSec >= 90;

/// Guidance makes sense shortly before the departure only.
bool isSoon(TransitItinerary? plan) =>
    plan != null &&
    plan.depart.difference(DateTime.now()) < const Duration(hours: 3);

class TransitPreviewCard extends StatelessWidget {
  const TransitPreviewCard({
    super.key,
    required this.state,
    required this.onStart,
    required this.onClose,
    required this.onPick,
    required this.onModeChanged,
    required this.canStart,
    required this.onEdit,
    required this.onWhen,
    required this.onSort,
  });

  /// The trip begins where the device is.
  final bool canStart;
  final VoidCallback onEdit;
  final ValueChanged<TransitWhen> onWhen;
  final ValueChanged<TransitSort> onSort;

  final AppState state;
  final VoidCallback onStart;
  final VoidCallback onClose;
  final ValueChanged<int> onPick;
  final ValueChanged<TravelMode> onModeChanged;

  void _steps(BuildContext context) =>
      openLuxPage(context, TransitStepsPage(onStart: _soon ? onStart : null));

  Future<void> _remind(TransitItinerary plan, bool on) async {
    if (on) {
      await Desk.forget();
      return state.setRemind('');
    }
    final to = state.destination;
    if (to == null) return;
    await NavNotifications.askNotify();
    await Desk.remind(plan, to);
    await state.setRemind(Desk.keyOf(plan));
  }

  bool get _soon => canStart && isSoon(state.transitPlan);

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final all = state.transitOptions;
    final quick = all.isEmpty
        ? null
        : sortTrips(all, TransitSort.fast, state.transitWhen).first;
    final lazy =
        all.isEmpty ? null : all.reduce((a, b) => b.walkSec < a.walkSec ? b : a);
    return GlassCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: RouteEnds(state: state, onEdit: onEdit)),
              IconButton(
                onPressed: onClose,
                icon: Icon(Symbols.close_rounded, color: t.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ModeRow(mode: state.mode, onPick: onModeChanged),
          const SizedBox(height: 10),
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                WhenPill(value: state.transitWhen, onPick: onWhen),
                if (all.length > 1)
                  for (final (by, name) in const [
                    (TransitSort.fast, 'sortFast'),
                    (TransitSort.changes, 'sortChanges'),
                    (TransitSort.walk, 'sortWalk'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: LuxChoice(
                        label: pt(name),
                        active: state.transitSort == by,
                        onTap: () => onSort(by),
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height *
                    (_soon ? 0.28 : 0.23)),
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
          if (!_soon) ...[
            PreviewNote(pt(canStart ? 'laterTrip' : 'farStart')),
          ],
          if (state.transitPlan case final plan?)
            ArrivalNote(
                hours: state.destHours, arrival: plan.arrive.toLocal()),
          if (state.routeStops.isNotEmpty) PreviewNote(pt('stopsCar')),
          if (state.transitPlan case final plan? when Desk.canRemind(plan))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: () {
                final on = state.remindKey == Desk.keyOf(plan);
                final at = plan.depart
                    .toLocal()
                    .subtract(const Duration(minutes: Desk.lead));
                return SizedBox(
                  height: 40,
                  child: LuxChoice(
                    icon: Symbols.notifications_active_rounded,
                    label: pt(on ? 'remindOn' : 'remind',
                        {'t': '${_two(at.hour)}:${_two(at.minute)}'}),
                    active: on,
                    onTap: () => _remind(plan, on),
                  ),
                );
              }(),
            ),
          if (!_soon)
            PrimaryButton(
              label: S.of('trSteps'),
              icon: Symbols.format_list_bulleted_rounded,
              onTap: () => _steps(context),
            )
          else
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

String _dayName(DateTime d) {
  final now = DateTime.now();
  final days = DateTime.utc(d.year, d.month, d.day)
      .difference(DateTime.utc(now.year, now.month, now.day))
      .inDays;
  if (days == 0) return pt('today');
  if (days == 1) return pt('tomorrow');
  return '${pt('d${d.weekday - 1}')}, ${_two(d.day)}.${_two(d.month)}';
}

String _two(int n) => n.toString().padLeft(2, '0');

/// The time of the trip; a tap changes it.
class WhenPill extends StatelessWidget {
  const WhenPill({super.key, required this.value, required this.onPick});
  final TransitWhen value;
  final ValueChanged<TransitWhen> onPick;

  @override
  Widget build(BuildContext context) {
    final at = value.at;
    final now = DateTime.now();
    final day = at == null || (at.day == now.day && at.month == now.month)
        ? ''
        : '${_dayName(at)}, ';
    return LuxChoice(
      icon: Symbols.schedule_rounded,
      label: at == null
          ? pt('whenNow')
          : pt(value.arrive ? 'arriveBy' : 'leaveAt',
              {'t': '$day${_two(at.hour)}:${_two(at.minute)}'}),
      active: at != null,
      more: true,
      onTap: () async {
        final w = await showLuxSheet<TransitWhen>(
          context: context,
          tag: 'when',
          scrollable: false,
          builder: (_) => _WhenSheet(value),
        );
        if (w != null) onPick(w);
      },
    );
  }
}

class _WhenSheet extends StatefulWidget {
  const _WhenSheet(this.value);
  final TransitWhen value;

  @override
  State<_WhenSheet> createState() => _WhenSheetState();
}

class _WhenSheetState extends State<_WhenSheet> {
  static const _step = 5, _days = 30;

  late int _kind = widget.value.at == null ? 0 : (widget.value.arrive ? 2 : 1);
  late final DateTime _today;
  late final FixedExtentScrollController _day, _hour, _min;
  late int _d, _h, _m;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _today = DateTime(now.year, now.month, now.day);
    var at = widget.value.at ?? now;
    if (at.isBefore(now)) at = now;
    // Up to the next step of the wheel.
    at = at.add(Duration(minutes: (_step - at.minute % _step) % _step));
    _d = DateTime.utc(at.year, at.month, at.day)
        .difference(DateTime.utc(now.year, now.month, now.day))
        .inDays
        .clamp(0, _days - 1);
    _h = at.hour;
    _m = at.minute ~/ _step;
    _day = FixedExtentScrollController(initialItem: _d);
    _hour = FixedExtentScrollController(initialItem: _h);
    _min = FixedExtentScrollController(initialItem: _m);
  }

  @override
  void dispose() {
    _day.dispose();
    _hour.dispose();
    _min.dispose();
    super.dispose();
  }

  DateTime _date(int i) => DateTime(_today.year, _today.month, _today.day + i);

  void _done() {
    final d = _date(_d);
    Navigator.of(context).pop(_kind == 0
        ? const TransitWhen()
        : TransitWhen(
            DateTime(d.year, d.month, d.day, _h, _m * _step), _kind == 2));
  }

  Widget _wheel(LuxTheme t, FixedExtentScrollController c, int count,
          String Function(int) text, ValueChanged<int> onPick,
          {bool loop = false}) =>
      ListWheelScrollView.useDelegate(
        controller: c,
        itemExtent: 42,
        diameterRatio: 1.7,
        overAndUnderCenterOpacity: 0.38,
        physics: const FixedExtentScrollPhysics(),
        onSelectedItemChanged: (i) => onPick(i % count),
        childDelegate: loop
            ? ListWheelChildLoopingListDelegate(
                children: [for (var i = 0; i < count; i++) _cell(t, text(i))])
            : ListWheelChildListDelegate(
                children: [for (var i = 0; i < count; i++) _cell(t, text(i))]),
      );

  Widget _cell(LuxTheme t, String text) => Center(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: t.onBackground,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LuxSeg<int>(
          value: _kind,
          onChanged: (k) => setState(() => _kind = k),
          options: [
            (0, pt('whenNow'), null),
            (1, pt('whenLeave'), null),
            (2, pt('whenArrive'), null),
          ],
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _kind == 0
              ? const SizedBox(width: double.infinity, height: 16)
              : SizedBox(
                  height: 216,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: t.surfaceAlt,
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            flex: 5,
                            child: _wheel(t, _day, _days,
                                (i) => _dayName(_date(i)), (i) => _d = i),
                          ),
                          Expanded(
                            flex: 2,
                            child: _wheel(
                                t, _hour, 24, _two, (i) => _h = i,
                                loop: true),
                          ),
                          _cell(t, ':'),
                          Expanded(
                            flex: 2,
                            child: _wheel(t, _min, 60 ~/ _step,
                                (i) => _two(i * _step), (i) => _m = i,
                                loop: true),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
        ),
        PrimaryButton(
          label: S.of('done'),
          icon: Symbols.check_rounded,
          onTap: _done,
        ),
      ],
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
    final legs = it.legs.where(isShownLeg).toList();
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
                        Expanded(
                          child: Text(
                            '${rideClock(it.depart)} – ${rideClock(it.arrive)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: t.textMuted,
                            ),
                          ),
                        ),
                        if (it.lateMin >= 2)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: _Tag(
                                pt('lateBy', {'n': '${it.lateMin}'}), kLuxAmber),
                          ),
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
              leg.line.isEmpty ? vehicleName(leg.mode) : leg.line,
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
      _end(
          t,
          st.routeOrigin == null
              ? Symbols.my_location_rounded
              : Symbols.trip_origin_rounded,
          st.routeOrigin?.name ?? S.of('trHere'),
          rideClock(plan.depart),
          t.primary),
    ];
    var seen = 0;
    for (var i = 0; i < legs.length; i++) {
      final leg = legs[i];
      if (!leg.isWalk) seen++;
      final change = leg.isWalk && seen > 0 && seen < rides;
      if (!change && !isShownLeg(leg)) continue;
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

  static Widget _time(LuxTheme t, String text, {Color? color}) => Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: color ?? t.textMuted,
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
              Text('${S.of('trTake')} ${vehicleName(leg.mode)}',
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
            was: leg.lateMin >= 1 ? leg.planned : null,
            note: leg.platform.isEmpty
                ? (leg.realTime && leg.lateMin < 1
                    ? S.of('transitLiveOk')
                    : null)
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

  /// [was] is the timetable time of a late vehicle.
  Widget _stop(LuxTheme t, String text, DateTime at,
          {String? note, DateTime? was}) =>
      Row(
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
          if (was != null) ...[
            const SizedBox(width: 8),
            Text(
              rideClock(was),
              style: TextStyle(
                fontSize: 13,
                color: t.textMuted,
                decoration: TextDecoration.lineThrough,
              ),
            ),
          ],
          TransitStepsPage._time(t, rideClock(at),
              color: was == null ? null : kLuxAmber),
        ],
      );
}
