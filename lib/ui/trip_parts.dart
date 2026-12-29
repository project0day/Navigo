/// Pieces of the trips page: way drawings, tiles and the trip page.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/journal.dart';
import '../core/journal_stats.dart';
import '../core/strings.dart';
import '../places/place_text.dart';
import 'page_parts.dart';
import 'widgets.dart';

String speedText(AppState st, double ms) => st.metric
    ? '${(ms * 3.6).round()} ${S.of('kmh')}'
    : '${(ms * 2.23694).round()} mph';

String two(int n) => '$n'.padLeft(2, '0');

String dayText(DateTime d) =>
    '${d.day} ${pt('months').split(' ')[d.month - 1]} ${d.year}';

String tripTitle(Trip t) {
  final to = t.to.trim();
  if (t.from.isNotEmpty && to.isNotEmpty) return '${t.from} → $to';
  if (to.isNotEmpty) return to;
  if (t.from.isNotEmpty) return t.from;
  return pt('tripOne');
}

IconData modeIcon(TravelMode m) => switch (m) {
      TravelMode.car => Symbols.directions_car_rounded,
      TravelMode.bike => Symbols.directions_bike_rounded,
      TravelMode.foot => Symbols.directions_walk_rounded,
      TravelMode.transit => Symbols.directions_bus_rounded,
    };

String countryName(String cc) => Journal.I.names[cc] ?? cc;

/// Draws ways fitted into the box, north up.
class WaysPainter extends CustomPainter {
  WaysPainter(this.lines, this.color, {this.width = 3, this.ends = false, this.dot});

  final List<List<List<double>>> lines;
  final Color color;
  final double width;
  final bool ends;
  final Color? dot;

  @override
  void paint(Canvas canvas, Size size) {
    var a0 = 90.0, a1 = -90.0, o0 = 180.0, o1 = -180.0;
    for (final l in lines) {
      for (final p in l) {
        a0 = math.min(a0, p[0]);
        a1 = math.max(a1, p[0]);
        o0 = math.min(o0, p[1]);
        o1 = math.max(o1, p[1]);
      }
    }
    if (a1 < a0) return;
    final kx = math.cos((a0 + a1) / 2 * math.pi / 180);
    final w = math.max((o1 - o0) * kx, 1e-6), h = math.max(a1 - a0, 1e-6);
    final pad = width * 3 + 6;
    final s = math.min((size.width - pad * 2) / w, (size.height - pad * 2) / h);
    final dx = (size.width - w * s) / 2, dy = (size.height - h * s) / 2;
    Offset at(List<double> p) =>
        Offset(dx + (p[1] - o0) * kx * s, dy + (a1 - p[0]) * s);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    for (final l in lines) {
      if (l.length < 2) continue;
      final path = Path()..moveTo(at(l.first).dx, at(l.first).dy);
      for (var i = 1; i < l.length; i++) {
        final o = at(l[i]);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, paint);
    }
    if (ends && lines.isNotEmpty && lines.first.length > 1) {
      final l = lines.first;
      final ring = Paint()..color = dot ?? Colors.white;
      canvas.drawCircle(at(l.first), width * 1.9, Paint()..color = color);
      canvas.drawCircle(at(l.first), width * 1.0, ring);
      canvas.drawCircle(at(l.last), width * 2.2, ring);
      canvas.drawCircle(at(l.last), width * 1.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(WaysPainter o) =>
      !identical(o.lines, lines) || o.color != color || o.width != width;
}

/// The way of one trip, small, once it is read.
class TripShape extends StatelessWidget {
  const TripShape(this.trip, {super.key, this.size = 52});
  final Trip trip;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: t.primary.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(14),
      ),
      child: trip.track
          ? FutureBuilder(
              future: Journal.I.line(trip),
              builder: (_, s) => s.data == null || s.data!.length < 2
                  ? Icon(modeIcon(trip.mode), color: t.primary, size: 22)
                  : CustomPaint(
                      painter: WaysPainter([s.data!], t.primary, width: 2.2),
                    ),
            )
          : Icon(modeIcon(trip.mode), color: t.primary, size: 22),
    );
  }
}

