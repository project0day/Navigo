/// Reviews and the food inspection in the place card.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../places/opinions.dart';
import '../places/place_text.dart';
import 'widgets.dart';

const _gold = Color(0xFFF5A623);

String _day(DateTime d) => '${d.day.toString().padLeft(2, '0')}.'
    '${d.month.toString().padLeft(2, '0')}.${d.year}';

class Stars extends StatelessWidget {
  const Stars(this.value, {super.key, this.size = 16});
  final double value;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 5; i++)
            Icon(
              value > i + 0.25 && value < i + 0.75
                  ? Symbols.star_half_rounded
                  : Symbols.star_rounded,
              size: size,
              fill: value >= i + 0.25 ? 1 : 0,
              color: value >= i + 0.25
                  ? _gold
                  : luxThemeOf(context).textMuted.withValues(alpha: 0.5),
            ),
        ],
      );
}

class HygieneRow extends StatelessWidget {
  const HygieneRow({super.key, required this.level, required this.at});
  final Hygiene level;
  final DateTime at;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final (icon, color) = switch (level) {
      Hygiene.excellent => (Symbols.verified_rounded, t.primary),
      Hygiene.good => (Symbols.check_circle_rounded, t.primary),
      Hygiene.improve => (Symbols.info_rounded, _gold),
      Hygiene.urgent => (Symbols.warning_rounded, const Color(0xFFE5484D)),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Icon(icon, size: 22, fill: 1, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pt('hyg_${level.name}'),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: t.onBackground,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  pt('hygSource', {'d': _day(at)}),
                  style: TextStyle(fontSize: 12, color: t.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ReviewsCard extends StatefulWidget {
  const ReviewsCard({super.key, required this.opinions});
  final Opinions opinions;

  @override
  State<ReviewsCard> createState() => _ReviewsCardState();
}

class _ReviewsCardState extends State<ReviewsCard> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final list = widget.opinions.reviews;
    final muted = TextStyle(fontSize: 12.5, color: t.textMuted);
    final said = [for (final r in list) if (r.text.isNotEmpty) r];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              widget.opinions.stars.toStringAsFixed(1),
              style: TextStyle(
                fontSize: 26,
                height: 1.1,
                fontWeight: FontWeight.w800,
                color: t.onBackground,
              ),
            ),
            const SizedBox(width: 10),
            Stars(widget.opinions.stars, size: 19),
            const SizedBox(width: 10),
            Expanded(
              child: Text(pt('reviewCount', {'n': '${list.length}'}),
                  style: muted),
            ),
          ],
        ),
        for (final r in _all ? said : said.take(2)) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  r.author.isEmpty ? pt('guest') : r.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: t.onBackground,
                  ),
                ),
              ),
              Stars(r.stars, size: 13),
              const SizedBox(width: 8),
              Text(_day(r.at), style: muted),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            r.text,
            maxLines: _all ? null : 4,
            overflow: _all ? null : TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, height: 1.35, color: t.onBackground),
          ),
        ],
        if (!_all && said.length > 2)
          TextButton(
            onPressed: () => setState(() => _all = true),
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            child: Text(pt('allReviews', {'n': '${said.length}'})),
          ),
        const SizedBox(height: 8),
        Text(pt('reviewSource'),
            style: TextStyle(fontSize: 11.5, color: t.textMuted)),
      ],
    );
  }
}
