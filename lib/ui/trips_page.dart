/// My trips: kilometres, time and fuel of a month.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/lux_theme.dart';
import '../core/trip_log.dart';
import '../places/fuel.dart';
import '../places/place_text.dart';
import 'fuel_parts.dart';
import 'page_parts.dart';
import 'widgets.dart';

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
  int _pick = 5;
  late double? _price = widget.price;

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

  static const _icons = {
    TravelMode.car: Symbols.directions_car_rounded,
    TravelMode.bike: Symbols.directions_bike_rounded,
    TravelMode.foot: Symbols.directions_walk_rounded,
    TravelMode.transit: Symbols.directions_bus_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = luxThemeOf(context);
    final months = TripMonth.last(st.tripLog, DateTime.now());
    final m = months[_pick];
    final top = months.map((x) => x.meters()).fold(1.0, math.max);
    final litres = m.meters(TravelMode.car) / 100000 * st.per100;
    String name(TripMonth x) => pt('months').split(' ')[x.month - 1];
    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
              16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            LuxPageHeader(title: pt('myTrips'), subtitle: pt('myTripsSub')),
            LuxCard(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
              child: SizedBox(
                height: 128,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final (i, x) in months.indexed)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: i == _pick,
                          label: '${name(x)}: ${st.formatDistance(x.meters())}',
                          excludeSemantics: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(() => _pick = i),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (i == _pick)
                                  FittedBox(
                                    child: Text(
                                      st.formatDistance(x.meters()),
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: t.onBackground,
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: 4),
                                Container(
                                  width: 22,
                                  height: math.max(3, x.meters() / top * 78),
                                  decoration: BoxDecoration(
                                    color: t.primary.withValues(
                                        alpha: i == _pick ? 1 : 0.35),
                                    borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(4)),
                                  ),
                                ),
                                const SizedBox(height: 7),
                                Text(
                                  name(x),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: i == _pick
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: i == _pick
                                        ? t.onBackground
                                        : t.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _tile(t, pt('tripDist'), st.formatDistance(m.meters())),
                const SizedBox(width: 10),
                _tile(t, pt('tripTime'), st.formatDuration(m.seconds())),
                const SizedBox(width: 10),
                _tile(t, pt('tripCount'), '${m.trips.length}'),
              ],
            ),
            const SizedBox(height: 12),
            LuxCard(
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
            ),
            const SizedBox(height: 22),
            if (m.trips.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  pt('tripsNone'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: t.textMuted),
                ),
              )
            else
              LuxCard(
                child: Column(
                  children: [
                    for (final r in m.trips.reversed.take(60))
                      ListTile(
                        leading: Icon(_icons[r.mode], color: t.primary),
                        title: Text(
                          r.to.isEmpty ? pt('tripOne') : r.to,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: t.onBackground,
                          ),
                        ),
                        subtitle: Text(
                          '${_two(r.at.day)}.${_two(r.at.month)} '
                          '${_two(r.at.hour)}:${_two(r.at.minute)} · '
                          '${st.formatDuration(r.seconds)}',
                          style: TextStyle(fontSize: 12.5, color: t.textMuted),
                        ),
                        trailing: Text(
                          st.formatDistance(r.meters),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: t.onBackground,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _two(int n) => '$n'.padLeft(2, '0');

  Widget _tile(LuxTheme t, String label, String value) => Expanded(
        child: LuxCard(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: t.textMuted)),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: t.onBackground,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}
