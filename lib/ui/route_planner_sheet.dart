/// The "Route" window: where from, through what and where to.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/place_icons.dart';
import '../core/strings.dart';
import '../places/place_text.dart';
import 'page_parts.dart';
import 'search_page.dart';
import 'widgets.dart';

class RoutePlan {
  const RoutePlan({
    this.from,
    required this.to,
    this.stops = const [],
  });

  /// Null starts from the device.
  final LuxPlace? from;
  final LuxPlace to;
  final List<LuxPlace> stops;
}

Future<RoutePlan?> showRoutePlanner(
  BuildContext context, {
  LuxPlace? from,
  LuxPlace? to,
  List<LuxPlace> stops = const [],
}) =>
    showLuxSheet(
      context: context,
      tag: 'planner',
      builder: (_) => _PlannerSheet(from: from, to: to, stops: stops),
    );

/// A row of the route; it keeps its key while rows are moved around.
class _Point {
  _Point([this.place]);
  LuxPlace? place;
  final Key key = UniqueKey();

  bool get here => place?.kind == kDevicePlace;
}

class _PlannerSheet extends StatefulWidget {
  const _PlannerSheet({this.from, this.to, required this.stops});
  final LuxPlace? from, to;
  final List<LuxPlace> stops;

  @override
  State<_PlannerSheet> createState() => _PlannerSheetState();
}

class _PlannerSheetState extends State<_PlannerSheet> {
  static const _maxStops = 3;

  late final List<_Point> _points = [
    _Point(widget.from ?? devicePlace(context.read<AppState>())),
    for (final s in widget.stops) _Point(s),
    _Point(widget.to),
  ];

  bool get _ready => _points.every((p) => p.place != null);

  Future<void> _choose(_Point p) async {
    final first = identical(p, _points.first);
    final picked = await openPlaceSearch(
      context,
      camera: context.read<AppState>().lastCamera,
      hint: first ? pt('pickFrom') : S.of('chooseDest'),
      withDevice: true,
    );
    if (picked == null || !mounted) return;
    setState(() => p.place = picked);
  }

  /// Fills the next empty row, or the last one.
  void _quick(LuxPlace place) => setState(() {
        final p = _points.firstWhere((p) => p.place == null,
            orElse: () => _points.last);
        p.place = place;
      });

  void _move(int from, int to) => setState(() {
        _points.insert(to, _points.removeAt(from));
      });

