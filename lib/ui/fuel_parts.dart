/// Fuel prices in the search list and in the place card.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_state.dart';
import '../places/fuel.dart';
import '../places/live_places.dart';
import '../places/opening_hours.dart';
import '../places/place_text.dart';
import 'widgets.dart';

String fuelName(String key) => key == 'gazole' ? pt('diesel') : kFuels[key]!;

/// Choice of the fuel and of the order under the category chips.
class FuelBar extends StatelessWidget {
  const FuelBar({
    super.key,
    required this.state,
    required this.cheap,
    required this.onCheap,
  });

  final AppState state;
  final bool cheap;
  final ValueChanged<bool> onCheap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    Widget chip(String label, bool on, VoidCallback tap, {IconData? icon}) =>
        Padding(
          padding: const EdgeInsets.only(right: 7),
          child: Material(
            color: on ? t.primary.withValues(alpha: 0.16) : Colors.transparent,
            shape: StadiumBorder(
              side: BorderSide(color: on ? t.primary : t.outline),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: tap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 16, color: on ? t.primary : t.textMuted),
                      const SizedBox(width: 5),
                    ],
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                        color: on ? t.primary : t.onBackground,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
        children: [
          chip(
            pt('cheapest'),
            cheap,
            () => onCheap(!cheap),
            icon: Symbols.arrow_downward_rounded,
          ),
          Container(
            width: 1,
            margin: const EdgeInsets.fromLTRB(3, 6, 10, 6),
            color: t.outline,
          ),
          for (final k in kFuels.keys)
            chip(fuelName(k), k == state.fuel, () => state.setFuel(k)),
        ],
      ),
    );
  }
}

/// Every fuel of a station, the driver's own first.
class FuelCard extends StatelessWidget {
  const FuelCard({super.key, required this.station, required this.mine});
  final FuelStation station;
  final String mine;

  static String _when(DateTime at) {
    final now = DateTime.now();
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
    String two(int n) => n.toString().padLeft(2, '0');
    return switch (days) {
      <= 0 => '${pt('today')}, ${OpeningHours.clock(at)}',
      1 => pt('yesterday'),
      _ => '${two(at.day)}.${two(at.month)}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final keys = [
      if (station.prices.containsKey(mine) || station.missing.contains(mine))
        mine,
      for (final k in kFuels.keys)
        if (k != mine &&
            (station.prices.containsKey(k) || station.missing.contains(k)))
          k,
    ];
    return Column(
      children: [
        for (final k in keys)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    fuelName(k),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: k == mine ? FontWeight.w700 : FontWeight.w500,
                      color: t.onBackground,
                    ),
                  ),
                ),
                Text(
                  station.missing.contains(k)
                      ? ''
                      : _when(station.prices[k]!.at),
                  style: TextStyle(fontSize: 12.5, color: t.textMuted),
                ),
                const SizedBox(width: 12),
                Text(
                  station.missing.contains(k)
                      ? pt('outOfStock')
                      : FuelStation.text(station.prices[k]!.eur),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: station.missing.contains(k)
                        ? t.textMuted
                        : k == mine
                        ? t.primary
                        : t.onBackground,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        if (station.allDay)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Row(
              children: [
                Icon(Symbols.credit_card_rounded, size: 16, color: t.textMuted),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    pt('pumpAllDay'),
                    style: TextStyle(fontSize: 13, color: t.textMuted),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Free plugs of a charging station right now.
class PlugsCard extends StatelessWidget {
  const PlugsCard({super.key, required this.plugs});
  final List<Plugs> plugs;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Column(
      children: [
        for (final p in plugs)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                Icon(Symbols.ev_station_rounded, size: 22, color: t.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    [
                      if (p.name.isNotEmpty) p.name,
                      if (p.kw > 0) pt('power', {'n': '${p.kw.round()}'}),
                    ].join(', '),
                    style: TextStyle(fontSize: 14.5, color: t.onBackground),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  pt('plugsFree', {'n': '${p.free}', 'm': '${p.total}'}),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: p.free > 0
                        ? t.onBackground
                        : const Color(0xFFD93A32),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
