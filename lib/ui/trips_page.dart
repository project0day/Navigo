/// My trips: distance by period, places, badges and every way driven.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/journal.dart';
import '../core/journal_stats.dart';
import '../core/lux_theme.dart';
import '../core/strings.dart';
import '../places/fuel.dart';
import '../places/place_text.dart';
import 'fuel_parts.dart';
import 'page_parts.dart';
import 'widgets.dart';
import 'trip_parts.dart';

Future<void> openTrips(BuildContext context) =>
    openLuxPage(context, const TripsPage());

class TripsPage extends StatefulWidget {
  const TripsPage({super.key, this.price});

  /// Euros a litre, asked at the pumps nearby when null.
  final double? price;

  @override
  State<TripsPage> createState() => _TripsPageState();
}

class _TripsPageState extends State<TripsPage> {
  Span _span = Span.month;
  TravelMode? _mode;
  int? _bar;
  bool _allTowns = false;
  late double? _price = widget.price;

  String _waysKey = '';
  List<List<List<double>>> _ways = const [];

  @override
  void initState() {
    super.initState();
    if (_price == null) _askPrice();
  }

  Future<void> _askPrice() async {
    final st = context.read<AppState>();
    final here = st.lastGps ?? st.lastCamera;
    if (here == null) return;
    final all = await FuelPrices.I.along([[here.lat, here.lon]], st.fuel, km: 10);
    if (!mounted || all == null || all.isEmpty) return;
    final v = [for (final f in all) ?f.prices[st.fuel]?.eur];
    if (v.isEmpty) return;
    setState(() => _price = v[v.length ~/ 2]);
  }

  Future<void> _readWays(List<Trip> trips, String key) async {
    final out = <List<List<double>>>[];
    for (final t in trips.where((t) => t.track)) {
      final l = await Journal.I.line(t);
      if (l.length > 1) out.add(l);
      if (_waysKey != key) return;
    }
    if (mounted && _waysKey == key) setState(() => _ways = out);
  }

