library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/lux_theme.dart';
import '../core/place_icons.dart';
import '../core/strings.dart';
import '../places/geocoding.dart';
import '../places/nearby.dart';
import '../places/pin_names.dart';
import '../places/place_text.dart';
import 'place_sheet.dart' show placeCategoryIcon;
import 'widgets.dart';

Future<LuxPlace?> openPlaceSearch(BuildContext context,
        {LuxCam? camera, String query = ''}) =>
    Navigator.of(context).push<LuxPlace>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PlaceSearchPage(camera: camera, query: query),
      ),
    );

class PlaceSearchPage extends StatefulWidget {
  const PlaceSearchPage({super.key, this.camera, this.query = ''});

  /// Searched for as soon as the page opens.
  final String query;

  /// Live camera — the anchor when there is no GPS fix yet.
  final LuxCam? camera;

  @override
  State<PlaceSearchPage> createState() => _PlaceSearchPageState();
}

class _PlaceSearchPageState extends State<PlaceSearchPage> {
  final TextEditingController _ctrl = TextEditingController();
  // Autofocus on a page that is still animating in is unreliable on some
  // devices (the IME never shows) — an explicit FocusNode + a post-frame
  // requestFocus is deterministic.
  final FocusNode _focus = FocusNode();
  final Geocoding _geo = Geocoding();
  Timer? _timer;
  int _token = 0;
  List<LuxPlace> _remote = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ctrl.text = widget.query;
    _ctrl.addListener(_onTextChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(PinNames.resolve(context.read<AppState>(), _geo));
      if (widget.query.isEmpty) {
        _focus.requestFocus();
      } else {
        _searchRemote(widget.query.trim(), submitted: true);
      }
    });
  }

  void _onTextChanged() => setState(() {});

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// My position decides the ranking — a fix first, the visible map second.
  LuxCam? _anchor(AppState state) => state.lastGps ?? widget.camera;

  void _onChanged(String q) {
    _timer?.cancel();
    _kind = null;
    _timer = Timer(
      const Duration(milliseconds: 300),
      () => _searchRemote(q.trim()),
    );
  }

  final Nearby _nearby = Nearby();

  /// The category being shown, null for a text search.
  String? _kind;

  Future<void> _showKind(String key) async {
    final at = _anchor(context.read<AppState>());
    if (at == null) return;
    _timer?.cancel();
    _focus.unfocus();
    final token = ++_token;
    setState(() {
      _kind = key;
      _remote = [];
      _busy = true;
    });
    _ctrl.text = pt(key);
    final res = await _nearby.find(key, at.lat, at.lon);
    if (!mounted || token != _token) return;
    setState(() {
      _remote = res ?? [];
      _busy = false;
    });
  }

  Future<void> _searchRemote(String q, {bool submitted = false}) async {
    final token = ++_token;
    if (q.length < 2) {
      setState(() {
        _remote = [];
        _busy = false;
      });
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await _geo.suggest(
        q,
        near: _anchor(context.read<AppState>()),
        language: S.current.languageCode,
        submitted: submitted,
      );
      if (!mounted || token != _token) return;
      setState(() {
        _remote = res;
        _busy = false;
      });
    } catch (_) {
      if (!mounted || token != _token) return;
      setState(() {
        _remote = [];
        _busy = false;
      });
    }
  }

  /// Saved places answer instantly, before the network does — that is half
  /// of why Google's list feels immediate.
  List<LuxPlace> _local(AppState state, String q) {
    if (q.length < 2) return [];
    final needle = q.toLowerCase();
    bool hit(LuxPlace p) =>
        p.name.toLowerCase().contains(needle) ||
        p.subtitle.toLowerCase().contains(needle);
    final mine = <LuxPlace?>[
      state.home,
      state.work,
      ...state.favorites,
    ].whereType<LuxPlace>().where(hit).toList();
    final seen = state.recents.where(hit).toList();
    return <LuxPlace>[...mine, ...seen];
  }

  void _pick(LuxPlace p) {
    _focus.unfocus();
    Navigator.of(context).pop(p);
  }

  void _clear() {
    _ctrl.clear();
    _token++;
    _kind = null;
    _remote = [];
    _busy = false;
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final state = context.watch<AppState>();
    final q = _ctrl.text.trim();
    final searching = q.length >= 2;
    final local = _kind == null ? _local(state, q) : const <LuxPlace>[];
    final remote = _remote
        .where((p) => !local.any((l) => l.lat == p.lat && l.lon == p.lon))
        .toList();
    final nothing = searching && !_busy && local.isEmpty && remote.isEmpty;

    return Scaffold(
      backgroundColor: t.background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 12, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Symbols.arrow_back_rounded,
                      size: 22,
                      color: t.onBackground,
                    ),
                  ),
                  Expanded(
                    child: _SearchField(
                      controller: _ctrl,
                      focusNode: _focus,
                      onChanged: _onChanged,
                      onSubmitted: (v) {
                        _timer?.cancel();
                        _searchRemote(v.trim(), submitted: true);
                      },
                      onClear: _clear,
                    ),
                  ),
                ],
              ),
            ),
            if (!searching || _kind != null)
              _KindChips(selected: _kind, onTap: _showKind),
            Expanded(
              child: nothing
                  ? _EmptyState(query: q)
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(12, 2, 12, 20),
                      children: [
                        if (!searching)
                          ..._quickSection(state)
                        else ...[
                          if (local.isNotEmpty) ...[
                            for (final p in local.take(4)) _row(p, saved: true),
                          ],
                          if (remote.isNotEmpty || _busy) ...[
                            if (local.isNotEmpty) const _SectionGap(),
                            if (_busy && remote.isEmpty)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 18),
                                child: Center(
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                    ),
                                  ),
                                ),
                              )
                            else
                              for (final p in remote) _row(p),
                          ],
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _quickSection(AppState state) {
    final t = luxThemeOf(context);
    final own = [state.home, state.work].whereType<LuxPlace>().toList();
    if (own.isEmpty && state.favorites.isEmpty && state.recents.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 34),
          child: Center(
            child: Text(
              S.of('emptyFavorites'),
              style: TextStyle(color: t.textMuted, fontSize: 13.5),
            ),
          ),
        ),
      ];
    }
    return [
      for (final p in own) _row(p, saved: true),
      if (state.recents.isNotEmpty) ...[
        if (own.isNotEmpty) const _SectionGap(),
        _head(Symbols.history_rounded, S.of('recent')),
        for (final p in state.recents.take(8)) _row(p),
      ],
      if (state.favorites.isNotEmpty) ...[
        const _SectionGap(),
        _head(Symbols.star_rounded, S.of('favorites')),
        for (final p in state.favorites) _row(p, saved: true),
      ],
    ];
  }

  Widget _head(IconData icon, String text) {
    final t = luxThemeOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
      child: Row(
        children: [
          Icon(icon, size: 14, color: t.textMuted),
          const SizedBox(width: 7),
          Text(
            text.toUpperCase(),
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.9,
              color: t.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(LuxPlace p, {bool saved = false}) {
    final t = luxThemeOf(context);
    final mine = p.kind == 'home' || p.kind == 'work'
        ? null
        : context.read<AppState>().favoriteAt(p);
    if (mine != null) {
      saved = true;
      if (p.name != mine.name || p.icon != mine.icon) p = mine;
    }
    final cat = p.category ?? (p.kind == 'poi' ? p.subtitle : null);
    final key = cat == null
        ? null
        : (cat == 'street' ? 'street' : categoryKey(cat));
    final (IconData icon, Color color) = p.kind == 'home'
        ? (Symbols.home_rounded, const Color(0xFF2E9E62))
        : p.kind == 'work'
            ? (Symbols.work_rounded, const Color(0xFF8A5CF6))
            : saved
                ? (
                    placeIcon(p.icon),
                    kFavPinColors[
                        p.colorIdx.clamp(0, kFavPinColors.length - 1)],
                  )
                : _catStyle(key, cat, t);
    final catLabel = key == null || key == 'place' || key == 'street'
        ? null
        : pt(key);
    final addr = p.kind == 'poi' ? '' : p.subtitle;
    final own = p.kind == 'home'
        ? S.of('home')
        : p.kind == 'work'
            ? S.of('work')
            : null;
    final title = own ?? p.name;
    final named = own != null && !PinNames.isPin(p.name) && p.name != own;
    final sub = [
      ?catLabel,
      if (named) p.name,
      if (addr.isNotEmpty && addr != p.name) addr,
    ].join(' · ');
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _pick(p),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: Icon(icon, size: 21, color: Colors.white, fill: 1),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: t.onBackground,
                    ),
                  ),
                  if (sub.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: t.textMuted),
                      ),
                    ),
                ],
              ),
            ),
            if (p.distanceKm != null) ...[
              const SizedBox(width: 10),
              Text(
                _distance(p.distanceKm!),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: t.textMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  (IconData, Color) _catStyle(String? key, String? cat, LuxTheme t) {
    if (key == null) return (Symbols.location_on_rounded, const Color(0xFF8E96A3));
    if (key == 'street') return (Symbols.add_road_rounded, const Color(0xFF8E96A3));
    const cityLike = {'city', 'town', 'village', 'suburb', 'hamlet', 'locality', 'quarter', 'neighbourhood'};
    if (cityLike.contains(cat)) {
      return (Symbols.location_city_rounded, const Color(0xFF6B7A90));
    }
    final color = switch (key) {
      'restaurant' || 'fast_food' || 'cafe' || 'bar' || 'bakery' ||
      'ice_cream' => const Color(0xFFF08A24),
      'supermarket' || 'mall' || 'shop' => const Color(0xFF8A5CF6),
      'pharmacy' || 'hospital' || 'doctors' || 'dentist' ||
      'veterinary' => const Color(0xFFE5484D),
      'bus' || 'tram' || 'subway' || 'station' || 'airport' || 'parking' ||
      'fuel' || 'charging' => const Color(0xFF2F7DE1),
      'museum' || 'castle' || 'theatre' || 'cinema' || 'attraction' ||
      'worship' => const Color(0xFFD9468F),
      'park' || 'sport' || 'stadium' => const Color(0xFF2FA24F),
      'hotel' => const Color(0xFF7A6CD8),
      _ => t.primary,
    };
    return (placeCategoryIcon(cat ?? ''), color);
  }

  String _distance(double km) {
    // Same shape as AppState's own distance formatter (dot decimal + the
    // localized unit key).
    final text = km < 10 ? km.toStringAsFixed(1) : km.round().toString();
    return '$text ${S.of('km')}';
  }
}

/// The field itself — a filled pill, the search glyph and a clear button.
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      height: 50,
      decoration: BoxDecoration(
        color: t.surfaceAlt,
        borderRadius: BorderRadius.circular(25),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          const SizedBox(width: 8),
          Icon(Symbols.search_rounded, size: 22, color: t.textMuted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              textInputAction: TextInputAction.search,
              // Explicit colors: the inherited style can render
              // light-on-light depending on the active palette.
              style: TextStyle(color: t.onBackground, fontSize: 15.5),
              cursorColor: t.primary,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: S.of('searchHint'),
                hintStyle: TextStyle(color: t.textMuted, fontSize: 14.5),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              onPressed: onClear,
              icon: Icon(Symbols.cancel_rounded, size: 21, color: t.textMuted),
            ),
        ],
      ),
    );
  }
}

class _KindChips extends StatelessWidget {
  const _KindChips({required this.selected, required this.onTap});
  final String? selected;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
        children: [
          for (final k in kNearby.keys)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Material(
                color: k == selected ? t.primary : t.surfaceAlt,
                borderRadius: BorderRadius.circular(19),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onTap(k),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    child: Row(
                      children: [
                        Icon(
                          placeCategoryIcon(k),
                          size: 18,
                          fill: 1,
                          color: k == selected ? t.onPrimary : t.primary,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          pt(k),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: k == selected ? t.onPrimary : t.onBackground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionGap extends StatelessWidget {
  const _SectionGap();

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Container(height: 0.7, color: t.outline.withValues(alpha: 0.5)),
    );
  }
}

/// Nothing matched — say it next to the words the user actually typed, so
/// an empty list is never ambiguous.
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 34),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.travel_explore_rounded, size: 40, color: t.textMuted),
            const SizedBox(height: 12),
            Text(
              S.of('noResults'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '«$query»',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: t.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
