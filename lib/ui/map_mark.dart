import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/geo_math.dart';
import '../core/strings.dart';
import '../places/air.dart';
import '../map/map_extras.dart';
import '../places/fires.dart';
import '../places/live_traffic.dart';
import '../places/place_text.dart';
import '../places/traffic.dart';
import '../places/wildfires.dart';
import 'sky_parts.dart';
import 'widgets.dart';

/// The app name written on the map. A tap opens the data credits.
class MapMark extends StatelessWidget {
  const MapMark({super.key, required this.light, required this.onTap});

  /// The map below is a light one.
  final bool light;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = light ? const Color(0xFF3C4654) : Colors.white;
    final glow = light ? Colors.white : const Color(0xFF0B0F16);
    return Semantics(
      button: true,
      label: 'Navigo Maps, ${pt('abData')}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text.rich(
            const TextSpan(
              text: 'Navigo',
              style: TextStyle(fontWeight: FontWeight.w800),
              children: [
                TextSpan(
                  text: ' Maps',
                  style: TextStyle(fontWeight: FontWeight.w500),
                ),
              ],
            ),
            maxLines: 1,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: 18,
              height: 1.1,
              letterSpacing: -0.45,
              color: ink.withValues(alpha: 0.78),
              shadows: [
                for (final o in const [
                  Offset(0.8, 0.8), Offset(-0.8, 0.8),
                  Offset(0.8, -0.8), Offset(-0.8, -0.8),
                ])
                  Shadow(
                      color: glow.withValues(alpha: 0.6),
                      offset: o,
                      blurRadius: 1.5),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Explains the colours of the air and fire layers.
class MapLegend extends StatelessWidget {
  const MapLegend({super.key, required this.air, required this.fire});
  final bool air, fire;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final small = TextStyle(fontSize: 11.5, color: t.onBackground);
    return IgnorePointer(
      child: LiquidGlass(
        radius: 14,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (air) ...[
                Text(pt('airLayer'),
                    style: small.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                Container(
                  width: 170,
                  height: 6,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    gradient: LinearGradient(
                        colors: [for (final b in AirService.bands) b.$2]),
                  ),
                ),
                const SizedBox(height: 3),
                SizedBox(
                  width: 170,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final v in const ['0', '40', '80', '100+'])
                        Text(v, style: small.copyWith(fontSize: 10.5)),
                    ],
                  ),
                ),
              ],
              if (air && fire) const SizedBox(height: 6),
              if (fire)
                for (final (icon, tint, size, key) in const [
                  (Symbols.local_fire_department_rounded, Color(0xFFE8542F),
                      16.0, 'fireArea'),
                  (Symbols.circle_rounded, Color(0xFFF2A65A), 9.0, 'fireDay'),
                ])
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 16,
                        child: Icon(icon, size: size, color: tint, fill: 1),
                      ),
                      const SizedBox(width: 5),
                      Flexible(child: Text(pt(key), style: small)),
                    ],
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

String fireAge(DateTime seen, [DateTime? now]) {
  final h = (now ?? DateTime.now()).difference(seen).inHours;
  return h < 1 ? pt('fireHour') : pt('fireAgo', {'h': '$h'});
}

Future<void> showFireSheet(BuildContext context, Fire f) => showLuxSheet(
      context: context,
      tag: 'fire',
      builder: (context) {
        final t = luxThemeOf(context);
        final at = f.seen.toLocal();
        String two(int v) => v.toString().padLeft(2, '0');
        Widget row(IconData icon, String text) => Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: t.textMuted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(text,
                        style: TextStyle(fontSize: 15, color: t.onBackground)),
                  ),
                ],
              ),
            );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Symbols.local_fire_department_rounded,
                    size: 30, color: Color(0xFFE8542F), fill: 1),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    pt('fireSpot'),
                    style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: t.onBackground),
                  ),
                ),
                IconButton(
                  tooltip: S.of('close'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Symbols.close_rounded),
                ),
              ],
            ),
            row(Symbols.schedule_rounded,
                '${two(at.day)}.${two(at.month)} ${two(at.hour)}:${two(at.minute)}'
                ' · ${fireAge(f.seen)}'),
            row(Symbols.thermostat_rounded, pt('firePower', {
              'p': f.power < 10
                  ? f.power.toStringAsFixed(1)
                  : '${f.power.round()}',
            })),
            const SizedBox(height: 14),
            Text(pt('fireNote'),
                style: TextStyle(
                    fontSize: 13, height: 1.4, color: t.textMuted)),
          ],
        );
      },
    );

String _ha(double v) {
  final s = '${v.round()}';
  return s.replaceAllMapped(
      RegExp(r'(?<=\d)(?=(\d{3})+$)'), (_) => '\u00A0');
}

Future<void> showWildfire(BuildContext context, Wildfire f) => showLuxSheet(
      context: context,
      tag: 'fire',
      builder: (context) {
        final t = luxThemeOf(context);
        final ground = [
          for (final (v, k) in [
            (f.forest, 'fireForest'),
            (f.scrub, 'fireScrub'),
            (f.fields, 'fireFields'),
          ])
            if (v >= 5) pt(k, {'p': '${v.round()}'}),
        ].join(', ');
        final rows = [
          (Symbols.crop_free_rounded, pt('fireBurnt', {'a': _ha(f.ha)})),
          if (f.contained case final c?)
            (Symbols.shield_rounded, pt('fireHeld', {'p': '$c'})),
          (Symbols.schedule_rounded, pt('fireBegan', {'d': dayMonth(f.began)})),
          (Symbols.update_rounded, pt('fireFresh', {'d': dayMonth(f.updated)})),
          if (ground.isNotEmpty) (Symbols.forest_rounded, ground),
          if (f.cause.isNotEmpty)
            (Symbols.help_rounded, pt('fireBy${f.cause}')),
        ];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Symbols.local_fire_department_rounded,
                    size: 30, color: Color(0xFFE8542F), fill: 1),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pt('fireWild'),
                        style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: t.onBackground),
                      ),
                      if (f.name.isNotEmpty)
                        Text(f.name,
                            style:
                                TextStyle(fontSize: 14, color: t.textMuted)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: S.of('close'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Symbols.close_rounded),
                ),
              ],
            ),
            for (final (icon, text) in rows)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  children: [
                    Icon(icon, size: 20, color: t.textMuted),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(text,
                          style:
                              TextStyle(fontSize: 15, color: t.onBackground)),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 14),
            Text(pt('fireFrom_${f.source}'),
                style: TextStyle(
                    fontSize: 13, height: 1.4, color: t.textMuted)),
          ],
        );
      },
    );

