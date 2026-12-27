import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_state.dart';
import '../core/sky.dart';
import '../places/place_text.dart';
import '../places/space.dart';
import '../route/route_service.dart';
import 'page_parts.dart';
import 'sky_parts.dart';
import 'stars_page.dart';

/// The sky over a place this week. Pops with a place to drive to, if chosen.
class SkyPage extends StatefulWidget {
  const SkyPage({
    super.key,
    required this.lat,
    required this.lon,
    required this.routes,
    this.where,
  });

  final double lat, lon;
  final RouteService routes;
  final Future<String?>? where;

  @override
  State<SkyPage> createState() => _SkyPageState();
}

class _SkyDay {
  _SkyDay(this.moonAt, this.set, this.gold, this.rise, this.moon, this.moonUp);
  final DateTime moonAt;
  final DateTime? set, gold, rise, moon;
  final bool moonUp;
}

class _SkyPageState extends State<SkyPage> {
  int _day = 0;
  late final DateTime _now = DateTime.now();
  final Map<int, _SkyDay> _days = {};
  String? _where;
  List<SatPass>? _passes;
  bool _orbit = true;
  double? _kp;

  @override
  void initState() {
    super.initState();
    widget.where?.then((w) {
      if (mounted) setState(() => _where = w);
    });
    _load();
  }

  Future<void> _load() async {
    Space.I.kp().then((k) {
      if (mounted) setState(() => _kp = k);
    });
    final s = await Space.I.station();
    if (!mounted) return;
    if (s == null) return setState(() => _orbit = false);
    final p = await _look(s, _now.toUtc(), widget.lat, widget.lon);
    if (mounted) setState(() => _passes = p);
  }

  static Future<List<SatPass>> _look(
          Satellite s, DateTime from, double lat, double lon) =>
      Isolate.run(() => s.passes(from, lat, lon));

  _SkyDay _at(int i) => _days[i] ??= () {
        final la = widget.lat, lo = widget.lon;
        final d = DateTime(_now.year, _now.month, _now.day + i);
        final from = i == 0 ? _now : d;
        final set = sunEvent(from, la, lo, kRiseSun, rising: false);
        final gold = set == null
            ? null
            : sunEvent(set.subtract(const Duration(hours: 5)), la, lo, kGolden,
                rising: false);
        final up = moonPoint(from, la, lo).alt > kRiseMoon;
        return _SkyDay(
          i == 0 ? _now : d.add(const Duration(hours: 21)),
          set,
          gold,
          sunEvent(set ?? from, la, lo, kRiseSun, rising: true),
          moonEvent(from, la, lo, rising: !up),
          !up,
        );
      }();

  String _dir(double az) =>
      pt('dirs').split(',')[((az + 22.5) ~/ 45) % 8];

  Future<void> _stars() async {
    final nav = Navigator.of(context);
    final p = await openLuxPage<LuxPlace>(
      context,
      StarsPage(lat: widget.lat, lon: widget.lon, routes: widget.routes),
    );
    if (p != null && mounted) nav.pop(p);
  }

