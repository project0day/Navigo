/// "Here" and "From here": the two ways to use a place in a route.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../places/place_text.dart';
import '../route/travel_times.dart';
import 'widgets.dart';

class GoButtons extends StatefulWidget {
  const GoButtons({
    super.key,
    required this.place,
    required this.onTo,
    required this.onFrom,
    this.from,
    this.onTime,
  });

  /// Seconds from the device, once known.
  final ValueChanged<double>? onTime;

  final LuxPlace place;
  final VoidCallback onTo, onFrom;

  /// A start chosen before; without it the way begins at the device.
  final LuxPlace? from;

  @override
  State<GoButtons> createState() => _GoButtonsState();
}

class _GoButtonsState extends State<GoButtons> {
  Timer? _wait;
  double? _time;

  @override
  void initState() {
    super.initState();
    if (widget.from != null) return;
    final st = context.read<AppState>();
    final here = st.lastGps;
    if (here == null) return;
    // A card that is closed at once costs no request.
    _wait = Timer(const Duration(milliseconds: 500), () async {
      final s = await TravelTimes.to(widget.place, here, st.mode);
      if (s == null || !mounted) return;
      setState(() => _time = s);
      widget.onTime?.call(s);
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final st = context.read<AppState>();
    final from = widget.from;
    final note = from != null
        ? pt('startAt', {'p': from.name})
        : _time == null
        ? pt('fromMe')
        : '${pt('fromMe')} · ${st.formatDuration(_time!)}';
    return Row(
      children: [
        Expanded(
          child: _button(
            icon: Symbols.directions_rounded,
            label: pt('goHere'),
            note: note,
            back: t.primary,
            fore: t.onPrimary,
            onTap: widget.onTo,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _button(
            icon: Symbols.trip_origin_rounded,
            label: pt('goFrom'),
            note: pt('chooseTo'),
            back: t.primary.withValues(alpha: 0.12),
            fore: t.primary,
            onTap: widget.onFrom,
          ),
        ),
      ],
    );
  }

  Widget _button({
    required IconData icon,
    required String label,
    required String note,
    required Color back,
    required Color fore,
    required VoidCallback onTap,
  }) => Material(
    color: back,
    borderRadius: BorderRadius.circular(18),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 58,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 24, color: fore, fill: 1),
              const SizedBox(width: 9),
              Flexible(
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          color: fore,
                        ),
                      ),
                      Text(
                        note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          color: fore.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Shown on the map while a start is chosen and the end is not.
class FromChip extends StatelessWidget {
  const FromChip({
    super.key,
    required this.from,
    required this.onSearch,
    required this.onClear,
  });
  final LuxPlace from;
  final VoidCallback onSearch, onClear;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Material(
      color: t.surface,
      elevation: 5,
      shadowColor: Colors.black45,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onSearch,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
          child: Row(
            children: [
              Icon(Symbols.trip_origin_rounded, size: 22, color: t.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pt('startAt', {'p': from.name}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: t.onBackground,
                      ),
                    ),
                    Text(
                      pt('pickEnd'),
                      maxLines: 2,
                      style: TextStyle(fontSize: 13, color: t.textMuted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: onClear,
                icon: Icon(Symbols.close_rounded, size: 22, color: t.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