/// All that is known is asked for first, so the card does not grow later.
Future<void> showRoadEvent(
    BuildContext context, RoadEvent e, MapExtras map) async {
  final d = await LiveTraffic.I
          .about(e)
          .timeout(const Duration(milliseconds: 1800), onTimeout: () => null) ??
      RoadDetails(
        roads: [if (e.road.isNotEmpty) e.road],
        notes: [if (e.text.isNotEmpty) e.text],
        until: e.until,
      );
  final street = d.street.isNotEmpty
      ? d.street
      : await map
          .streetUnder(d.line)
          .timeout(const Duration(milliseconds: 700), onTimeout: () => '');
  if (!context.mounted) return;
  unawaited(map.markPart(d.line));
  await showLuxSheet(
    context: context,
    tag: 'road',
    builder: (_) => EventCard(event: e, details: d, street: street),
  );
  await map.markPart(const []);
}

/// What happened, where exactly and since when.
class EventCard extends StatelessWidget {
  const EventCard(
      {super.key, required this.event, required this.details, this.street = ''});
  final String street;
  final RoadEvent event;
  final RoadDetails details;

  static String _day(DateTime v) {
    final t = v.toLocal(), now = DateTime.now();
    return t.year == now.year ? dayMonth(t) : '${dayMonth(t)} ${t.year}';
  }

  static bool _today(DateTime v) =>
      DateUtils.isSameDay(v.toLocal(), DateTime.now());

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final st = context.read<AppState>();
    final d = details, now = DateTime.now();
    final (icon, tint) = MapExtras.eventLook(event.kind);
    final title = pt('ev_${event.kind.name}');
    final where = [
      ...d.roads,
      if (street.isNotEmpty && !d.roads.contains(street)) street,
      if (d.course case final c?)
        pt('evTowards', {'d': pt('dirsTo').split(',')[((c + 22.5) ~/ 45) % 8]}),
    ].join(' · ');
    final notes = [for (final n in d.notes) if (n != title) n];
    final me = st.lastGps;
    final facts = <(IconData, String)>[
      if (d.late > 0)
        (Symbols.hourglass_top_rounded, pt('evLate', {'n': '${d.late}'})),
      if (d.meters >= 30)
        (Symbols.straighten_rounded, pt('evSpan', {'d': st.formatDistance(d.meters)})),
      if (d.since case final v? when v.isBefore(now))
        (
          Symbols.schedule_rounded,
          _today(v)
              ? '${pt('evSince', {'t': hm(v)})} '
                  '(${st.formatDuration(now.difference(v).inSeconds.toDouble())})'
              : '${pt('evSince', {'t': _day(v)})} '
                  '(${pt('evDays', {'n': '${now.difference(v).inDays + 1}'})})',
        ),
      if (d.until case final v? when v.isAfter(now))
        (
          Symbols.event_available_rounded,
          pt('evUntil', {'t': _today(v) ? hm(v) : _day(v)}),
        ),
      if (d.until == null && d.line.isNotEmpty &&
          event.kind == RoadEventKind.closed)
        (Symbols.event_busy_rounded, pt('evNoEnd')),
      if (d.reports > 1)
        (Symbols.group_rounded, pt('evSeen', {'n': '${d.reports}'})),
      if (me != null)
        (
          Symbols.near_me_rounded,
          pt('evAway', {
            'd': st.formatDistance(
                distanceM(me.lat, me.lon, event.lat, event.lon)),
          }),
        ),
    ];

    Widget end(IconData i, String text, Color c) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(i, size: 18, color: c),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontSize: 15.5,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                      color: t.onBackground)),
            ),
          ],
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
              child: Icon(icon, size: 27, color: Colors.white, fill: 1),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: t.onBackground)),
                  if (where.isNotEmpty)
                    Text(where,
                        style: TextStyle(
                            fontSize: 14.5, height: 1.3, color: t.textMuted)),
                ],
              ),
            ),
            IconButton(
              tooltip: S.of('close'),
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Symbols.close_rounded),
            ),
          ],
        ),
        for (final (i, n) in notes.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 14 : 4),
            child: Text(n,
                style: TextStyle(
                    fontSize: 16,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: t.onBackground)),
          ),
        if (d.from.isNotEmpty || d.to.isNotEmpty) ...[
          const SizedBox(height: 14),
          if (d.from.isNotEmpty) ...[
            end(Symbols.trip_origin_rounded, d.from, t.textMuted),
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                margin: const EdgeInsets.only(left: 8, top: 3, bottom: 3),
                width: 2.4,
                height: 14,
                color: tint,
              ),
            ),
          ],
          if (d.to.isNotEmpty) end(Symbols.location_on_rounded, d.to, tint),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, text) in facts)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(
                  color: t.onBackground.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(i, size: 16, color: t.textMuted),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(text,
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: t.onBackground)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}