  static const _spans = {
    Span.month: ('spanMonth', 'spanMonthLong'),
    Span.half: ('spanHalf', 'spanHalfLong'),
    Span.year: ('spanYear', 'spanYearLong'),
    Span.all: ('spanAll', 'spanAllLong'),
  };

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = luxThemeOf(context);
    return ListenableBuilder(
      listenable: Journal.I,
      builder: (context, _) {
        final now = DateTime.now();
        final all = Journal.I.trips;
        final modes = {for (final x in all) x.mode};
        final trips = JournalStats.within(all, _span, now, mode: _mode);
        final sums = Sums(trips);
        final key = '${_span.name}|${_mode?.name}|${trips.length}|'
            '${trips.isEmpty ? '' : trips.last.id}';
        if (key != _waysKey) {
          _waysKey = key;
          WidgetsBinding.instance
              .addPostFrameCallback((_) => _readWays(trips, key));
        }
        final months = pt('months').split(' ');
        final bars = JournalStats.bars(trips, _span, now, months);
        final placesWait = trips.any((x) => x.track && !x.placed);
        return Scaffold(
          backgroundColor: t.background,
          body: SafeArea(
            bottom: false,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                  16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
              children: [
                LuxPageHeader(title: pt('myTrips'), subtitle: pt('myTripsSub')),
                _periods(st, t, all, now),
                if (modes.length > 1) ...[
                  const SizedBox(height: 10),
                  _modes(t, modes),
                ],
                const SizedBox(height: 12),
                _hero(st, t, sums),
                const SizedBox(height: 12),
                _chart(st, t, bars),
                const SizedBox(height: 12),
                tileGrid([
                  StatTile(pt('tripTime'), st.formatDuration(sums.seconds),
                      icon: Symbols.schedule_rounded),
                  StatTile(pt('tripCount'), '${trips.length}',
                      icon: Symbols.route_rounded),
                  StatTile(pt('avgSpeed'),
                      sums.avg > 0 ? speedText(st, sums.avg) : '—',
                      icon: Symbols.speed_rounded),
                  StatTile(pt('topSpeed'),
                      sums.top > 0 ? speedText(st, sums.top) : '—',
                      icon: Symbols.bolt_rounded),
                  StatTile(
                      pt('longestTrip'),
                      sums.longest == null
                          ? '—'
                          : st.formatDistance(sums.longest!.meters),
                      icon: Symbols.road_rounded),
                  StatTile(
                      '${pt('countriesN')} · ${pt('citiesN')}',
                      '${sums.countries.length} · ${sums.cities.length}',
                      icon: Symbols.public_rounded),
                ]),
                SectionTitle(pt('myRoads')),
                _roads(t, trips),
                if (sums.countries.isNotEmpty || placesWait) ...[
                  SectionTitle(pt('whereBeen')),
                  _places(st, t, sums, placesWait),
                ],
                SectionTitle(pt('badgesTitle')),
                _badges(all),
                if (_mode == null || _mode == TravelMode.car)
                  if (trips.any((x) => x.mode == TravelMode.car)) ...[
                    const SizedBox(height: 12),
                    _fuel(st, t, trips),
                  ],
                SectionTitle(pt('tripsList')),
                _list(st, t, trips),
                const SizedBox(height: 18),
                _settings(st, t),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _periods(AppState st, LuxTheme t, List<Trip> all, DateTime now) {
    return Row(
      children: [
        for (final (i, s) in Span.values.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              button: true,
              selected: s == _span,
              child: GestureDetector(
                onTap: () => setState(() {
                  _span = s;
                  _bar = null;
                }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
                  decoration: BoxDecoration(
                    color: s == _span ? t.primary : t.surface,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pt(_spans[s]!.$1),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: s == _span
                              ? t.onPrimary.withValues(alpha: 0.85)
                              : t.textMuted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _km(st, Sums(JournalStats.within(all, s, now, mode: _mode)).meters),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: s == _span ? t.onPrimary : t.onBackground,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Whole kilometres with thin spaces, the way an odometer reads.
  static String _km(AppState st, double m) {
    if (!st.metric) return st.formatDistance(m);
    if (m < 10000) return st.formatDistance(m);
    final s = (m / 1000).round().toString().replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+$)'), (x) => '${x[1]} ');
    return '$s ${S.of('km')}';
  }

  Widget _modes(LuxTheme t, Set<TravelMode> have) {
    final list = <(TravelMode?, String, IconData?)>[
      (null, pt('allModes'), null),
      if (have.contains(TravelMode.car))
        (TravelMode.car, pt('modeCar'), Symbols.directions_car_rounded),
      if (have.contains(TravelMode.bike))
        (TravelMode.bike, pt('modeBike'), Symbols.directions_bike_rounded),
      if (have.contains(TravelMode.foot))
        (TravelMode.foot, pt('modeFoot'), Symbols.directions_walk_rounded),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (m, label, icon) in list)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                selected: _mode == m,
                onSelected: (_) => setState(() {
                  _mode = m;
                  _bar = null;
                }),
                avatar: icon == null
                    ? null
                    : Icon(icon,
                        size: 18, color: _mode == m ? t.onPrimary : t.textMuted),
                label: Text(label),
                showCheckmark: false,
                selectedColor: t.primary,
                backgroundColor: t.surface,
                side: BorderSide.none,
                shape: const StadiumBorder(),
                labelStyle: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: _mode == m ? t.onPrimary : t.onBackground,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _hero(AppState st, LuxTheme t, Sums s) {
    final earth = s.meters / 40075000;
    final fun = s.meters < 1000
        ? null
        : earth >= 1
            ? pt('earthTimes', {'n': earth.toStringAsFixed(earth < 10 ? 1 : 0)})
            : pt('earthPart', {
                'p': (earth * 100).toStringAsFixed(earth < 0.1 ? 1 : 0)
              });
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            t.primary,
            Color.lerp(t.primary, const Color(0xFF14213D), 0.45)!,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            pt(_spans[_span]!.$2),
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.82),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _km(st, s.meters),
              style: const TextStyle(
                fontSize: 44,
                height: 1.1,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: Colors.white,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            [
              pt('tripsN', {'n': '${s.trips.length}'}),
              if (s.seconds > 0) st.formatDuration(s.seconds),
            ].join(' · '),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.92),
            ),
          ),
          if (fun != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Symbols.public_rounded,
                    size: 16, color: Colors.white.withValues(alpha: 0.8)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    fun,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _chart(AppState st, LuxTheme t, List<Bar> bars) {
    final top = bars.map((b) => b.meters).fold(1.0, math.max);
    final pick = _bar != null && _bar! < bars.length
        ? _bar!
        : bars.lastIndexWhere((b) => b.meters > 0);
    final thin = bars.length > 14;
    final months = pt('months').split(' ');
    final p = pick < 0 ? null : bars[pick];
    final when = p == null
        ? ''
        : switch (_span) {
            Span.month => '${p.from.day} ${months[p.from.month - 1]}',
            Span.all => '${p.from.year}',
            _ => '${months[p.from.month - 1]} ${p.from.year}',
          };
    return LuxCard(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    when,
                    style: TextStyle(fontSize: 13.5, color: t.textMuted),
                  ),
                ),
                Text(
                  p == null ? '' : _km(st, p.meters),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: t.onBackground,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
        height: 120,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final (i, b) in bars.indexed)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _bar = i),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        width: thin ? 6 : 20,
                        height: math.max(3, b.meters / top * 90),
                        decoration: BoxDecoration(
                          color: t.primary.withValues(
                              alpha: i == pick ? 1 : (b.meters > 0 ? 0.42 : 0.14)),
                          borderRadius: BorderRadius.circular(thin ? 3 : 5),
                        ),
                      ),
                      const SizedBox(height: 7),
                      SizedBox(
                        height: 15,
                        child: FittedBox(
                          child: Text(
                            b.label,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight:
                                  i == pick ? FontWeight.w700 : FontWeight.w500,
                              color: i == pick ? t.onBackground : t.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
          ),
        ],
      ),
    );
  }

  Widget _roads(LuxTheme t, List<Trip> trips) {
    final ways = _ways;
    return LuxCard(
      child: SizedBox(
        height: 240,
        child: ways.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Symbols.route_rounded, size: 40, color: t.primary),
                      const SizedBox(height: 10),
                      Text(
                        trips.isEmpty ? pt('roadsNone') : '…',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: t.textMuted, height: 1.35),
                      ),
                    ],
                  ),
                ),
              )
            : ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: WaysPainter(
                        ways,
                        t.primary.withValues(alpha: 0.85),
                        width: ways.length > 40 ? 1.6 : 2.4,
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _places(AppState st, LuxTheme t, Sums s, bool wait) {
    final top = s.countries.isEmpty ? 1.0 : s.countries.first.value;
    final towns = _allTowns ? s.cities : s.cities.take(8).toList();
    final townTop = s.cities.isEmpty ? 1.0 : s.cities.first.value;
    return LuxCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final c in s.countries)
            ShareRow(
              lead: JournalStats.flag(c.key),
              name: countryName(c.key),
              value: _km(st, c.value),
              part: c.value / top,
            ),
          if (s.countries.isNotEmpty && s.cities.isNotEmpty)
            Divider(height: 18, color: t.outline.withValues(alpha: 0.4)),
          for (final g in towns)
            ShareRow(
              lead: '',
              name: g.key.split('|').last,
              value: _km(st, g.value),
              part: g.value / townTop,
            ),
          if (s.cities.length > 8)
            TextButton(
              onPressed: () => setState(() => _allTowns = !_allTowns),
              child: Text(_allTowns
                  ? pt('lessTowns')
                  : pt('moreTowns', {'n': '${s.cities.length - 8}'})),
            ),
          if (wait)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                pt('placesWait'),
                style: TextStyle(fontSize: 12.5, color: t.textMuted),
              ),
            ),
        ],
      ),
    );
  }

  Widget _badges(List<Trip> all) {
    final list = JournalStats.badges(all)
      ..sort((a, b) => (b.done ? 1 : 0).compareTo(a.done ? 1 : 0));
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 0.72,
      children: [for (final b in list) BadgeTile(b)],
    );
  }

  Widget _fuel(AppState st, LuxTheme t, List<Trip> trips) {
    final car = trips
        .where((x) => x.mode == TravelMode.car)
        .fold(0.0, (a, x) => a + x.meters);
    final litres = car / 100000 * st.per100;
    return LuxCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      child: Row(
        children: [
          Icon(Symbols.local_gas_station_rounded, color: t.primary),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    '≈ ${litres.toStringAsFixed(litres < 10 ? 1 : 0)} ${pt('litre')}',
                    if (_price != null && litres > 0)
                      '${(litres * _price!).toStringAsFixed(litres * _price! < 20 ? 1 : 0)} €',
                  ].join(' · '),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: t.onBackground,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${fuelName(st.fuel)} · ${pt('per100', {
                        'n': st.per100.toStringAsFixed(1),
                      })}',
                  style: TextStyle(fontSize: 12.5, color: t.textMuted),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => st.setPer100(st.per100 - 0.5),
            icon: const Icon(Symbols.remove_rounded),
          ),
          IconButton(
            onPressed: () => st.setPer100(st.per100 + 0.5),
            icon: const Icon(Symbols.add_rounded),
          ),
        ],
      ),
    );
  }

  Widget _list(AppState st, LuxTheme t, List<Trip> trips) {
    if (trips.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          pt('tripsNoneSpan'),
          textAlign: TextAlign.center,
          style: TextStyle(color: t.textMuted),
        ),
      );
    }
    final rows = <Widget>[];
    var month = -1;
    final months = pt('months').split(' ');
    for (final r in trips.reversed.take(150)) {
      final m = r.start.year * 12 + r.start.month;
      if (m != month) {
        month = m;
        rows.add(Padding(
          padding: EdgeInsets.fromLTRB(16, rows.isEmpty ? 12 : 18, 16, 4),
          child: Text(
            '${months[r.start.month - 1]} ${r.start.year}',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: t.textMuted,
            ),
          ),
        ));
      }
      rows.add(InkWell(
        onTap: () => openTrip(context, r),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
          child: Row(
            children: [
              TripShape(r),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tripTitle(r),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: t.onBackground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        '${r.start.day} ${months[r.start.month - 1]}, '
                            '${two(r.start.hour)}:${two(r.start.minute)}',
                        st.formatDuration(r.seconds),
                        for (final c in r.countries.keys.take(3))
                          JournalStats.flag(c),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: t.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                st.formatDistance(r.meters),
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: t.onBackground,
                ),
              ),
            ],
          ),
        ),
      ));
    }
    return LuxCard(
      padding: const EdgeInsets.only(bottom: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        ),
      ),
    );
  }

  Widget _settings(AppState st, LuxTheme t) {
    return LuxCard(
      child: Material(
        type: MaterialType.transparency,
        child: Column(
        children: [
          SwitchListTile(
            value: Journal.I.on,
            onChanged: st.setJournal,
            title: Text(
              pt('recordTrips'),
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: t.onBackground,
              ),
            ),
            subtitle: Text(
              pt('recordTripsSub'),
              style: TextStyle(fontSize: 12.5, color: t.textMuted),
            ),
          ),
          if (Journal.I.trips.isNotEmpty)
            ListTile(
              leading: Icon(Symbols.delete_rounded, color: t.textMuted),
              title: Text(
                pt('clearTrips'),
                style: TextStyle(color: t.onBackground),
              ),
              onTap: () async {
                final yes = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    content: Text(pt('clearTripsAsk')),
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
                if (yes == true) await Journal.I.clear();
              },
            ),
        ],
        ),
      ),
    );
  }
}
