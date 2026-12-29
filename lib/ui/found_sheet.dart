/// Places of one kind found around me: on the map and in a list below it,
/// nearest first.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_state.dart';
import '../core/lux_theme.dart';
import '../places/nearby.dart';
import '../places/opening_hours.dart';
import '../places/place_facts.dart';
import '../places/place_hours.dart';
import '../places/place_text.dart';
import '../places/world_places.dart';
import 'place_thumb.dart';
import 'widgets.dart';

class FoundList {
  const FoundList(this.kind, this.places, {this.title, this.wants = const {}});

  /// What was asked besides the kind: open, always, free.
  final Set<String> wants;

  /// Category key.
  final String kind;
  final List<LuxPlace> places;

  /// What was typed, when it was a name and not a kind.
  final String? title;

  String get heading => title ?? pt('kindNear', {'k': pt(kind)});
}

/// Open now, and until when; null when the place does not say.
({bool open, String text})? openState(Map<String, String> tags) {
  final h = OpeningHours.parse(tags['opening_hours'], country: 'fr');
  if (h == null) return null;
  final now = DateTime.now();
  final s = h.at(now);
  final change = s.change;
  if (s.open) {
    return (
      open: true,
      text: change == null ? pt('open') : '${pt('open')} · ${untilText(change, now)}',
    );
  }
  return (
    open: false,
    text: change == null ? pt('closed') : '${pt('closed')} · ${opensText(change, now)}',
  );
}

bool _roundClock(LuxPlace p) =>
    (Nearby.tagsOf(p)['opening_hours'] ?? '').trim().startsWith('24/7');

class FoundSheet extends StatefulWidget {
  const FoundSheet({
    super.key,
    required this.list,
    required this.color,
    required this.onClose,
    required this.onOpen,
    required this.onRoute,
    this.onShown,
  });

  final FoundList list;

  /// The colour of this kind's chips on the map.
  final Color color;
  final VoidCallback onClose;
  final ValueChanged<LuxPlace> onOpen;
  final ValueChanged<LuxPlace> onRoute;

  /// The map keeps only the places left in the list.
  final ValueChanged<List<LuxPlace>>? onShown;

  @override
  State<FoundSheet> createState() => _FoundSheetState();
}

enum _Only { all, open, always }

class _FoundSheetState extends State<FoundSheet> {
  _Only _only = _Only.all;
  final _wave = Wave();

