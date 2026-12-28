/// Offline maps: a full-screen page with the detail level, installed packs
/// and the country catalog.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import '../map/gl/gl.dart' as ml;
import 'package:material_symbols_icons/symbols.dart';

import '../core/lux_theme.dart';
import '../core/strings.dart';
import '../offline/place_index.dart';
import '../offline/regions.dart';
import '../offline/road_graph.dart';
import '../offline/road_tiles.dart';
import '../places/place_text.dart';
import 'page_parts.dart';
import 'roads_section.dart';
import 'widgets.dart';

Future<void> openOfflineMaps(BuildContext context) =>
    openLuxPage(context, const OfflinePage());

enum _Level { overview, standard, detailed }

extension on _Level {
  double get maxZoom => switch (this) {
        _Level.overview => 9,
        _Level.standard => 11,
        _Level.detailed => 14,
      };
  String get label => switch (this) {
        _Level.overview => S.of('levelOverview'),
        _Level.standard => S.of('levelStandard'),
        _Level.detailed => S.of('levelDetailed'),
      };
}

String countryDisplayName(OfflineCountry c) {
  final k = 'c${c.key}';
  final n = S.of(k);
  return n == k ? c.key : n;
}


Set<String> _tilesOf(OfflineRegionInfo r) =>
    roadTilesFor(r.south, r.west, r.north, r.east);

String _bytes(int b) => b >= 1 << 30
    ? '${(b / (1 << 30)).toStringAsFixed(1)} ${S.of('gb')}'
    : '${(b / (1 << 20)).ceil()} ${S.of('mb')}';

class OfflinePage extends StatefulWidget {
  const OfflinePage({super.key});

  @override
  State<OfflinePage> createState() => _OfflinePageState();
}

class _OfflinePageState extends State<OfflinePage> {
  _Level _level = _Level.standard;
  String _query = '';
  final _search = TextEditingController();
  List<ml.OfflineRegion> _installed = [];
  bool _loadingInstalled = true;
  final Set<String> _open = {};
  final Map<String, double> _active = {};

  @override
  void initState() {
    super.initState();
    _refreshInstalled();
    _roads.addListener(_onRoads);
    unawaited(_roads.load());
  }

  final RoadTiles _roads = RoadTiles.instance;
  String? _asking;

