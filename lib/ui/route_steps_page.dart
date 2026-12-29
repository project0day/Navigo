/// A road route as a list of turns.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../places/place_text.dart';
import '../places/street_photos.dart';
import '../route/maneuver_text.dart';
import '../route/route_service.dart';
import '../route/route_track.dart';
import '../route/turn_photos.dart';
import 'place_parts.dart';
import 'motion.dart';
import 'page_parts.dart';
import 'route_panel.dart';
import 'street_view.dart';
import 'widgets.dart';

class RouteStepsPage extends StatefulWidget {
  const RouteStepsPage({super.key, required this.route});
  final LuxRoute route;

  @override
  State<RouteStepsPage> createState() => _RouteStepsPageState();
}

class _RouteStepsPageState extends State<RouteStepsPage> {
  LuxRoute get route => widget.route;
  late final RouteTrack _track = RouteTrack(route.line);
  int _busy = -1;
  final _wave = Wave();

  @override
  void initState() {
    super.initState();
    if (context.read<AppState>().onlineInfoOn) {
      unawaited(TurnPhotos.I.prepare(route));
    }
  }

  /// Opens the street a little before the turn, looking the way one drives.
  Future<void> _look(int i) async {
    if (_busy >= 0) return;
    final s = route.steps[i];
    final m = _track.match(s.lat, s.lon, maxOffset: 60);
    final at = math.max(0.0, (m?.s ?? 0) - 22);
    final p = m == null ? [s.lat, s.lon] : _track.pointAt(at);
    setState(() => _busy = i);
    final it = await StreetPhotos.I
        .nearest(p[0], p[1])
        .timeout(const Duration(seconds: 12), onTimeout: () => null)
        .catchError((_) => null);
    if (!mounted) return;
    setState(() => _busy = -1);
    if (it == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(S.of('noStreet'))));
      return;
    }
    await openStreetView(
      context,
      collection: it.collection,
      id: it.id,
      host: it.host,
      heading: m == null ? null : _track.bearingAt(at, back: 8, ahead: 14),
      targetLat: s.lat,
      targetLon: s.lon,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final st = context.read<AppState>();
    final steps = route.steps;
    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: TurnPhotos.I,
          builder: (context, _) => ListView.builder(
          padding: EdgeInsets.fromLTRB(
              16, 12, 16, 32 + MediaQuery.paddingOf(context).bottom),
          itemCount: steps.length + 1,
          itemBuilder: (_, i) {
            if (i == 0) {
              return LuxPageHeader(
                title: S.of('trSteps'),
                subtitle: '${st.routeOrigin?.name ?? S.of('myLocation')} → '
                    '${st.destination?.name ?? ''}\n'
                    '${st.formatDuration(route.seconds)} · '
                    '${st.formatDistance(route.meters)}',
              );
            }
            final s = steps[i - 1];
            final road = s.road;
            return _wave(i - 1, Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LuxCard(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Row(
                  children: [
                    Icon(maneuverIcon(s.key), size: 28, color: t.primary),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            maneuverTitle(s.key),
                            style: TextStyle(
                              fontSize: 16,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                              color: t.onBackground,
                            ),
                          ),
                          if (road.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                road,
                                style: TextStyle(
                                    fontSize: 14, color: t.textMuted),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (TurnPhotos.I.of(s) case final u? when st.onlineInfoOn)
                      SizedBox(
                        width: 86,
                        height: 62,
                        child: PhotoTile(
                          key: ValueKey(u),
                          url: u,
                          radius: 12,
                          onTap: () => _look(i - 1),
                        ),
                      )
                    else if (st.onlineInfoOn && !s.key.startsWith('depart'))
                      IconButton(
                        tooltip: pt('turnView'),
                        onPressed: () => _look(i - 1),
                        icon: _busy == i - 1
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2.2),
                              )
                            : Icon(Symbols.streetview_rounded,
                                size: 24, color: t.primary),
                      ),
                    if (s.meters >= 10) ...[
                      const SizedBox(width: 10),
                      Text(
                        st.formatDistance(s.meters),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: t.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ));
          },
        ),
        ),
      ),
    );
  }
}