  @override
  void initState() {
    super.initState();
    final w = widget.list.wants;
    _only = w.contains('always')
        ? _Only.always
        : (w.contains('open') ? _Only.open : _Only.all);
    if (_only != _Only.all && _shown.isEmpty) _only = _Only.all;
    if (_only != _Only.all) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onShown?.call(_shown);
      });
    }
  }

  List<LuxPlace> get _shown => switch (_only) {
        _Only.all => widget.list.places,
        _Only.open => [
            for (final p in widget.list.places)
              if (openState(Nearby.tagsOf(p))?.open ?? false) p,
          ],
        _Only.always => [
            for (final p in widget.list.places)
              if (_roundClock(p)) p,
          ],
      };

  int _prepared = 0;

  /// Pictures and addresses of the next rows are there before the finger is.
  void _prepare(List<LuxPlace> places, int i) {
    if (!context.read<AppState>().onlineInfoOn) return;
    final to = math.min(places.length, i + 13);
    for (var n = math.max(_prepared, i + 1); n < to; n++) {
      unawaited(PlaceFacts.picture(places[n], ahead: true));
      unawaited(PlaceFacts.address(places[n]));
      unawaited(WorldPlaces.I.fill(places[n]));
    }
    _prepared = math.max(_prepared, to);
  }

  void _pick(_Only o) {
    _prepared = 0;
    setState(() => _only = _only == o ? _Only.all : o);
    _wave.again();
    widget.onShown?.call(_shown);
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final places = _shown;
    return DraggableScrollableSheet(
      initialChildSize: 0.5,
      minChildSize: 0.16,
      maxChildSize: 0.9,
      snap: true,
      snapSizes: const [0.16, 0.5, 0.9],
      builder: (context, scroll) => DecoratedBox(
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          boxShadow: const [
            BoxShadow(color: Color(0x59000000), blurRadius: 24, offset: Offset(0, -6)),
          ],
        ),
        // Ink needs a material of its own above the coloured box.
        child: Material(
          type: MaterialType.transparency,
          child: CustomScrollView(
            controller: scroll,
            slivers: [
              SliverToBoxAdapter(child: _head(context, t, places.length)),
              if (places.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: Center(
                      child: Text(pt('noneOpen'),
                          style: TextStyle(fontSize: 14, color: t.textMuted)),
                    ),
                  ),
                ),
              SliverList.separated(
                itemCount: places.length,
                separatorBuilder: (_, _) => Divider(
                    height: 1, indent: 16, endIndent: 16,
                    color: t.outline.withValues(alpha: 0.6)),
                itemBuilder: (context, i) {
                  final p = places[i];
                  _prepare(places, i);
                  return _wave(
                    i,
                    _FoundRow(
                      place: p,
                      kind: widget.list.title == null ? widget.list.kind : p.cls ?? widget.list.kind,
                      color: widget.color,
                      onOpen: widget.onOpen,
                      onRoute: widget.onRoute,
                    ),
                    key: ValueKey('${p.lat},${p.lon}'),
                  );
                },
              ),
              SliverToBoxAdapter(
                child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 16),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _head(BuildContext context, LuxTheme t, int n) {
    final timed = widget.list.places.any((p) => openState(Nearby.tagsOf(p)) != null);
    final always = widget.list.places.any(_roundClock);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: t.outline,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${widget.list.title ?? pt(widget.list.kind)} · $n',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: t.onBackground,
                      ),
                    ),
                    Text(
                      pt('nearestFirst'),
                      style: TextStyle(fontSize: 13, color: t.textMuted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: widget.onClose,
                icon: Icon(Symbols.close_rounded, color: t.onBackground),
              ),
            ],
          ),
          if (timed)
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 8),
              child: Wrap(
                spacing: 8,
                children: [
                  _choice(t, _Only.open, pt('openNow')),
                  if (always) _choice(t, _Only.always, pt('roundClock')),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _choice(LuxTheme t, _Only o, String text) {
    final on = _only == o;
    return Pressable(
      child: Material(
        color: on ? t.primary : t.surfaceAlt,
        borderRadius: BorderRadius.circular(17),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _pick(o),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: on ? t.onPrimary : t.onBackground,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FoundRow extends StatefulWidget {
  const _FoundRow({
    required this.place,
    required this.kind,
    required this.color,
    required this.onOpen,
    required this.onRoute,
  });

  final LuxPlace place;
  final String kind;
  final Color color;
  final ValueChanged<LuxPlace> onOpen;
  final ValueChanged<LuxPlace> onRoute;

  @override
  State<_FoundRow> createState() => _FoundRowState();
}

class _FoundRowState extends State<_FoundRow> {
  @override
  void initState() {
    super.initState();
    if (!context.read<AppState>().onlineInfoOn) return;
    for (final f in [PlaceFacts.address(widget.place), WorldPlaces.I.fill(widget.place)]) {
      f.then((ok) {
        if (ok && mounted) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final st = context.read<AppState>();
    final p = widget.place;
    final tags = Nearby.tagsOf(p);
    final hours = openState(tags);
    final phone = (tags['phone'] ?? tags['contact:phone'])?.split(';').first.trim();
    final site = tags['website'] ?? tags['contact:website'];
    final where = PlaceFacts.line(p);
    final kind = PlaceFacts.label(p);
    final cuisine = tags['cuisine']?.split(';').first.replaceAll('_', ' ');
    final dist = p.distanceKm;

    Widget line(String text, {Color? color, bool bold = false}) => Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.25,
              fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
              color: color ?? t.textMuted,
            ),
          ),
        );

    Widget round(IconData icon, String tip, VoidCallback tap) => Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Pressable(
            child: IconButton.outlined(
              tooltip: tip,
              onPressed: tap,
              constraints: const BoxConstraints.tightFor(width: 38, height: 38),
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                side: BorderSide(color: t.outline),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: Icon(icon, size: 18, color: t.onBackground),
            ),
          ),
        );

    return InkWell(
      onTap: () => widget.onOpen(p),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PlaceThumb(p, kind: widget.kind, color: widget.color, size: 84),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: t.onBackground,
                          ),
                        ),
                      ),
                      if (dist != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(
                            st.formatDistance(dist * 1000),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: t.onBackground,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (kind != null) line([kind, ?cuisine].join(' · ')),
                  if (where.isNotEmpty) line(where),
                  if (tags['facts'] case final facts?)
                    line(facts,
                        bold: true,
                        color: tags['free'] == '0' ? const Color(0xFFE0A030) : const Color(0xFF3FB26A)),
                  if (hours != null)
                    line(hours.text,
                        bold: true,
                        color: hours.open
                            ? const Color(0xFF3FB26A)
                            : const Color(0xFFE0A030)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Pressable(
                        child: FilledButton.icon(
                          onPressed: () => widget.onRoute(p),
                          style: FilledButton.styleFrom(
                            backgroundColor: t.primary,
                            foregroundColor: t.onPrimary,
                            minimumSize: const Size(0, 38),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                          ),
                          icon: const Icon(Symbols.directions_rounded, size: 18),
                          label: Text(pt('route')),
                        ),
                      ),
                      if (phone != null && phone.isNotEmpty)
                        round(
                            Symbols.call_rounded,
                            pt('call'),
                            () => unawaited(launchUrl(
                                Uri(scheme: 'tel', path: phone.replaceAll(' ', ''))))),
                      if (site != null && Uri.tryParse(site)?.hasScheme == true)
                        round(
                            Symbols.language_rounded,
                            site,
                            () => unawaited(launchUrl(Uri.parse(site),
                                mode: LaunchMode.externalApplication))),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