  @override
  Widget build(BuildContext context) {
    final day = _at(_day);
    final phase = MoonPhase.at(day.moonAt);
    final south = widget.lat < 0;
    final full = MoonPhase.next(_now, 180);
    final need = auroraNeeds(widget.lat, widget.lon);
    final pass = _passes?.firstOrNull;
    final w = MediaQuery.sizeOf(context).width;
    final moonSize = (w * 0.68).clamp(180.0, 330.0);

    return NightPage(
      child: Stack(
        children: [
          const Positioned.fill(child: StarDust()),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: Row(
                    children: [
                      const NightBack(),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              pt('skyTitle'),
                              style: const TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                color: Night.text,
                              ),
                            ),
                            Text(
                              [
                                dayMonth(day.moonAt),
                                if (_where case final p? when p.isNotEmpty) p,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 13.5, color: Night.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                    children: [
                      Center(
                        child: MoonView(
                            at: day.moonAt, size: moonSize, south: south),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        pt(phase.key),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: Night.text,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${pt('skyLit', {'p': '${(phase.lit * 100).round()}'})}'
                        ' · ${pt('nextFull', {'d': dayMonth(full)})}',
                        textAlign: TextAlign.center,
                        style:
                            const TextStyle(fontSize: 14.5, color: Night.muted),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          for (var i = 0; i < 7; i++)
                            Expanded(child: _dayCell(i, south)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (day.set case final s?)
                        _Row(
                          icon: Symbols.wb_twilight_rounded,
                          tint: Night.warm,
                          title: pt('sunsetRow'),
                          sub: day.gold == null || !day.gold!.isBefore(s)
                              ? null
                              : pt('goldFrom', {'t': hm(day.gold!)}),
                          value: hm(s),
                        ),
                      if (day.rise case final r?)
                        _Row(
                          icon: Symbols.wb_sunny_rounded,
                          tint: Night.warm,
                          title: pt('sunriseRow'),
                          value: hm(r),
                        ),
                      if (day.set == null && day.rise == null)
                        _Row(
                          icon: Symbols.wb_sunny_rounded,
                          tint: Night.warm,
                          title: pt('sunsetRow'),
                          sub: pt('sunNever'),
                        ),
                      if (day.moon case final m?)
                        _Row(
                          icon: Symbols.nightlight_rounded,
                          tint: Night.cool,
                          title: pt(day.moonUp ? 'moonrise' : 'moonset'),
                          value: hm(m),
                        ),
                      _Row(
                        icon: Symbols.satellite_alt_rounded,
                        tint: Night.cool,
                        title: pt('issRow'),
                        sub: !_orbit
                            ? pt('issNoData')
                            : _passes == null
                                ? '…'
                                : pass == null
                                    ? pt('issNone')
                                    : pt('issWay', {
                                        'a': _dir(pass.from.az),
                                        'b': _dir(pass.to.az),
                                        'm':
                                            '${(pass.end.difference(pass.start).inSeconds / 60).ceil()}',
                                      }),
                        value: pass == null ? null : hm(pass.start),
                        note: pass == null ||
                                pass.start.toLocal().day == _now.day
                            ? null
                            : dayMonth(pass.start),
                      ),
                      _Row(
                        icon: Symbols.airwave_rounded,
                        tint: const Color(0xFF6FE0B0),
                        title: pt('auroraRow'),
                        sub: _kp == null
                            ? null
                            : pt(_kp! >= need + 1
                                ? 'auroraYes'
                                : _kp! >= need - 0.6
                                    ? 'auroraLow'
                                    : 'auroraNo'),
                        value: _kp == null ? null : 'Kp ${_kp!.round()}',
                        last: true,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                  child: NightButton(
                    icon: Symbols.star_rounded,
                    text: pt('toStars'),
                    onTap: _stars,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _dayCell(int i, bool south) {
    final at = i == 0
        ? _now
        : DateTime(_now.year, _now.month, _now.day + i, 21);
    final on = i == _day;
    return Semantics(
      button: true,
      selected: on,
      label: dayMonth(at),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _day = i),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: on ? Night.cardOn : Night.cardOn.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              MoonView(at: at, size: 28, south: south),
              const SizedBox(height: 8),
              Text(
                '${at.day}',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: on ? Night.text : Night.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.tint,
    required this.title,
    this.sub,
    this.value,
    this.note,
    this.last = false,
  });

  final IconData icon;
  final Color tint;
  final String title;
  final String? sub, value, note;
  final bool last;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: last
            ? null
            : const BoxDecoration(
                border: Border(bottom: BorderSide(color: Night.line))),
        child: Row(
          children: [
            Icon(icon, size: 23, color: tint),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: Night.text,
                    ),
                  ),
                  if (sub != null) ...[
                    const SizedBox(height: 2),
                    Text(sub!,
                        style: const TextStyle(
                            fontSize: 13.5, color: Night.muted)),
                  ],
                ],
              ),
            ),
            if (value != null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    value!,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Night.text,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (note != null)
                    Text(note!,
                        style: const TextStyle(
                            fontSize: 12, color: Night.muted)),
                ],
              ),
          ],
        ),
      );
}
