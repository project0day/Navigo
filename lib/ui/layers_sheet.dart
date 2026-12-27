library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../places/place_text.dart';
import 'widgets.dart';

Future<void> showLayersSheet(BuildContext context) => showLuxSheet(
  context: context,
  scrollable: true,
  tag: 'layers',
  builder: (_) => const LayersSheet(),
);

class LayersSheet extends StatelessWidget {
  const LayersSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final state = context.watch<AppState>();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: t.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(Symbols.layers_rounded, color: t.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                S.of('layers'),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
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
        const SizedBox(height: 12),

        _LayerTile(
          icon: Symbols.satellite_alt_rounded,
          title: S.of('satellite'),
          subtitle: S.of('satelliteSub'),
          active: state.mapStyle == MapStyle.satellite,
          onTap: () => state.toggleBasemap(MapStyle.satellite),
        ),
        const SizedBox(height: 8),

        _LayerTile(
          icon: Symbols.streetview_rounded,
          title: S.of('streetView'),
          subtitle: S.of('streetViewSub'),
          active: state.streetLayer,
          onTap: state.toggleStreetLayer,
        ),
        const SizedBox(height: 8),

        _LayerTile(
          icon: Symbols.tram_rounded,
          title: pt('linesLayer'),
          subtitle: pt('linesSub'),
          active: state.linesOn,
          onTap: () => state.setExtra(lines: !state.linesOn),
        ),
        const SizedBox(height: 8),

        _LayerTile(
          icon: Symbols.airwave_rounded,
          title: pt('airLayer'),
          subtitle: pt('airSub'),
          active: state.airOn,
          onTap: () => state.setExtra(air: !state.airOn),
        ),
        const SizedBox(height: 8),

        _LayerTile(
          icon: Symbols.local_fire_department_rounded,
          title: pt('fireLayer'),
          subtitle: pt('fireSub'),
          active: state.fireOn,
          onTap: () => state.setExtra(fire: !state.fireOn),
        ),
        const SizedBox(height: 8),

        Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          decoration: BoxDecoration(
            color: t.surfaceAlt,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: state.buildingsMode == BuildingsMode.off
                  ? Colors.transparent
                  : t.primary.withValues(alpha: 0.55),
              width: 1.6,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Symbols.view_in_ar_rounded,
                    size: 20,
                    color: state.buildingsMode == BuildingsMode.off
                        ? t.textMuted
                        : t.primary,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    S.of('buildingsMode'),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: t.onBackground,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<BuildingsMode>(
                  segments: [
                    ButtonSegment(
                      value: BuildingsMode.flat,
                      icon: const Icon(Symbols.square_rounded, size: 17),
                      label: Text(
                        S.of('buildingsFlat'),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                    ButtonSegment(
                      value: BuildingsMode.threeD,
                      icon: const Icon(Symbols.view_in_ar_rounded, size: 17),
                      label: Text(
                        S.of('buildings3d'),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                    ButtonSegment(
                      value: BuildingsMode.off,
                      icon: const Icon(Symbols.block_rounded, size: 17),
                      label: Text(
                        S.of('buildingsOff'),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ],
                  selected: {state.buildingsMode},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => state.setBuildingsMode(s.first),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Symbols.touch_app_rounded, size: 13, color: t.textMuted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      S.of('buildingPickHint'),
                      style: TextStyle(fontSize: 11.5, color: t.textMuted),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LayerTile extends StatelessWidget {
  const _LayerTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String title, subtitle;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: active ? t.primary.withValues(alpha: 0.12) : t.surfaceAlt,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: active ? t.primary : Colors.transparent,
          width: 1.6,
        ),
      ),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: Icon(icon, color: active ? t.primary : t.onBackground),
        title: Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: t.onBackground,
          ),
        ),
        subtitle: Text(
          subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, color: t.textMuted),
        ),
        trailing: active
            ? Icon(Symbols.check_circle_rounded, color: t.primary)
            : null,
        onTap: onTap,
      ),
    );
  }
}