class StatTile extends StatelessWidget {
  const StatTile(this.label, this.value, {super.key, this.icon});
  final String label, value;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return LuxCard(
      padding: const EdgeInsets.fromLTRB(13, 12, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: t.textMuted),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: t.textMuted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: t.onBackground,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Two tiles a row.
Widget tileGrid(List<Widget> tiles) => Column(
      children: [
        for (var i = 0; i < tiles.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: tiles[i]),
              const SizedBox(width: 10),
              Expanded(
                  child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox()),
            ],
          ),
        ],
      ],
    );

/// A row of a place list with a share bar.
class ShareRow extends StatelessWidget {
  const ShareRow({
    super.key,
    required this.lead,
    required this.name,
    required this.value,
    required this.part,
  });
  final String lead, name, value;
  final double part;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(lead, style: const TextStyle(fontSize: 20)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: t.onBackground,
                        ),
                      ),
                    ),
                    Text(
                      value,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: t.onBackground,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: part.clamp(0.02, 1.0),
                    minHeight: 4,
                    color: t.primary,
                    backgroundColor: t.primary.withValues(alpha: 0.12),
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

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: t.onBackground,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// One badge: earned in colour, the rest with their progress.
class BadgeTile extends StatelessWidget {
  const BadgeTile(this.b, {super.key});
  final TripBadge b;

  static const _icons = {
    'km100': Symbols.flag_rounded,
    'km1000': Symbols.route_rounded,
    'km10000': Symbols.workspace_premium_rounded,
    'earth': Symbols.public_rounded,
    'trips100': Symbols.repeat_rounded,
    'long300': Symbols.road_rounded,
    'long800': Symbols.sprint_rounded,
    'lands2': Symbols.flight_takeoff_rounded,
    'lands5': Symbols.luggage_rounded,
    'lands10': Symbols.globe_rounded,
    'towns10': Symbols.location_city_rounded,
    'towns50': Symbols.apartment_rounded,
    'night': Symbols.dark_mode_rounded,
    'early': Symbols.wb_twilight_rounded,
    'bike': Symbols.directions_bike_rounded,
    'walk': Symbols.hiking_rounded,
  };

  static const _tint = {
    'earth': Color(0xFF2F7DE1),
    'night': Color(0xFF6C5CE7),
    'early': Color(0xFFF2994A),
    'bike': Color(0xFF00A3A3),
    'walk': Color(0xFFD9488F),
  };

  String _need(AppState st) {
    String n(double v) => v >= 1000 && v.round() == v
        ? v.round().toString().replaceAllMapped(
            RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]} ')
        : v.round().toString();
    final have = n(math.min(b.have, b.need).floorToDouble());
    final km = S.of('km');
    return switch (b.id) {
      'km100' || 'km1000' || 'km10000' || 'earth' || 'bike' || 'walk' =>
        '$have / ${n(b.need)} $km',
      'long300' || 'long800' => '${n(b.need)} $km ${pt('bs_long')}',
      'lands2' || 'lands5' || 'lands10' => '$have / ${n(b.need)} ${pt('bs_lands')}',
      'towns10' || 'towns50' => '$have / ${n(b.need)} ${pt('bs_towns')}',
      'trips100' => '$have / ${n(b.need)} ${pt('bs_trips')}',
      'night' => '$have / ${n(b.need)} ${pt('bs_night')}',
      _ => '$have / ${n(b.need)} ${pt('bs_early')}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final st = context.read<AppState>();
    final c = _tint[b.id] ?? t.primary;
    return LuxCard(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
      child: Column(
        children: [
          SizedBox(
            width: 54,
            height: 54,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: b.done ? 1 : b.part,
                    strokeWidth: 3,
                    color: b.done ? c : c.withValues(alpha: 0.55),
                    backgroundColor: t.outline.withValues(alpha: 0.35),
                  ),
                ),
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: b.done ? c : t.surfaceAlt,
                  ),
                  child: Icon(
                    _icons[b.id] ?? Symbols.star_rounded,
                    size: 22,
                    fill: b.done ? 1 : 0,
                    color: b.done ? Colors.white : t.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            pt('b_${b.id}'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.2,
              fontWeight: FontWeight.w700,
              color: b.done ? t.onBackground : t.textMuted,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _need(st),
            maxLines: 2,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, height: 1.25, color: t.textMuted),
          ),
        ],
      ),
    );
  }
}

