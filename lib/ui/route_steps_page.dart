/// A road route as a list of turns.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../route/maneuver_text.dart';
import '../route/route_service.dart';
import 'page_parts.dart';
import 'route_panel.dart';
import 'widgets.dart';

class RouteStepsPage extends StatelessWidget {
  const RouteStepsPage({super.key, required this.route});
  final LuxRoute route;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final st = context.read<AppState>();
    final steps = route.steps;
    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: ListView.builder(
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
            return Padding(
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
            );
          },
        ),
      ),
    );
  }
}
