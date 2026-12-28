/// Areas whose roads are on the phone, adding and removing them.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../offline/road_graph.dart';
import '../places/place_text.dart';
import '../places/search_text.dart';
import 'page_parts.dart';
import 'widgets.dart';

String _mb(int bytes) => '${(bytes / 1048576).ceil()} ${S.of('mb')}';

String roadAreaName(RoadArea a) {
  if (a.name.endsWith(' area')) {
    return pt('roadsNear', {'n': a.name.substring(0, a.name.length - 5)});
  }
  final m = RegExp(r'^(.*\D) (\d+)$').firstMatch(a.name);
  return m == null ? a.name : '${m[1]} · ${m[2]}';
}

Future<void> openRoadAreas(BuildContext context,
        {({double south, double west, double north, double east})? within}) =>
    showLuxSheet<void>(
      context: context,
      tag: 'roads',
      builder: (_) => _Areas(within: within),
    );

Future<void> _get(BuildContext context, RoadArea a) async {
  final bar = ScaffoldMessenger.of(context);
  try {
    await RoadGraph.I.download(a);
  } catch (_) {
    bar
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('${S.of('downloadFailed')}: ${roadAreaName(a)}'),
        behavior: SnackBarBehavior.floating,
      ));
  }
}

class _AreaRow extends StatelessWidget {
  const _AreaRow(this.area, {super.key, this.here = false});
  final RoadArea area;
  final bool here;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final g = RoadGraph.I;
    final p = g.progress(area.id), have = g.has(area.id);
    final fresh = have ? g.newer(area) : null;
    return LuxItemRow(
      leading: LuxIconTile(
          here && !have ? Symbols.near_me_rounded : Symbols.route_rounded,
          have ? kLuxGreen : t.primary),
      title: roadAreaName(area),
      subtitle: [
        if (here) pt('roadsHere'),
        _mb(area.bytes),
        if (fresh != null) pt('roadsFresh'),
      ].join(' · '),
      subtitleColor: fresh != null ? t.primary : null,
      onTap: p != null || have && fresh == null ? null : () => _get(context, fresh ?? area),
      action: Row(
        children: [
          if (fresh != null || !have || p != null)
            LuxActionButton(
              icon: have ? Symbols.refresh_rounded : Symbols.download_rounded,
              color: t.primary,
              tooltip: S.of('download'),
              progress: p,
              onTap: p != null ? null : () => _get(context, fresh ?? area),
            ),
          if (have && p == null) ...[
            const SizedBox(width: 8),
            LuxActionButton(
              icon: Symbols.delete_rounded,
              color: kLuxRed,
              tooltip: S.of('deleteRegion'),
              onTap: () => g.delete(area.id),
            ),
          ],
        ],
      ),
    );
  }
}

class RoadsSection extends StatefulWidget {
  const RoadsSection({super.key, this.more});

  /// What else belongs under this title.
  final Widget? more;

  @override
  State<RoadsSection> createState() => _RoadsSectionState();
}

class _RoadsSectionState extends State<RoadsSection> {
  List<RoadArea> _all = const [];

  @override
  void initState() {
    super.initState();
    RoadGraph.I.catalog().then((l) {
      if (mounted) setState(() => _all = l);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: RoadGraph.I,
        builder: (context, _) {
          final t = luxThemeOf(context);
          final at = context.read<AppState>().lastGps;
          final here = at == null ? null : RoadGraph.around(_all, at.lat, at.lon);
          final have = RoadGraph.I.installed.toList()
            ..sort((a, b) => a.name.compareTo(b.name));
          final coming = [
            for (final a in _all)
              if (a.id != here?.id && !RoadGraph.I.has(a.id) && RoadGraph.I.progress(a.id) != null)
                a,
          ];
          final rows = [
            if (here != null && !RoadGraph.I.has(here.id)) _AreaRow(here, here: true),
            for (final a in have) _AreaRow(a, here: a.id == here?.id),
            for (final a in coming) _AreaRow(a),
            ?widget.more,
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LuxSection(S.of('roadsTitle'), trailing: have.isEmpty ? null : '${have.length}'),
              LuxCard(
                child: Column(
                  children: [
                    for (final r in rows) ...[r, const LuxDivider()],
                    LuxItemRow(
                      leading: LuxIconTile(Symbols.add_rounded, t.primary),
                      title: pt('roadsPick'),
                      subtitle: pt('roadsNamed'),
                      onTap: () => openRoadAreas(context),
                      action: const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      );
}

class _Areas extends StatefulWidget {
  const _Areas({this.within});
  final ({double south, double west, double north, double east})? within;

  @override
  State<_Areas> createState() => _AreasState();
}

class _AreasState extends State<_Areas> {
  final Future<List<RoadArea>> _all = RoadGraph.I.catalog();
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final at = context.read<AppState>().lastGps;
    final box = widget.within;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            S.of('roadsTitle'),
            style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.w800, color: t.onBackground),
          ),
          const SizedBox(height: 6),
          Text(pt('roadsNote'),
              style: TextStyle(fontSize: 13.5, height: 1.35, color: t.textMuted)),
          const SizedBox(height: 12),
          TextField(
            onChanged: (v) => setState(() => _q = fold(v)),
            cursorColor: t.primary,
            style: TextStyle(fontSize: 16, color: t.onBackground),
            decoration: InputDecoration(
              filled: true,
              fillColor: t.surfaceAlt,
              hintText: pt('roadsFind'),
              hintStyle: TextStyle(color: t.textMuted),
              prefixIcon: Icon(Symbols.search_rounded, color: t.textMuted),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: FutureBuilder(
              future: _all,
              builder: (context, snap) {
                if (snap.hasError) return Center(child: Text(S.of('downloadFailed')));
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final list = [
                  for (final a in snap.data!)
                    if ((_q.isEmpty
                            ? box == null || a.meets(box.south, box.west, box.north, box.east)
                            : fold('${a.name} ${a.country}').contains(_q)))
                      a,
                ];
                final from = box == null
                    ? at == null ? null : (at.lat, at.lon)
                    : ((box.south + box.north) / 2, (box.west + box.east) / 2);
                if (from != null) {
                  final far = {for (final a in list) a.id: a.metresTo(from.$1, from.$2)};
                  list.sort((a, b) {
                    final c = far[a.id]!.compareTo(far[b.id]!);
                    return c != 0
                        ? c
                        : a.offCentre(from.$1, from.$2).compareTo(b.offCentre(from.$1, from.$2));
                  });
                }
                if (list.isEmpty) {
                  return Center(
                      child: Text(S.of('noResults'), style: TextStyle(color: t.textMuted)));
                }
                return ListenableBuilder(
                  listenable: RoadGraph.I,
                  builder: (_, _) => ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) => _AreaRow(list[i], key: ValueKey(list[i].id)),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
