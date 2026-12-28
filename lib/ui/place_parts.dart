/// Pieces of the place card: photos, the street window and opening hours.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:smooth_sheets/smooth_sheets.dart'
    show SheetController, SheetViewport;

import '../core/lux_theme.dart';
import '../places/opening_hours.dart';
import '../places/photo_cache.dart';
import '../places/place_hours.dart';
import '../places/place_text.dart';
import 'widgets.dart';

const _open = Color(0xFF1F9D57);
const _soon = Color(0xFFD9822B);
const _shut = Color(0xFFE5484D);

/// Shares of the screen: the card at rest and fully drawn out.
const kCardHalf = 0.54;

/// Street picture that belongs to the open card.
typedef StreetShot = ({String url, VoidCallback onTap});

/// The card with the street window riding on its upper edge.
class CardStage extends StatelessWidget {
  const CardStage({
    super.key,
    required this.sheet,
    required this.street,
    required this.child,
  });

  final SheetController sheet;
  final ValueNotifier<StreetShot?> street;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context).height;
    return Stack(
      fit: StackFit.expand,
      children: [
        SheetViewport(child: child),
        ListenableBuilder(
          listenable: Listenable.merge([sheet, street]),
          builder: (_, _) {
            final top = sheet.value ?? screen * kCardHalf;
            final fade =
                (1 - (top / screen - kCardHalf - 0.03) / 0.14).clamp(0.0, 1.0);
            return Positioned(
              left: 14,
              bottom: top + 14,
              child: IgnorePointer(
                ignoring: fade < 0.5,
                child: Opacity(
                  opacity: fade,
                  child: StreetWindow(shot: street.value),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class StreetWindow extends StatelessWidget {
  const StreetWindow({super.key, required this.shot});
  final StreetShot? shot;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final s = shot;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      transitionBuilder: (c, a) => FadeTransition(
        opacity: a,
        child: ScaleTransition(
          scale: Tween(begin: 0.92, end: 1.0)
              .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
          alignment: Alignment.bottomLeft,
          child: c,
        ),
      ),
      child: s == null
          ? const SizedBox.shrink()
          : Material(
              key: ValueKey(s.url),
              color: t.surface,
              elevation: 6,
              shadowColor: Colors.black54,
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: SizedBox(
                  width: 132,
                  height: 90,
                  child: PhotoTile(
                    url: s.url,
                    radius: 17,
                    onTap: s.onTap,
                    badge: pt('streetTile'),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Photos in one row; its place is taken while they are on the way.
class PhotoStrip extends StatelessWidget {
  const PhotoStrip({
    super.key,
    required this.photos,
    required this.loading,
    required this.onTap,
    this.onNearEnd,
  });

  final List<String> photos;
  final bool loading;
  final ValueChanged<String> onTap;
  final VoidCallback? onNearEnd;

  static const height = 120.0;

  @override
  Widget build(BuildContext context) {
    final waiting = loading ? (3 - photos.length).clamp(0, 3) : 0;
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: photos.isEmpty && waiting == 0
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 14),
              child: SizedBox(
                height: height,
                child: NotificationListener<ScrollUpdateNotification>(
                  onNotification: (n) {
                    if (n.metrics.extentAfter < 500) onNearEnd?.call();
                    return false;
                  },
                  child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  itemCount: photos.length + waiting,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => SizedBox(
                    width: photos.length == 1 && waiting == 0
                        ? MediaQuery.sizeOf(context).width - 36
                        : 160,
                    child: i < photos.length
                        ? PhotoTile(
                            key: ValueKey(photos[i]),
                            url: photos[i],
                            radius: 16,
                            onTap: () => onTap(photos[i]),
                          )
                        : const Shimmer(radius: 16),
                  ),
                )),
              ),
            ),
    );
  }
}

/// A small picture from the web, kept on the phone.
class CachedPicture extends StatefulWidget {
  const CachedPicture({
    super.key,
    required this.url,
    required this.width,
    required this.height,
    required this.fit,
  });

  final String url;
  final double width, height;
  final BoxFit fit;

  @override
  State<CachedPicture> createState() => _CachedPictureState();
}

class _CachedPictureState extends State<CachedPicture> {
  late Future<Uint8List?> _bytes = PhotoCache.I.get(widget.url);

  @override
  void didUpdateWidget(CachedPicture old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _bytes = PhotoCache.I.get(widget.url);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _bytes,
        builder: (_, snap) => snap.data == null
            ? const SizedBox.shrink()
            : Image.memory(
                snap.data!,
                width: widget.width,
                height: widget.height,
                fit: widget.fit,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
      );
}

class PhotoTile extends StatefulWidget {
  const PhotoTile({
    super.key,
    required this.url,
    required this.radius,
    required this.onTap,
    this.badge,
  });

  final String url;
  final double radius;
  final VoidCallback onTap;
  final String? badge;

  @override
  State<PhotoTile> createState() => _PhotoTileState();
}

class _PhotoTileState extends State<PhotoTile> {
  late final Future<Uint8List?> _bytes = PhotoCache.I.get(widget.url);

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return Material(
      color: luxThemeOf(context).surfaceAlt,
      borderRadius: BorderRadius.circular(widget.radius),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          FutureBuilder(
            future: _bytes,
            builder: (_, snap) => snap.data == null
                ? const SizedBox.shrink()
                : Image.memory(
                    snap.data!,
                    fit: BoxFit.cover,
                    // Decoding a full picture for a small tile costs frames.
                    cacheHeight: (PhotoStrip.height * 1.5 * ratio).round(),
                    frameBuilder: (_, child, frame, sync) => AnimatedOpacity(
                      opacity: sync || frame != null ? 1 : 0,
                      duration: const Duration(milliseconds: 260),
                      child: child,
                    ),
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
          ),
          if (widget.badge != null)
            Positioned(
              left: 7,
              bottom: 7,
              child: Container(
                padding: const EdgeInsets.fromLTRB(6, 4, 9, 4),
                decoration: BoxDecoration(
                  color: const Color(0xC710131A),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Symbols.threesixty_rounded,
                        size: 15, color: Colors.white),
                    const SizedBox(width: 4),
                    Text(
                      widget.badge!,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: widget.onTap),
            ),
          ),
        ],
      ),
    );
  }
}

/// A quiet placeholder with a light passing over it.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.radius});
  final double radius;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final light = Color.lerp(
        t.surfaceAlt, t.isDark ? Colors.white : t.surface, t.isDark ? .1 : .8)!;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final x = -2 + 4 * _c.value;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(x - 0.8, 0),
              end: Alignment(x + 0.8, 0),
              colors: [t.surfaceAlt, light, t.surfaceAlt],
            ),
          ),
        );
      },
    );
  }
}

