library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../map/map_catalog.dart';
import '../places/live_traffic.dart';
import '../places/place_text.dart';
import 'sky_parts.dart';
import 'widgets.dart';

/// What was asked for besides the switches.
enum LayerPick { sky, earth }

Future<LayerPick?> showLayersSheet(BuildContext context,
        {required double lat, required double lon}) =>
    showLuxSheet<LayerPick>(
      context: context,
      scrollable: true,
      tag: 'layers',
      builder: (_) => LayersSheet(lat: lat, lon: lon),
    );

class LayersSheet extends StatelessWidget {
  const LayersSheet({super.key, required this.lat, required this.lon});
  final double lat, lon;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final state = context.watch<AppState>();
    Widget head(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(2, 20, 2, 10),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: t.onBackground,
            ),
          ),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                pt('mapAbove'),
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  color: t.onBackground,
                ),
              ),
            ),
            IconButton(
              tooltip: S.of('close'),
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Symbols.close_rounded),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _SkyCard(
                title: pt('skyTitle'),
                picture: MoonView(at: DateTime.now(), size: 62, south: lat < 0),
                onTap: () => Navigator.of(context).pop(LayerPick.sky),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _SkyCard(
                title: pt('earthTitle'),
                picture: const _SmallEarth(),
                onTap: () => Navigator.of(context).pop(LayerPick.earth),
              ),
            ),
          ],
        ),
        head(pt('mapKind')),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, look) in kMapStyleCatalog.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: _StyleCard(
                  title: look.title(),
                  active: state.mapStyle == look.style,
                  onTap: () => state.setMapStyle(look.style),
                  child: look.style == MapStyle.satellite
                      ? Image.asset('assets/sky/air.jpg', fit: BoxFit.cover)
                      : CustomPaint(
                          painter: _MiniMap(look),
                          size: Size.infinite,
                        ),
                ),
              ),
            ],
          ],
        ),
        head(pt('mapOn')),
        // One row that slides: eight in the width of a phone would leave the
        // captions too small to read.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (icon, title, on, tap) in [
                (
                  Symbols.storefront_rounded,
                  pt('shortChips'),
                  state.chipsOn,
                  () => state.setExtra(chips: !state.chipsOn)
                ),
                (
                  Symbols.account_balance_rounded,
                  pt('shortSights'),
                  state.sightsOn,
                  () => state.setExtra(sights: !state.sightsOn)
                ),
                (
                  Symbols.traffic_rounded,
                  pt('traffic'),
                  state.trafficOn,
                  () => state.setExtra(traffic: !state.trafficOn)
                ),
                (
                  Symbols.tram_rounded,
                  pt('shortLines'),
                  state.linesOn,
                  () => state.setExtra(lines: !state.linesOn)
                ),
                (
                  Symbols.streetview_rounded,
                  pt('shortStreet'),
                  state.streetLayer,
                  state.toggleStreetLayer
                ),
                (
                  Symbols.airwave_rounded,
                  pt('shortAir'),
                  state.airOn,
                  () => state.setExtra(air: !state.airOn)
                ),
                (
                  Symbols.local_fire_department_rounded,
                  pt('earthFires'),
                  state.fireOn,
                  () => state.setExtra(fire: !state.fireOn)
                ),
                (
                  Symbols.signpost_rounded,
                  pt('shortBits'),
                  state.streetOn,
                  () => state.setExtra(street: !state.streetOn)
                ),
              ])
                SizedBox(
                  width: 68,
                  child: _Switch(icon: icon, title: title, on: on, onTap: tap),
                ),
            ],
          ),
        ),
        if (state.trafficOn) ...[
          const SizedBox(height: 10),
          Text(
            pt(LiveTraffic.on ? 'trafficLive' : 'trafficWhere'),
            style: TextStyle(fontSize: 12.5, height: 1.35, color: t.textMuted),
          ),
        ],
        head(S.of('buildingsMode')),
        SegmentedButton<BuildingsMode>(
          segments: [
            for (final (v, text) in [
              (BuildingsMode.flat, S.of('buildingsFlat')),
              (BuildingsMode.threeD, S.of('buildings3d')),
              (BuildingsMode.off, S.of('buildingsOff')),
            ])
              ButtonSegment(
                value: v,
                label: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
          ],
          selected: {state.buildingsMode},
          showSelectedIcon: false,
          onSelectionChanged: (s) => state.setBuildingsMode(s.first),
        ),
      ],
    );
  }
}

