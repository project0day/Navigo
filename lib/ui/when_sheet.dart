/// How long the drive takes at every hour, to choose when to leave.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/lux_theme.dart';
import '../places/live_traffic.dart';
import '../places/place_text.dart';
import '../route/route_track.dart';
import 'page_parts.dart';
import 'widgets.dart';

typedef WhenAsk = Future<double?> Function(DateTime at);

Future<void> showWhenSheet(BuildContext context, List<List<double>> line) {
  final track = RouteTrack(line);
  return showLuxSheet(
    context: context,
    tag: 'when',
    builder: (_) => WhenView(ask: (at) => LiveTraffic.I.forecast(track, at)),
  );
}

/// The hours worth asking for: from now on, or a whole day.
List<DateTime> whenHours(DateTime now, {required bool tomorrow}) {
  if (tomorrow) {
    return [
      for (var h = 6; h < 22; h++) DateTime(now.year, now.month, now.day + 1, h),
    ];
  }
  return [
    now.add(const Duration(minutes: 1)),
    for (var i = 1; i < 12; i++)
      DateTime(now.year, now.month, now.day, now.hour + i),
  ];
}

class WhenView extends StatefulWidget {
  const WhenView({super.key, required this.ask});
  final WhenAsk ask;

  @override
  State<WhenView> createState() => _WhenViewState();
}

class _WhenViewState extends State<WhenView> {
  final DateTime _now = DateTime.now();
  final Map<DateTime, double> _took = {};
  bool _tomorrow = false, _busy = false;
  late List<DateTime> _hours;
  int _run = 0;
  DateTime? _pick;

  @override
  void initState() {
    super.initState();
    unawaited(_load(false));
  }

  @override
  void dispose() {
    _run++;
    super.dispose();
  }

  /// One after another: the service refuses many questions at once.
  Future<void> _load(bool tomorrow) async {
    final run = ++_run;
    _tomorrow = tomorrow;
    _pick = null;
    _hours = whenHours(_now, tomorrow: tomorrow);
    _busy = true;
    final open = <Future<void>>[];
    for (final h in _hours) {
      if (_took.containsKey(h)) continue;
      open.add(widget.ask(h).then((s) {
        if (s == null || !mounted) return;
        setState(() => _took[h] = s);
      }));
      await Future<void>.delayed(const Duration(milliseconds: 320));
      if (run != _run) return;
    }
    await Future.wait(open);
    if (mounted && run == _run) setState(() => _busy = false);
  }

  DateTime? get _best {
    DateTime? best;
    for (final h in _hours) {
      final s = _took[h];
      if (s != null && (best == null || s < _took[best]! - 30)) best = h;
    }
    return best;
  }

  static String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final st = context.read<AppState>();
    final best = _best, shown = _pick ?? (_busy ? null : best);
    final took = shown == null ? null : _took[shown];
    final worst = [for (final h in _hours) _took[h] ?? 0.0].fold(1.0, math.max);
    final none = !_busy && best == null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          pt('whenTitle'),
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: t.onBackground,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final (day, key) in const [(false, 'today'), (true, 'tomorrow')])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: LuxChoice(
                  label: pt(key),
                  active: _tomorrow == day,
                  onTap: () {
                    if (_tomorrow == day) return;
                    setState(() => unawaited(_load(day)));
                  },
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        SizedBox(
          height: 52,
          child: took == null
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    pt(none ? 'whenNone' : 'whenBusy'),
                    style: TextStyle(fontSize: 15, color: t.textMuted),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      st.formatDuration(took),
                      style: TextStyle(
                        fontSize: 24,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                        color: t.onBackground,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        pt('whenRun', {
                          'a': _hm(shown!),
                          'b': _hm(shown.add(Duration(seconds: took.round()))),
                        }),
                        if (shown == best) pt('whenBest'),
                      ].join(', '),
                      style: TextStyle(fontSize: 14, color: t.textMuted),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 168,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (i, h) in _hours.indexed)
                Expanded(child: _bar(t, h, i, worst, h == shown)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          pt('whenNote'),
          style: TextStyle(fontSize: 12.5, height: 1.3, color: t.textMuted),
        ),
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _bar(LuxTheme t, DateTime h, int i, double worst, bool on) {
    final s = _took[h];
    final now = !_tomorrow && i == 0;
    return Semantics(
      button: true,
      label: s == null ? _hm(h) : '${_hm(h)}, ${(s / 60).round()}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: s == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                setState(() => _pick = h);
              },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            FittedBox(
              child: Text(
                s == null ? '' : '${(s / 60).round()}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: on ? FontWeight.w800 : FontWeight.w500,
                  color: on ? t.onBackground : t.textMuted,
                ),
              ),
            ),
            const SizedBox(height: 4),
            AnimatedContainer(
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
              height: s == null ? 4 : math.max(6, 118 * s / worst),
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: s == null
                    ? t.outline
                    : t.primary.withValues(alpha: on ? 1.0 : 0.34),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(5)),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 16,
              child: FittedBox(
                child: Text(
                  now ? pt('whenHere') : '${h.hour}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: on ? FontWeight.w800 : FontWeight.w500,
                    color: on ? t.onBackground : t.textMuted,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
