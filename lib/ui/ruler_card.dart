/// Distance along the points set on the map.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/geo_math.dart';
import '../places/place_text.dart';
import 'widgets.dart';

double rulerLength(List<List<double>> points) {
  var d = 0.0;
  for (var i = 1; i < points.length; i++) {
    d += distanceM(points[i - 1][0], points[i - 1][1], points[i][0], points[i][1]);
  }
  return d;
}

class RulerCard extends StatelessWidget {
  const RulerCard(
      {super.key,
      required this.points,
      required this.onUndo,
      required this.onClose});
  final List<List<double>> points;
  final VoidCallback onUndo, onClose;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final st = context.read<AppState>();
    return GlassCard(
      child: Row(
        children: [
          Icon(Symbols.straighten_rounded, size: 26, color: t.primary),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  st.formatDistance(rulerLength(points)),
                  style: TextStyle(
                    fontSize: 22,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: t.onBackground,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  pt('rulerHint'),
                  style: TextStyle(fontSize: 13, color: t.textMuted),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: points.length > 1 ? onUndo : null,
            icon: Icon(Symbols.undo_rounded,
                color: points.length > 1 ? t.onBackground : t.outline),
          ),
          IconButton(
            onPressed: onClose,
            icon: Icon(Symbols.close_rounded, color: t.onBackground),
          ),
        ],
      ),
    );
  }
}