class _StyleCard extends StatelessWidget {
  const _StyleCard({
    required this.title,
    required this.active,
    required this.onTap,
    required this.child,
  });
  final String title;
  final bool active;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Semantics(
      button: true,
      selected: active,
      label: title,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(17),
                  border: Border.all(
                    color: active ? t.primary : t.primary.withValues(alpha: 0),
                    width: 2.2,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12.8),
                  child: child,
                ),
              ),
            ),
            const SizedBox(height: 5),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                title,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  color: active ? t.primary : t.onBackground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A few streets, a park and a river in the colours of the theme.
class _MiniMap extends CustomPainter {
  _MiniMap(this.look);
  final MapStyleInfo look;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = look.land);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.56, h * 0.08, w * 0.5, h * 0.36),
          Radius.circular(w * 0.05)),
      Paint()..color = look.park,
    );
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(-w * 0.05, h * 0.60)
        ..cubicTo(w * 0.3, h * 0.52, w * 0.42, h * 0.98, w * 1.05, h * 0.84),
      pen
        ..color = look.water
        ..strokeWidth = h * 0.17,
    );
    final roads = Path()
      ..moveTo(w * 0.20, -h * 0.05)
      ..lineTo(w * 0.36, h * 1.05)
      ..moveTo(-w * 0.05, h * 0.26)
      ..lineTo(w * 1.05, h * 0.52)
      ..moveTo(w * 0.76, -h * 0.05)
      ..lineTo(w * 0.64, h * 1.05);
    canvas.drawPath(
        roads,
        pen
          ..color = look.road
          ..strokeWidth = h * 0.055);
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.36, h * 1.05)
        ..lineTo(w * 0.262, h * 0.36)
        ..lineTo(w * 0.70, h * 0.44)
        ..lineTo(w * 0.73, h * 0.2),
      pen
        ..color = Night.route
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = h * 0.06,
    );
    final end = Offset(w * 0.73, h * 0.2);
    canvas.drawCircle(end, h * 0.075, Paint()..color = Colors.white);
    canvas.drawCircle(end, h * 0.05, Paint()..color = const Color(0xFFE0484F));
  }

  @override
  bool shouldRepaint(_MiniMap o) => o.look != look;
}

class _Switch extends StatelessWidget {
  const _Switch({
    required this.icon,
    required this.title,
    required this.on,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Semantics(
      button: true,
      toggled: on,
      label: title,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: on ? t.primary : t.surfaceAlt,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(
                icon,
                size: 25,
                fill: on ? 1 : 0,
                color: on ? t.onPrimary : t.onBackground,
              ),
            ),
            const SizedBox(height: 7),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  title,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                    color: on ? t.primary : t.onBackground,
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

class _SkyCard extends StatelessWidget {
  const _SkyCard({
    required this.title,
    required this.picture,
    required this.onTap,
  });
  final String title;
  final Widget picture;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: Material(
          color: Night.ground,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 88,
              child: Stack(
                children: [
                  const Positioned.fill(child: StarDust()),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 2,
                            style: const TextStyle(
                              fontSize: 15,
                              height: 1.2,
                              fontWeight: FontWeight.w800,
                              color: Night.text,
                            ),
                          ),
                        ),
                        picture,
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _SmallEarth extends StatelessWidget {
  const _SmallEarth();

  @override
  Widget build(BuildContext context) => Container(
        width: 62,
        height: 62,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: Color(0x664C9BFF), blurRadius: 12)],
        ),
        child: ClipOval(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Transform.scale(
                scale: 1.5,
                child: Image.asset(
                  'assets/sky/earth.jpg',
                  fit: BoxFit.cover,
                  cacheHeight: 260,
                  alignment: const Alignment(0.12, 0),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(-0.45, -0.4),
                    radius: 0.98,
                    colors: [Color(0x00000000), Color(0x33000000), Color(0xE6040812)],
                    stops: [0.2, 0.55, 1],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}