/// One line about being open; with [trip] seconds it looks at the arrival.
class HoursLine extends StatelessWidget {
  const HoursLine({super.key, required this.hours, this.trip});
  final OpeningHours hours;
  final double? trip;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final now = DateTime.now();
    final s = hours.at(now);
    final left = s.change?.difference(now).inMinutes;
    final (Color color, String head, String tail) = hours.allDay
        ? (_open, pt('open24'), '')
        : s.open
            ? left != null && left < 60
                ? (_soon, pt('closesSoon'), pt('inMin', {'n': '${left + 1}'}))
                : (
                    _open,
                    pt('open'),
                    s.change == null
                        ? ''
                        : untilText(s.change!, now)
                  )
            : (
                hours.pauseAt(now) ? _soon : _shut,
                pt(hours.pauseAt(now) ? 'pause' : 'closed'),
                s.change == null ? '' : opensText(s.change!, now)
              );
    final warn = trip == null
        ? null
        : arrivalCheck(hours, now.add(Duration(seconds: trip!.round())));
    if (warn != null && s.open) {
      return _text(t, warn.kind == ArrivalKind.closed ? _shut : _soon,
          warn.text, '');
    }
    return _text(t, color, head, tail);
  }

  Widget _text(LuxTheme t, Color color, String head, String tail) => Text.rich(
        TextSpan(children: [
          TextSpan(
            text: head,
            style: TextStyle(color: color, fontWeight: FontWeight.w700),
          ),
          if (tail.isNotEmpty) TextSpan(text: ' · $tail'),
        ]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 14, height: 1.4, color: t.onBackground),
      );
}