  void _onRoads() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _roads.removeListener(_onRoads);
    _search.dispose();
    super.dispose();
  }

  Future<void> _refreshInstalled() async {
    try {
      final regions = await ml.getListOfRegions();
      if (!mounted) return;
      setState(() {
        _installed = regions;
        _loadingInstalled = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingInstalled = false);
    }
  }

  String _keyOf(OfflineCountry c, OfflineRegionInfo r) => '${c.key}/${r.name}';

  bool _isInstalled(OfflineCountry c, OfflineRegionInfo r) => _installed.any(
      (reg) => reg.metadata['name'] == r.name && reg.metadata['country'] == c.key);

  String _installedName(ml.OfflineRegion reg) {
    final n = (reg.metadata['name'] ?? '') as String;
    if (n.isNotEmpty) return n;
    final b = reg.definition.bounds;
    return '${b.southwest.latitude.toStringAsFixed(1)}, '
        '${b.southwest.longitude.toStringAsFixed(1)} → '
        '${b.northeast.latitude.toStringAsFixed(1)}, '
        '${b.northeast.longitude.toStringAsFixed(1)}';
  }

  String _installedSub(ml.OfflineRegion reg) {
    final z = reg.definition.maxZoom.round();
    final level = _Level.values
            .where((l) => l.maxZoom.round() == z)
            .map((l) => l.label)
            .firstOrNull ??
        '0–$z';
    final key = reg.metadata['country'];
    final country = key is String
        ? kOfflineCountries.where((c) => c.key == key).firstOrNull
        : null;
    return country == null ? level : '${countryDisplayName(country)} · $level';
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
          SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
  }

  Future<void> _download(OfflineCountry c, OfflineRegionInfo r) async {
    final key = _keyOf(c, r);
    if (_active[key] != null) return;
    setState(() => _active[key] = 0.0);
    void failed() {
      if (!mounted) return;
      setState(() => _active.remove(key));
      _toast('${S.of('downloadFailed')}: ${r.name}');
    }

    try {
      await ml.downloadOfflineRegion(
        ml.OfflineRegionDefinition(
          bounds: ml.LatLngBounds(
            southwest: ml.LatLng(r.south, r.west),
            northeast: ml.LatLng(r.north, r.east),
          ),
          minZoom: 0,
          maxZoom: _level.maxZoom,
        ),
        metadata: {'name': r.name, 'country': c.key},
        onEvent: (status) {
          if (!mounted) return;
          switch (status) {
            case ml.InProgress(:final progress):
              if (progress >= 0) {
                setState(() => _active[key] = progress.clamp(0.0, 1.0));
              }
            case ml.Success():
              setState(() => _active.remove(key));
              _refreshInstalled();
              unawaited(PlaceIndex.build());
            case ml.Error():
              failed();
          }
        },
      );
    } catch (_) {
      failed();
    }
  }

  Future<void> _downloadRoads(OfflineCountry c, OfflineRegionInfo r) async {
    final key = _keyOf(c, r);
    if (_asking != null) return;
    setState(() => _asking = key);
    try {
      final all = await RoadGraph.I.catalog();
      if (!mounted) return;
      if (all.any((a) => a.meets(r.south, r.west, r.north, r.east))) {
        setState(() => _asking = null);
        await openRoadAreas(context,
            within: (south: r.south, west: r.west, north: r.north, east: r.east));
        return;
      }
    } catch (_) {
      if (!mounted) return;
    }
    final tiles = _tilesOf(r);
    try {
      final size = await _roads.missingBytes(tiles);
      if (!mounted) return;
      setState(() => _asking = null);
      if (size == 0) return;
      final yes = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(S.of('roadsTitle')),
          content: Text('${S.of('roadsAsk').replaceFirst('{}', _bytes(size))}'
              '\n\n${S.of('roadsHint')}'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: Text(S.of('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: Text(S.of('download')),
            ),
          ],
        ),
      );
      if (yes != true) return;
      await _roads.download(key, tiles);
    } catch (_) {
      if (!mounted) return;
      setState(() => _asking = null);
      _toast('${S.of('downloadFailed')}: ${r.name}');
    }
  }

  Future<void> _deleteRoads() async {
    await _roads.deleteAll();
    if (mounted) _toast(S.of('roadsDeleted'));
  }

  Future<void> _delete(ml.OfflineRegion reg) async {
    try {
      await ml.deleteOfflineRegion(reg.id);
    } catch (_) {}
    if (!mounted) return;
    _toast(S.of('regionDeleted'));
    _refreshInstalled();
  }

  bool _hit(OfflineCountry c, OfflineRegionInfo r, String q) =>
      q.isEmpty ||
      countryDisplayName(c).toLowerCase().contains(q) ||
      c.key.toLowerCase().contains(q) ||
      r.name.toLowerCase().contains(q);

  void _setQuery(String v) {
    final q = v.trim().toLowerCase();
    setState(() {
      _query = v;
      _open.clear();
      if (q.isNotEmpty) {
        for (final c in kOfflineCountries) {
          if (c.regions.any((r) => _hit(c, r, q))) _open.add(c.key);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final q = _query.trim().toLowerCase();
    final countries = [
      for (final c in kOfflineCountries)
        OfflineCountry(c.key, [
          for (final r in c.regions)
            if (_hit(c, r, q)) r,
        ]),
    ].where((c) => c.regions.isNotEmpty).toList()
      ..sort((a, b) => countryDisplayName(a)
          .toLowerCase()
          .compareTo(countryDisplayName(b).toLowerCase()));

    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          behavior: HitTestBehavior.translucent,
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                sliver: SliverList.list(
                  children: [
                    LuxPageHeader(
                        title: S.of('offlineTitle'),
                        subtitle: S.of('offlineRowSub')),
                    _SearchField(
                      controller: _search,
                      onChanged: _setQuery,
                    ),
                    const SizedBox(height: 22),
                    LuxSection(S.of('offlineLevel')),
                    LuxCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          LuxSeg<_Level>(
                            value: _level,
                            onChanged: (l) => setState(() => _level = l),
                            options: [
                              for (final l in _Level.values) (l, l.label, null),
                            ],
                          ),
                          const SizedBox(height: 12),
                          LuxNote(Symbols.info_rounded, S.of('offlineNote')),
                        ],
                      ),
                    ),
                    if (_loadingInstalled || _installed.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      LuxSection(S.of('offlineInstalled'),
                          trailing: _installed.isEmpty
                              ? null
                              : '${_installed.length}'),
                      LuxCard(
                        child: _loadingInstalled
                            ? const Padding(
                                padding: EdgeInsets.symmetric(vertical: 22),
                                child: Center(
                                  child: SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2.4),
                                  ),
                                ),
                              )
                            : Column(
                                children: [
                                  for (final (i, reg) in _installed.indexed) ...[
                                    if (i > 0) const LuxDivider(),
                                    LuxItemRow(
                                      leading: const LuxIconTile(
                                          Symbols.offline_pin_rounded, kLuxGreen),
                                      title: _installedName(reg),
                                      subtitle: _installedSub(reg),
                                      action: LuxActionButton(
                                        icon: Symbols.delete_rounded,
                                        color: kLuxRed,
                                        tooltip: S.of('deleteRegion'),
                                        onTap: () => _delete(reg),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    RoadsSection(
                      more: _roads.isEmpty
                          ? null
                          : LuxItemRow(
                              leading: const LuxIconTile(
                                  Symbols.route_rounded, kLuxGreen),
                              title: pt('roadsPlain'),
                              subtitle: _bytes(_roads.bytes),
                              action: LuxActionButton(
                                icon: Symbols.delete_rounded,
                                color: kLuxRed,
                                tooltip: S.of('deleteRegion'),
                                onTap: _deleteRoads,
                              ),
                            ),
                    ),
                    const SizedBox(height: 22),
                    LuxSection(S.of('offlineCatalog'),
                        trailing: '${countries.length}'),
                  ],
                ),
              ),
              if (countries.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: Text(
                        S.of('noResults'),
                        style: TextStyle(fontSize: 14, color: t.textMuted),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                  sliver: SliverList.builder(
                    itemCount: countries.length,
                    itemBuilder: (_, i) {
                      final c = countries[i];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _CountryCard(
                          country: c,
                          expanded: _open.contains(c.key),
                          onToggle: () => setState(() {
                            if (!_open.remove(c.key)) _open.add(c.key);
                          }),
                          progressOf: (r) => _active[_keyOf(c, r)],
                          installed: (r) => _isInstalled(c, r),
                          onDownload: (r) => _download(c, r),
                          roads: (r) => _RoadState(
                            done: _roads.hasAll(_tilesOf(r)),
                            progress: _asking == _keyOf(c, r)
                                ? 0
                                : _roads.progress(_keyOf(c, r), _tilesOf(r)),
                          ),
                          onRoads: (r) => _downloadRoads(c, r),
                        ),
                      );
                    },
                  ),
                ),
              SliverToBoxAdapter(
                child: SizedBox(
                    height: 24 + MediaQuery.paddingOf(context).bottom),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      height: 50,
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const SizedBox(width: 14),
          Icon(Symbols.search_rounded, size: 22, color: t.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              style: TextStyle(color: t.onBackground, fontSize: 15.5),
              cursorColor: t.primary,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isCollapsed: true,
                hintText: S.of('searchRegion'),
                hintStyle: TextStyle(color: t.textMuted, fontSize: 15.5),
                border: InputBorder.none,
              ),
            ),
          ),
          ListenableBuilder(
            listenable: controller,
            builder: (_, _) => controller.text.isEmpty
                ? const SizedBox(width: 14)
                : IconButton(
                    tooltip: S.of('clear'),
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                    icon: Icon(Symbols.cancel_rounded,
                        size: 20, color: t.textMuted, fill: 1),
                  ),
          ),
        ],
      ),
    );
  }
}