Future<void> openTrip(BuildContext context, Trip trip) =>
    openLuxPage(context, TripPage(trip: trip));

class TripPage extends StatelessWidget {
  const TripPage({super.key, required this.trip});
  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final st = context.watch<AppState>();
    final tr = trip;
    String hm(DateTime d) => '${two(d.hour)}:${two(d.minute)}';
    final towns = tr.cities.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
              16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            LuxPageHeader(title: tripTitle(tr), subtitle: dayText(tr.start)),
            LuxCard(
              child: SizedBox(
                height: 250,
                child: tr.track
                    ? FutureBuilder(
                        future: Journal.I.line(tr),
                        builder: (_, s) => s.data == null || s.data!.length < 2
                            ? Center(
                                child: Icon(modeIcon(tr.mode),
                                    size: 40, color: t.primary))
                            : Padding(
                                padding: const EdgeInsets.all(8),
                                child: CustomPaint(
                                  painter: WaysPainter([s.data!], t.primary,
                                      width: 4, ends: true, dot: t.surface),
                                ),
                              ),
                      )
                    : Center(
                        child: Icon(modeIcon(tr.mode), size: 40, color: t.primary)),
              ),
            ),
            const SizedBox(height: 12),
            tileGrid([
              StatTile(pt('tripDist'), st.formatDistance(tr.meters),
                  icon: Symbols.straighten_rounded),
              StatTile(pt('tripTime'), st.formatDuration(tr.seconds),
                  icon: Symbols.schedule_rounded),
              StatTile(pt('tripStart'), hm(tr.start),
                  icon: Symbols.trip_origin_rounded),
              StatTile(pt('tripEnd'), hm(tr.end), icon: Symbols.flag_rounded),
              if (tr.avg > 0)
                StatTile(pt('avgSpeed'), speedText(st, tr.avg),
                    icon: Symbols.speed_rounded),
              if (tr.top > 0)
                StatTile(pt('topSpeed'), speedText(st, tr.top),
                    icon: Symbols.bolt_rounded),
            ]),
            if (tr.countries.isNotEmpty) ...[
              SectionTitle(pt('whereBeen')),
              LuxCard(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                child: Column(
                  children: [
                    for (final c in tr.countries.entries)
                      ShareRow(
                        lead: JournalStats.flag(c.key),
                        name: countryName(c.key),
                        value: st.formatDistance(c.value),
                        part: c.value / tr.meters,
                      ),
                    for (final g in towns.take(12))
                      ShareRow(
                        lead: '',
                        name: g.key.split('|').last,
                        value: st.formatDistance(g.value),
                        part: g.value / tr.meters,
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 22),
            Center(
              child: TextButton.icon(
                onPressed: () async {
                  final yes = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: Text(pt('deleteTrip')),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: Text(S.of('cancel'))),
                        TextButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: Text(pt('tripDelete'))),
                      ],
                    ),
                  );
                  if (yes != true) return;
                  await Journal.I.remove(tr);
                  if (context.mounted) Navigator.pop(context);
                },
                icon: const Icon(Symbols.delete_rounded),
                label: Text(pt('deleteTrip')),
                style: TextButton.styleFrom(foregroundColor: t.textMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