/// The coming week with a bar for every day.
class HoursCard extends StatelessWidget {
  const HoursCard({super.key, required this.hours});
  final OpeningHours hours;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final h = hours;
    final now = DateTime.now();
    final all = [for (final d in h.week) ...d];
    final from = all.fold(8 * 60, (m, s) => s.$1 < m ? s.$1 : m);
    final to = all.fold(20 * 60, (m, s) => s.$2 > m ? s.$2 : m);
    final note = h.isHoliday(now)
        ? pt(h.knowsHolidays ? 'holidayHours' : 'holidayMaybe')
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Symbols.schedule_rounded, size: 20, color: t.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                pt('hours'),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: t.onBackground,
                ),
              ),
            ),
            if (h.allDay)
              Text(
                '24/7',
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700, color: _open),
              ),
          ],
        ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(note,
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: _soon)),
          ),
        if (!h.allDay) ...[
          const SizedBox(height: 8),
          for (var d = 0; d < 7; d++)
            _day(t, d, h.week[d], d == now.weekday - 1, from, to),
        ],
      ],
    );
  }

  Widget _day(LuxTheme t, int d, List<Span> spans, bool today, int from,
      int to) {
    final ink = today ? t.primary : t.onBackground;
    final style = TextStyle(
      fontSize: 14,
      height: 1.35,
      fontWeight: today ? FontWeight.w700 : FontWeight.w500,
      color: ink,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Container(
      constraints: const BoxConstraints(minHeight: 34),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: today ? t.primary.withValues(alpha: 0.12) : null,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 108,
            child: Text(pt('d$d'),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
          ),
          Expanded(
            child: SizedBox(
              height: 5,
              child: CustomPaint(
                painter: _DayBar(
                  spans,
                  from,
                  to,
                  back: t.onBackground.withValues(alpha: 0.09),
                  fore: today
                      ? t.primary
                      : t.onBackground.withValues(alpha: 0.38),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 104,
            child: Text(
              spans.isEmpty
                  ? pt('dayOff')
                  : spans
                      .map((s) => s.$1 == 0 && s.$2 == 1440
                          ? pt('allDay')
                          : '${OpeningHours.hhmm(s.$1)}–${OpeningHours.hhmm(s.$2)}')
                      .join('\n'),
              textAlign: TextAlign.right,
              style: spans.isEmpty
                  ? style.copyWith(color: today ? _shut : t.textMuted)
                  : style,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayBar extends CustomPainter {
  _DayBar(this.spans, this.from, this.to,
      {required this.back, required this.fore});
  final List<Span> spans;
  final int from, to;
  final Color back, fore;

  @override
  void paint(Canvas canvas, Size size) {
    void bar(double a, double b, Color c) => canvas.drawRRect(
          RRect.fromLTRBR(a, 0, b, size.height, const Radius.circular(3)),
          Paint()..color = c,
        );
    bar(0, size.width, back);
    if (to <= from) return;
    double x(int m) => (m - from) / (to - from) * size.width;
    for (final (a, b) in spans) {
      bar(x(a), x(b), fore);
    }
  }

  @override
  bool shouldRepaint(_DayBar o) =>
      o.spans != spans || o.from != from || o.to != to || o.fore != fore || o.back != back;
}

/// Closing time against the arrival, for the route cards and guidance.
class ArrivalNote extends StatelessWidget {
  const ArrivalNote({
    super.key,
    required this.hours,
    required this.arrival,
    this.floating = false,
  });

  final OpeningHours? hours;
  final DateTime arrival;

  /// Over the map only what spoils the trip is shown.
  final bool floating;

  @override
  Widget build(BuildContext context) {
    final h = hours;
    final c = h == null ? null : arrivalCheck(h, arrival);
    if (c == null || (floating && c.kind == ArrivalKind.opens)) {
      return const SizedBox.shrink();
    }
    final t = luxThemeOf(context);
    final color = switch (c.kind) {
      ArrivalKind.opens => _open,
      ArrivalKind.tight => _soon,
      ArrivalKind.closed => _shut,
    };
    final tint = color.withValues(alpha: 0.13);
    return Container(
      margin: EdgeInsets.only(top: floating ? 8 : 0, bottom: floating ? 0 : 10),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      decoration: BoxDecoration(
        color: floating ? Color.alphaBlend(tint, t.surface) : tint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: floating ? MainAxisSize.min : MainAxisSize.max,
        children: [
          Icon(Symbols.schedule_rounded, size: 20, color: color),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              c.text,
              style: TextStyle(
                fontSize: 14,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: t.onBackground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PillAction extends StatelessWidget {
  const PillAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Set when the action is in effect.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final c = color ?? t.primary;
    return Pressable(child: Material(
      color: color?.withValues(alpha: 0.14) ?? t.surface,
      shape: StadiumBorder(
        side: BorderSide(
          color: color ?? t.onBackground.withValues(alpha: 0.13),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15),
          child: Row(
            children: [
              Icon(icon, size: 19, color: c, fill: color == null ? 0 : 1),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: t.onBackground,
                ),
              ),
            ],
          ),
        ),
      ),
    ));
  }
}