class _RoadState {
  const _RoadState({required this.done, this.progress});
  final bool done;
  final double? progress;
}

class _CountryCard extends StatelessWidget {
  const _CountryCard({
    required this.country,
    required this.expanded,
    required this.onToggle,
    required this.progressOf,
    required this.installed,
    required this.onDownload,
    required this.roads,
    required this.onRoads,
  });

  final OfflineCountry country;
  final bool expanded;
  final VoidCallback onToggle;
  final double? Function(OfflineRegionInfo) progressOf;
  final bool Function(OfflineRegionInfo) installed;
  final ValueChanged<OfflineRegionInfo> onDownload;
  final _RoadState Function(OfflineRegionInfo) roads;
  final ValueChanged<OfflineRegionInfo> onRoads;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final have = country.regions.where(installed).length;
    return LuxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              child: Row(
                children: [
                  LuxIconTile(Symbols.public_rounded, t.primary),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          countryDisplayName(country),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: t.onBackground,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          have > 0
                              ? '${country.regions.length} · ${S.of('downloadDone')} $have'
                              : '${country.regions.length}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: have > 0 ? kLuxGreen : t.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: Icon(Symbols.keyboard_arrow_down_rounded,
                        size: 24, color: t.textMuted),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !expanded
                ? const SizedBox(width: double.infinity)
                : Column(
                    children: [
                      for (final r in country.regions) ...[
                        const LuxDivider(),
                        _region(context, t, r),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _region(BuildContext context, LuxTheme t, OfflineRegionInfo r) {
    final p = progressOf(r);
    final done = installed(r);
    final road = roads(r);
    final km = r.sizeKm;
    final size = '≈ ${km >= 1000 ? (km / 100).round() * 100 : km.round()} '
        '${S.of('km')}';
    final status = p != null
        ? '${S.of('downloading')} ${(p * 100).round()}%'
        : done
            ? S.of('downloadDone')
            : size;
    return LuxItemRow(
      leading: SizedBox(
        width: 36,
        child: Icon(
          done ? Symbols.check_circle_rounded : Symbols.map_rounded,
          size: 22,
          color: done ? kLuxGreen : t.textMuted,
          fill: done ? 1 : 0,
        ),
      ),
      title: r.name,
      subtitle: status,
      subtitleColor: p != null ? t.primary : (done ? kLuxGreen : null),
      onTap: p == null ? () => onDownload(r) : null,
      action: Row(
        children: [
          LuxActionButton(
            icon: Symbols.route_rounded,
            color: road.done ? kLuxGreen : t.primary,
            tooltip: S.of('roadsTitle'),
            progress: road.progress,
            onTap: road.done || road.progress != null ? null : () => onRoads(r),
          ),
          const SizedBox(width: 8),
          LuxActionButton(
            icon: done ? Symbols.refresh_rounded : Symbols.download_rounded,
            color: done ? kLuxGreen : t.primary,
            tooltip: S.of('download'),
            progress: p,
            onTap: p == null ? () => onDownload(r) : null,
          ),
        ],
      ),
    );
  }
}
