/// Places of one kind found around me: on the map and in a list below it,
/// nearest first.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_state.dart';
import '../core/lux_theme.dart';
import '../places/nearby.dart';
import '../places/opening_hours.dart';
import '../places/place_hours.dart';
import '../places/place_media.dart';
import '../places/place_text.dart';
import 'kind_art.dart';
import 'widgets.dart';

class FoundList {
  const FoundList(this.kind, this.places);

  /// Key of [kNearby].
  final String kind;
  final List<LuxPlace> places;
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

class FoundSheet extends StatelessWidget {
  const FoundSheet({
    super.key,
    required this.list,
    required this.color,
    required this.onClose,
    required this.onOpen,
    required this.onRoute,
  });

  final FoundList list;

  /// The colour of this kind's chips on the map.
  final Color color;
  final VoidCallback onClose;
  final ValueChanged<LuxPlace> onOpen;
  final ValueChanged<LuxPlace> onRoute;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return DraggableScrollableSheet(
      initialChildSize: 0.46,
      minChildSize: 0.16,
      maxChildSize: 0.9,
      snap: true,
      snapSizes: const [0.16, 0.46, 0.9],
      builder: (context, scroll) => DecoratedBox(
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          boxShadow: const [
            BoxShadow(color: Color(0x59000000), blurRadius: 24, offset: Offset(0, -6)),
          ],
        ),
        child: CustomScrollView(
          controller: scroll,
          slivers: [
            SliverToBoxAdapter(child: _head(context, t)),
            SliverList.builder(
              itemCount: list.places.length,
              itemBuilder: (context, i) => _FoundRow(
                place: list.places[i],
                kind: list.kind,
                color: color,
                onOpen: onOpen,
                onRoute: onRoute,
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 16),
            ),
          ],
        ),
      ),
    );
  }

  Widget _head(BuildContext context, LuxTheme t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
        child: Column(
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: t.outline,
                borderRadius: BorderRadius.circular(2),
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
                        '${pt(list.kind)} · ${list.places.length}',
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
                  onPressed: onClose,
                  icon: Icon(Symbols.close_rounded, color: t.onBackground),
                ),
              ],
            ),
          ],
        ),
      );
}

class _FoundRow extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final st = context.read<AppState>();
    final tags = Nearby.tagsOf(place);
    final pictures = PlaceMedia.picturesOf(tags);
    final hours = openState(tags);
    final phone = tags['phone'] ?? tags['contact:phone'];
    final town = tags['addr:city'] ?? tags['addr:suburb'];
    final where = [
      if (place.subtitle.isNotEmpty) place.subtitle,
      ?town,
    ].join(' · ');
    final dist = place.distanceKm;

    Widget badge() => KindTile(kind, color: color, size: 72);

    return InkWell(
      onTap: () => onOpen(place),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                width: 72,
                height: 72,
                child: pictures.isEmpty
                    ? badge()
                    : Image.network(
                        pictures.first,
                        fit: BoxFit.cover,
                        cacheWidth: 216,
                        errorBuilder: (_, _, _) => badge(),
                      ),
              ),
            ),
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
                          place.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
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
                  if (where.isNotEmpty)
                    Text(
                      where,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: t.textMuted),
                    ),
                  if (hours != null)
                    Text(
                      hours.text,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: hours.open
                            ? const Color(0xFF3FB26A)
                            : const Color(0xFFE0A030),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: () => onRoute(place),
                        style: FilledButton.styleFrom(
                          backgroundColor: t.primary,
                          foregroundColor: t.onPrimary,
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        icon: const Icon(Symbols.directions_rounded, size: 18),
                        label: Text(pt('route')),
                      ),
                      if (phone != null) ...[
                        const SizedBox(width: 8),
                        IconButton.outlined(
                          tooltip: pt('call'),
                          onPressed: () => launchUrl(Uri(
                              scheme: 'tel',
                              path: phone.split(';').first.replaceAll(' ', ''))),
                          icon: Icon(Symbols.call_rounded,
                              size: 18, color: t.onBackground),
                        ),
                      ],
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
