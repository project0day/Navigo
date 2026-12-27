part of 'home_screen.dart';

/// Full-screen boot card shown until the very first style load. Makes the
/// loading state explicit — no silent solid background, ever.
class _MapBoot extends StatefulWidget {
  const _MapBoot({required this.theme});
  final LuxTheme theme;

  @override
  State<_MapBoot> createState() => _MapBootState();
}

class _MapBootState extends State<_MapBoot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    return Container(
      color: t.background,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ScaleTransition(
              scale: Tween(begin: 0.94, end: 1.08).animate(
                CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
              ),
              child: Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  color: t.primary.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(Symbols.near_me_rounded, size: 40, color: t.primary),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              S.of('appName'),
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: t.onBackground,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              S.of('mapLoading'),
              style: TextStyle(fontSize: 14.5, color: t.textMuted),
            ),
            const SizedBox(height: 26),
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                strokeWidth: 2.6,
                color: t.primary,
              ),
            ),
            const SizedBox(height: 34),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                S.of('mapLoadingSub'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: t.textMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small glass status chip.
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.icon, required this.label});
  final Widget icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: t.surface.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.outline.withValues(alpha: 0.7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          const SizedBox(width: 7),
          Text(label, style: const TextStyle(fontSize: 12.5)),
        ],
      ),
    );
  }
}

class _ScaleBar extends StatefulWidget {
  const _ScaleBar({required this.engine});
  final MapEngine engine;

  @override
  State<_ScaleBar> createState() => _ScaleBarState();
}

