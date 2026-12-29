/// A stop on the way: what to look for, then the places with their detour.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../places/along.dart';
import '../places/fuel.dart';
import '../places/place_text.dart';
import 'fuel_parts.dart';
import 'kind_art.dart';
import 'widgets.dart';

typedef FindAlong = Future<List<RoadStop>?> Function(String kind, String fuel);

Future<RoadStop?> showAlongSheet(
  BuildContext context, {
  required FindAlong find,
  required double from,
  List<LuxPlace> stops = const [],
  ValueChanged<LuxPlace>? onDrop,
  String? kind,
}) =>
    showLuxSheet<RoadStop>(
      context: context,
      tag: 'along',
      builder: (_) =>
          AlongSheet(find: find, from: from, stops: stops, onDrop: onDrop, kind: kind),
    );

class AlongSheet extends StatefulWidget {
  const AlongSheet({
    super.key,
    required this.find,
    required this.from,
    this.stops = const [],
    this.onDrop,
    this.kind,
  });
  final FindAlong find;

  /// Asked for at once, as when it was typed.
  final String? kind;

  /// Metres of the route already behind.
  final double from;
  final List<LuxPlace> stops;
  final ValueChanged<LuxPlace>? onDrop;

  @override
  State<AlongSheet> createState() => _AlongSheetState();
}

class _AlongSheetState extends State<AlongSheet> {
  String? _kind;
  bool _busy = false;
  List<RoadStop>? _found;
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    if (widget.kind case final k?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _look(k);
      });
    }
  }

  Future<void> _look(String kind) async {
    final turn = ++_turn;
    final fuel = context.read<AppState>().fuel;
    setState(() {
      _kind = kind;
      _busy = true;
      _found = null;
    });
    List<RoadStop>? got;
    try {
      got = await widget.find(kind, fuel);
    } catch (_) {}
    if (!mounted || turn != _turn) return;
    setState(() {
      _busy = false;
      _found = got;
    });
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = luxThemeOf(context);
    final found = _found;
    final cheapest = found
        ?.map((f) => f.price)
        .whereType<double>()
        .fold<double?>(null, (a, b) => a == null || b < a ? b : a);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LuxSheetHeader(
            icon: Symbols.add_location_alt_rounded, title: pt('stopBy')),
        if (_kind == null && widget.stops.isNotEmpty) ...[
          for (final p in widget.stops)
            _Line(
              icon: Symbols.flag_rounded,
              title: p.name,
              sub: pt('stopSet'),
              trailing: IconButton(
                tooltip: pt('stopDrop'),
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onDrop?.call(p);
                },
                icon: Icon(Symbols.close_rounded, color: t.textMuted),
              ),
            ),
          const SizedBox(height: 8),
        ],
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.02,
          children: [
            for (final k in kAlong)
              Material(
                color: k == _kind
                    ? t.primary.withValues(alpha: 0.16)
                    : t.surfaceAlt,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _look(k),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      KindIcon(k, size: 36),
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          pt(k),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: t.onBackground,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (_kind == 'fuel' || _kind == 'charging') ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final k in kFuels.keys)
                  Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: ChoiceChip(
                      label: Text(fuelName(k)),
                      selected: _kind == 'fuel' && k == st.fuel,
                      showCheckmark: false,
                      onSelected: (_) {
                        st.setFuel(k);
                        _look('fuel');
                      },
                    ),
                  ),
                ChoiceChip(
                  avatar: Icon(Symbols.ev_station_rounded,
                      size: 18, color: t.primary),
                  label: Text(pt('evFuel')),
                  selected: _kind == 'charging',
                  showCheckmark: false,
                  onSelected: (_) => _look('charging'),
                ),
              ],
            ),
          ),
        ],
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _kind == null
              ? const SizedBox(width: double.infinity, height: 12)
              : _busy
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 34),
                      child: Center(
                        child: SizedBox(
                          width: 26,
                          height: 26,
                          child: CircularProgressIndicator(strokeWidth: 2.6),
                        ),
                      ),
                    )
                  : found == null || found.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 28),
                          child: Text(
                            found == null ? S.of('checkNet') : pt('stopNone'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: t.textMuted),
                          ),
                        )
                      : Column(
                          children: [
                            const SizedBox(height: 8),
                            for (final f in found.take(10))
                              _Line(
                                art: _kind!,
                                title: f.place.name,
                                sub: [
                                  pt('stopIn', {
                                    'd': st.formatDistance(f.s - widget.from),
                                  }),
                                  if (f.place.subtitle.isNotEmpty)
                                    f.place.subtitle,
                                ].join(' · '),
                                onTap: () => Navigator.of(context).pop(f),
                                trailing: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (f.price != null)
                                      Text(
                                        FuelStation.text(f.price!),
                                        style: TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w800,
                                          color: f.price == cheapest
                                              ? t.primary
                                              : t.onBackground,
                                        ),
                                      ),
                                    if (f.extra != null)
                                      Text(
                                        f.extra! < 45
                                            ? pt('stopFree')
                                            : '+${st.formatDuration(f.extra!)}',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: f.price == null || f.extra! < 45
                                              ? t.primary
                                              : t.textMuted,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 8),
                          ],
                        ),
        ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    this.icon,
    this.art,
    required this.title,
    required this.sub,
    required this.trailing,
    this.onTap,
  });
  final IconData? icon;

  /// Kind of place whose picture stands in for an icon.
  final String? art;
  final String title, sub;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
        child: Row(
          children: [
            if (art case final k?)
              KindIcon(k, size: 32)
            else
              Icon(icon, size: 24, color: t.primary),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: t.onBackground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: t.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            trailing,
          ],
        ),
      ),
    );
  }
}
