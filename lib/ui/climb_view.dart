/// Hills of a route by bike or on foot.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_state.dart';
import '../places/place_text.dart';
import '../route/elevation.dart';
import 'widgets.dart';

class ClimbView extends StatefulWidget {
  const ClimbView({super.key, required this.state, required this.line});
  final AppState state;
  final List<List<double>> line;

  @override
  State<ClimbView> createState() => _ClimbViewState();
}

class _ClimbViewState extends State<ClimbView> {
  late Future<Climb?> _climb = Elevation.I.of(widget.line);
  double? _at;

  @override
  void didUpdateWidget(ClimbView old) {
    super.didUpdateWidget(old);
    if (!identical(old.line, widget.line)) {
      _climb = Elevation.I.of(widget.line);
      _at = null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Climb?>(
        future: _climb,
        builder: (context, snap) {
          final c = snap.data;
          return AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: c == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: _chart(context, c),
                  ),
          );
        },
      );

  Widget _chart(BuildContext context, Climb c) {
    final t = luxThemeOf(context);
    final st = widget.state;
    final at = _at == null ? null : c.at(_at!);
    final ink = TextStyle(
        fontSize: 13, fontWeight: FontWeight.w700, color: t.onBackground);
    final up = climbText(st, c.up), down = climbText(st, c.down);
    return Semantics(
      label: '${pt('climbUp')} $up, ${pt('climbDown')} $down',
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
        decoration: BoxDecoration(
          color: t.surfaceAlt,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Icon(Symbols.north_east_rounded, size: 17, color: t.primary),
                const SizedBox(width: 3),
                Text(up, style: ink),
                const SizedBox(width: 12),
                Icon(Symbols.south_east_rounded, size: 17, color: t.textMuted),
                const SizedBox(width: 3),
                Text(down, style: ink),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    at == null
                        ? (c.up < 15 ? pt('climbFlat') : '')
                        : '${climbText(st, at.$2)} · '
                            '${st.formatDistance(at.$1)}',
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: t.textMuted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            LayoutBuilder(builder: (context, box) {
              void pick(Offset p) => setState(() => _at =
                  (p.dx / box.maxWidth).clamp(0.0, 1.0) * c.points.last.$1);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => pick(d.localPosition),
                onHorizontalDragUpdate: (d) => pick(d.localPosition),
                onHorizontalDragEnd: (_) => setState(() => _at = null),
                child: CustomPaint(
                  size: Size(box.maxWidth, 46),
                  painter: _ClimbPainter(
                    c, at,
                    line: t.primary,
                    ring: t.surfaceAlt,
                    base: t.textMuted.withValues(alpha: 0.35),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

String climbText(AppState st, double m) => st.metric
    ? st.formatDistance(math.min(m, 999)).replaceFirst(
        RegExp(r'^\d+'), '${m.round()}')
    : '${(m * 3.28084).round()} ft';

class _ClimbPainter extends CustomPainter {
  _ClimbPainter(this.c, this.at,
      {required this.line, required this.ring, required this.base});
  final Climb c;
  final (double, double)? at;
  final Color line, ring, base;

  @override
  void paint(Canvas canvas, Size size) {
    final low = c.low;
    // A flat road has to look flat.
    final span = math.max(40.0, c.high - low);
    Offset at2((double, double) p) => Offset(
          p.$1 / c.points.last.$1 * size.width,
          size.height - 3 - (p.$2 - low) / span * (size.height - 9),
        );
    final path = Path();
    for (final (i, p) in c.points.indexed) {
      final o = at2(p);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas
      ..drawPath(fill, Paint()..color = line.withValues(alpha: 0.14))
      ..drawLine(Offset(0, size.height), Offset(size.width, size.height),
          Paint()..color = base)
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = line,
      );
    if (at case final p?) {
      final o = at2(p);
      canvas
        ..drawLine(Offset(o.dx, 0), Offset(o.dx, size.height),
            Paint()..color = base)
        ..drawCircle(o, 6, Paint()..color = ring)
        ..drawCircle(o, 4, Paint()..color = line);
    }
  }

  @override
  bool shouldRepaint(_ClimbPainter old) =>
      old.c != c || old.at != at || old.line != line;
}
