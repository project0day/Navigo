import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/strings.dart';
import '../places/air.dart';
import '../map/map_extras.dart';
import '../places/fires.dart';
import '../places/place_text.dart';
import '../places/traffic.dart';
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
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Symbols.local_fire_department_rounded,
                        size: 16, color: Color(0xFFE8542F), fill: 1),
                    const SizedBox(width: 5),
                    Flexible(child: Text(pt('fireDay'), style: small)),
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

Future<void> showRoadEvent(BuildContext context, RoadEvent e) => showLuxSheet(
      context: context,
      tag: 'road',
      builder: (context) {
        final t = luxThemeOf(context);
        final (icon, tint) = MapExtras.eventLook(e.kind);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 30, color: tint, fill: 1),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    [pt('ev_${e.kind.name}'), if (e.road.isNotEmpty) e.road]
                        .join(' · '),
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
            if (e.text.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(e.text,
                  style: TextStyle(
                      fontSize: 15, height: 1.4, color: t.onBackground)),
            ],
            if (e.until case final u?) ...[
              const SizedBox(height: 10),
              Text(pt('evUntil', {'t': '${dayMonth(u)}, ${hm(u)}'}),
                  style: TextStyle(fontSize: 14, color: t.textMuted)),
            ],
            const SizedBox(height: 14),
            Text(pt('evSource'),
                style: TextStyle(fontSize: 13, color: t.textMuted)),
          ],
        );
      },
    );