class _ScaleBarState extends State<_ScaleBar> {
  Timer? _t;
  double _zoom = 12;
  double _lat = 48.8566;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 800), (_) {
      final pos = widget.engine.cameraPosition;
      if (pos == null || !mounted) return;
      if ((pos.zoom - _zoom).abs() < 0.01 &&
          (pos.target.latitude - _lat).abs() < 0.0005) {
        return;
      }
      setState(() {
        _zoom = pos.zoom;
        _lat = pos.target.latitude;
      });
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  (String, String) _niceDistance(double meters) {
    const steps = [
      (2.0, '2', 'm'),
      (5.0, '5', 'm'),
      (10.0, '10', 'm'),
      (20.0, '20', 'm'),
      (50.0, '50', 'm'),
      (100.0, '100', 'm'),
      (200.0, '200', 'm'),
      (500.0, '500', 'm'),
      (1000.0, '1', 'km'),
      (2000.0, '2', 'km'),
      (5000.0, '5', 'km'),
      (10000.0, '10', 'km'),
      (20000.0, '20', 'km'),
      (50000.0, '50', 'km'),
      (100000.0, '100', 'km'),
      (200000.0, '200', 'km'),
      (500000.0, '500', 'km'),
    ];
    for (final s in steps) {
      if (meters <= s.$1) return (s.$2, s.$3);
    }
    return ('1000', 'km');
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    // Web-Mercator ground resolution for 512 px tiles.
    final mpp =
        40075016.686 *
        math.cos(_lat * math.pi / 180) /
        (512 * math.pow(2, _zoom));
    final (value, unit) = _niceDistance(90 * mpp);
    return Tooltip(
      message: S.of('scaleBadge'),
      child: LiquidGlass(
        child: SizedBox(
        width: 48,
        height: 48,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: value.length > 3 ? 11.5 : 12.5,
                height: 1.05,
                fontWeight: FontWeight.w800,
                color: t.onBackground,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              S.of(unit),
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.3,
                color: t.textMuted,
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

/// v5.8: the LONG-PRESS map menu — four quick power actions over the
/// pressed point.
class _MapLongPressMenu extends StatelessWidget {
  const _MapLongPressMenu({
    required this.place,
    this.from,
    required this.onRouteHere,
    required this.onRouteFrom,
    required this.onFavorite,
    required this.onShare,
    required this.onMeasure,
  });

  final LuxPlace place;
  final LuxPlace? from;
  final VoidCallback onRouteHere;
  final VoidCallback onRouteFrom;
  final VoidCallback onFavorite;
  final VoidCallback onShare;
  final VoidCallback onMeasure;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    Widget action(IconData icon, String label, VoidCallback onTap,
        {Color? tint}) {
      final fg = tint ?? t.primary;
      return Expanded(
        child: Material(
          color: t.surfaceAlt,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: SizedBox(
              height: 64,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 23, color: fg, fill: 1),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: t.onBackground,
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

    final coords =
        '${place.lat.toStringAsFixed(5)}, ${place.lon.toStringAsFixed(5)}';
    final sub = place.subtitle.isNotEmpty && place.subtitle != coords
        ? place.subtitle
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFFE5484D).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Symbols.location_on_rounded,
                  size: 26, color: Color(0xFFE5484D), fill: 1),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    place.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                  if (sub != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        sub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: t.textMuted),
                      ),
                    ),
                  const SizedBox(height: 4),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: coords));
                      HapticFeedback.selectionClick();
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Symbols.my_location_rounded,
                            size: 14, color: t.textMuted),
                        const SizedBox(width: 5),
                        Text(
                          coords,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: t.textMuted,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(Symbols.content_copy_rounded,
                            size: 13, color: t.textMuted),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        GoButtons(
          place: place,
          from: from,
          onTo: onRouteHere,
          onFrom: onRouteFrom,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            action(Symbols.bookmark_rounded, S.of('savePlace'), onFavorite,
                tint: const Color(0xFFF2A93B)),
            const SizedBox(width: 8),
            action(Symbols.ios_share_rounded, S.of('share'), onShare),
            const SizedBox(width: 8),
            action(Symbols.straighten_rounded, pt('ruler'), onMeasure),
          ],
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}

class _SearchPill extends StatelessWidget {
  const _SearchPill({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return LiquidGlass(
      radius: 26,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(26),
          child: SizedBox(
            height: 52,
            child: Row(
              children: [
                const SizedBox(width: 16),
                Icon(Symbols.search_rounded, size: 23, color: t.onBackground),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    S.of('searchHint'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: t.onBackground.withValues(alpha: 0.62),
                      fontSize: 15.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeCapsule extends StatelessWidget {
  const _ModeCapsule({required this.mode, required this.onPick});
  final TravelMode mode;
  final ValueChanged<TravelMode> onPick;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    Widget chip(TravelMode m, IconData icon, String tip) {
      final active = m == mode;
      return Tooltip(
        message: tip,
        child: GestureDetector(
          onTap: () => onPick(m),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: active ? t.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(23),
            ),
            child: Icon(
              icon,
              size: 22,
              fill: active ? 1 : 0,
              color: active ? t.onPrimary : t.onBackground,
            ),
          ),
        ),
      );
    }

    return LiquidGlass(
      radius: 28,
      child: Padding(
      padding: const EdgeInsets.all(5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          chip(TravelMode.car, Symbols.directions_car_rounded, S.of('car')),
          const SizedBox(height: 4),
          chip(TravelMode.bike, Symbols.directions_bike_rounded, S.of('bike')),
          const SizedBox(height: 4),
          chip(TravelMode.foot, Symbols.directions_walk_rounded, S.of('foot')),
          const SizedBox(height: 4),
          chip(
            TravelMode.transit,
            Symbols.directions_transit_rounded,
            S.of('transit'),
          ),
        ],
      ),
    ),
    );
  }
}

class _BottomPanel extends StatelessWidget {
  const _BottomPanel({
    super.key,
    required this.state,
    required this.onStart,
    required this.onStop,
    required this.onRouteTo,
    required this.onModeChanged,
    required this.onClose,
    this.canStart = true,
    this.onPickAlt,
    // v5.7: public transport.
    this.onTransitStart,
    this.onTransitPick,
    this.onRideLeg,
    // v5.7: route overview while navigating.
    this.onOverview,
    this.overviewActive = false,
    this.onToggleSound,
    required this.onEdit,
    required this.onSteps,
    required this.onParking,
    this.onWhenGo,
    required this.onWhen,
    required this.onSort,
  });

  final VoidCallback onEdit, onSteps, onParking;
  final VoidCallback? onWhenGo;
  final ValueChanged<TransitWhen> onWhen;
  final ValueChanged<TransitSort> onSort;
  final VoidCallback? onToggleSound;

  final AppState state;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final ValueChanged<LuxPlace> onRouteTo;
  final ValueChanged<TravelMode> onModeChanged;
  final VoidCallback onClose;

  /// v5.3: whether the route starts at the device (turn-by-turn possible).
  final bool canStart;

  /// v5.5: switch to another route variant.
  final ValueChanged<int>? onPickAlt;

  /// v5.7: transit callbacks.
  final VoidCallback? onTransitStart;
  final ValueChanged<int>? onTransitPick;
  final ValueChanged<int>? onRideLeg;

  /// v5.7: route overview toggle (car + transit HUD).
  final VoidCallback? onOverview;
  final bool overviewActive;

  @override
  Widget build(BuildContext context) {
    switch (state.navPhase) {
      case NavPhase.routing:
        return GlassCard(
          child: Row(
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
              const SizedBox(width: 14),
              Text(S.of('calculating')),
            ],
          ),
        );
      case NavPhase.preview:
        if (state.isTransit) {
          return TransitPreviewCard(
            state: state,
            onStart: onTransitStart ?? onStart,
            onClose: onClose,
            onPick: onTransitPick ?? (_) {},
            onModeChanged: onModeChanged,
            canStart: canStart,
            onEdit: onEdit,
            onWhen: onWhen,
            onSort: onSort,
          );
        }
        return RoutePreviewCard(
          state: state,
          canStart: canStart,
          onStart: onStart,
          onEdit: onEdit,
          onSteps: onSteps,
          onParking: onParking,
          onWhenGo: onWhenGo,
          onClose: onClose,
          onModeChanged: onModeChanged,
          onPickAlt: onPickAlt,
        );
      case NavPhase.navigating || NavPhase.rerouting:
        // v5.7: the TRANSIT HUD while riding the itinerary.
        if (state.isTransit) {
          return RideHud(
            state: state,
            onStop: onStop,
            onOverview: onOverview ?? () {},
            onToggleSound: onToggleSound ?? () {},
            onLeg: onRideLeg ?? (_) {},
            overviewActive: overviewActive,
          );
        }
        return NavHud(
          state: state,
          onStop: onStop,
          onOverview: onOverview ?? () {},
          onToggleSound: onToggleSound ?? () {},
          overviewActive: overviewActive,
        );
      case NavPhase.arrived:
        // v5.8: the premium arrival summary — time / distance / average
        // speed + Save / Share / Done.
        return ArrivalSummaryCard(
          state: state,
          onClose: onClose,
          onSave: state.destination == null
              ? null
              : () => editPlace(context, state.destination!),
          onShare: state.destination == null
              ? null
              : () => NavNotifications.shareText(
                  S.of('arrived'),
                  '${S.of('arrived')}: ${state.destination!.name}\n'
                  'https://www.openstreetmap.org/?mlat=${state.destination!.lat}&mlon=${state.destination!.lon}#map=17/${state.destination!.lat}/${state.destination!.lon}',
                ),
        );
      case NavPhase.idle:
        if (state.routeError != null) {
          return GlassCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
              children: [
                Icon(
                  Symbols.error_outline_rounded,
                  color: Colors.redAccent.shade200,
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(state.routeError!)),
                IconButton(onPressed: onClose, icon: const Icon(Symbols.close_rounded)),
              ],
            ),
                if (state.destination != null) ...[
                  const SizedBox(height: 8),
                  ModeRow(mode: state.mode, onPick: onModeChanged),
                ],
              ],
            ),
          );
        }
        return const SizedBox.shrink();
    }
  }
}