  void _done() {
    final st = context.read<AppState>();
    LuxPlace real(LuxPlace p) => p.kind != kDevicePlace
        ? p
        : LuxPlace(
            name: S.of('myLocation'),
            lat: st.lastGps?.lat ?? p.lat,
            lon: st.lastGps?.lon ?? p.lon,
          );
    final list = [for (final p in _points) p.place!];
    Navigator.of(context).pop(RoutePlan(
      from: _points.first.here ? null : list.first,
      to: real(list.last),
      stops: [for (final p in list.sublist(1, list.length - 1)) real(p)],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final state = context.watch<AppState>();
    final many = _points.length > 2;
    final saved = <LuxPlace>[
      ?state.home,
      ?state.work,
      ...state.favorites.take(4),
      ...state.recents.where((r) => !state.isFavorite(r)).take(4),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  S.of('planTitle'),
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: t.onBackground,
                  ),
                ),
              ),
              LuxRoundButton(
                icon: Symbols.close_rounded,
                tooltip: S.of('close'),
                onTap: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            color: t.surfaceAlt,
            borderRadius: BorderRadius.circular(20),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Stack(
                alignment: Alignment.centerRight,
                children: [
                  ReorderableListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    padding: EdgeInsets.zero,
                    itemCount: _points.length,
                    onReorderItem: _move,
                    proxyDecorator: (child, _, _) => Material(
                      color: t.surface,
                      elevation: 6,
                      borderRadius: BorderRadius.circular(16),
                      child: child,
                    ),
                    itemBuilder: (_, i) => _PointRow(
                      key: _points[i].key,
                      index: i,
                      count: _points.length,
                      place: _points[i].place,
                      onTap: () => _choose(_points[i]),
                      onRemove: many && i > 0 && i < _points.length - 1
                          ? () => setState(() => _points.removeAt(i))
                          : null,
                    ),
                  ),
                  if (!many)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Material(
                        color: t.surface,
                        shape: const CircleBorder(),
                        elevation: 1.5,
                        shadowColor: Colors.black38,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _move(1, 0),
                          child: Tooltip(
                            message: S.of('swap'),
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Icon(Symbols.swap_vert_rounded,
                                  size: 24, color: t.primary),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (_points.length < _maxStops + 2) ...[
                Divider(
                  height: 1,
                  indent: 54,
                  color: t.onBackground.withValues(alpha: 0.07),
                ),
                InkWell(
                  onTap: () => setState(
                      () => _points.insert(_points.length - 1, _Point())),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 54,
                          child: Icon(Symbols.add_circle_rounded,
                              size: 22, color: t.primary),
                        ),
                        Text(
                          S.of('addStop'),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: t.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (saved.isNotEmpty) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 42,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: saved.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final p = saved[i];
                final (icon, color, name) = switch (p.kind) {
                  'home' => (Symbols.home_rounded, kLuxGreen, S.of('home')),
                  'work' => (
                      Symbols.work_rounded,
                      const Color(0xFF8A5CF6),
                      S.of('work')
                    ),
                  _ => state.isFavorite(p)
                      ? (
                          placeIcon(p.icon),
                          kFavPinColors[
                              p.colorIdx.clamp(0, kFavPinColors.length - 1)],
                          p.name
                        )
                      : (Symbols.history_rounded, t.textMuted, p.name),
                };
                return LuxChoice(
                  icon: icon,
                  iconColor: color,
                  label: name,
                  onTap: () => _quick(p),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 14),
        PrimaryButton(
          label: S.of('buildRoute'),
          icon: Symbols.route_rounded,
          enabled: _ready,
          onTap: _done,
        ),
      ],
    );
  }
}

class _PointRow extends StatelessWidget {
  const _PointRow({
    super.key,
    required this.index,
    required this.count,
    required this.place,
    required this.onTap,
    this.onRemove,
  });

  final int index, count;
  final LuxPlace? place;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final first = index == 0, last = index == count - 1;
    final p = place;
    final here = p?.kind == kDevicePlace;
    final (icon, color) = last
        ? (Symbols.location_on_rounded, kLuxRed)
        : here
            ? (Symbols.my_location_rounded, t.primary)
            : (Symbols.trip_origin_rounded, first ? t.primary : t.textMuted);
    final sub = p == null || here ? '' : p.subtitle;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: CustomPaint(
          painter: _Dots(
            color: t.textMuted.withValues(alpha: 0.55),
            up: !first,
            down: !last,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 66),
            child: Row(
              children: [
                SizedBox(
                  width: 54,
                  child: Icon(icon, size: 23, color: color, fill: 1),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          first
                              ? S.of('from')
                              : last
                                  ? S.of('to')
                                  : '${S.of('viaStop')} $index',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: t.textMuted,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          p == null
                              ? (first ? pt('pickFrom') : S.of('chooseDest'))
                              : p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight:
                                p == null ? FontWeight.w500 : FontWeight.w700,
                            color: p == null
                                ? t.textMuted
                                : here
                                    ? t.primary
                                    : t.onBackground,
                          ),
                        ),
                        if (sub.isNotEmpty)
                          Text(
                            sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                TextStyle(fontSize: 12.5, color: t.textMuted),
                          ),
                      ],
                    ),
                  ),
                ),
                if (onRemove != null)
                  IconButton(
                    tooltip: S.of('remove'),
                    onPressed: onRemove,
                    icon: Icon(Symbols.close_rounded,
                        size: 20, color: t.textMuted),
                  ),
                if (count > 2)
                  ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 14, 16, 14),
                      child: Icon(Symbols.drag_handle_rounded,
                          size: 22, color: t.textMuted),
                    ),
                  )
                else
                  const SizedBox(width: 68),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The dotted line that ties the rows together.
class _Dots extends CustomPainter {
  const _Dots({required this.color, required this.up, required this.down});
  final Color color;
  final bool up, down;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    final mid = size.height / 2;
    if (up) {
      for (var y = mid - 19; y > 0; y -= 7) {
        canvas.drawCircle(Offset(27, y), 1.6, p);
      }
    }
    if (down) {
      for (var y = mid + 19; y < size.height; y += 7) {
        canvas.drawCircle(Offset(27, y), 1.6, p);
      }
    }
  }

  @override
  bool shouldRepaint(_Dots old) =>
      old.color != color || old.up != up || old.down != down;
}
