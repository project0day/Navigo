/// POI chips: category-colored gradient discs drawn on a Flutter canvas at
/// style-load time and registered via addImage(). Names (a-food, a-shop, …)
/// match the icon-image expressions of the styles; colors come from
/// carto/carto_palette.dart so chips and their labels share one tone.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'carto/carto_palette.dart';
import 'sights.dart' show decodePhoto, drawRound;

/// Bitmap size of one chip.
///
/// MapLibre sizes a symbol as `image_px × icon-size`, so this canvas and the
/// docs' `icon-size` are two halves of one decision: the product sets the
/// on-screen size (and with it the collision box), the canvas only sets how
/// sharp that size is painted. v6.9.0: 192 × 0.30 ≈ 57.6 css px ≈ 158 device
/// px on a ×2.75 screen — still a slight downscale of the bitmap, which a
/// 144 px canvas could not have reached. Every dimension inside [_renderChip]
/// is relative to this constant, so it changes resolution, never layout.
const double kChipSrc = 192;

class _ChipSpec {
  const _ChipSpec(this.name, this.glyph);
  final String name;
  final IconData glyph;
}

const List<_ChipSpec> _kChips = [
  _ChipSpec('a-food', Symbols.restaurant_rounded),
  _ChipSpec('a-burger', Symbols.lunch_dining_rounded),
  _ChipSpec('a-bakery', Symbols.bakery_dining_rounded),
  _ChipSpec('a-cafe', Symbols.local_cafe_rounded),
  _ChipSpec('a-ice', Symbols.icecream_rounded),
  _ChipSpec('a-bar', Symbols.local_bar_rounded),
  _ChipSpec('a-shop', Symbols.shopping_bag_rounded),
  _ChipSpec('a-grocery', Symbols.shopping_cart_rounded),
  _ChipSpec('a-clothes', Symbols.checkroom_rounded),
  _ChipSpec('a-hair', Symbols.content_cut_rounded),
  _ChipSpec('a-books', Symbols.menu_book_rounded),
  _ChipSpec('a-flowers', Symbols.local_florist_rounded),
  _ChipSpec('a-health', Symbols.stethoscope_rounded),
  _ChipSpec('a-pharmacy', Symbols.pill_rounded),
  _ChipSpec('a-tooth', Symbols.dentistry_rounded),
  _ChipSpec('a-vet', Symbols.pets_rounded),
  _ChipSpec('a-bank', Symbols.account_balance_rounded),
  _ChipSpec('a-post', Symbols.mail_rounded),
  _ChipSpec('a-police', Symbols.local_police_rounded),
  _ChipSpec('a-fire', Symbols.local_fire_department_rounded),
  _ChipSpec('a-civic', Symbols.assured_workload_rounded),
  _ChipSpec('a-office', Symbols.business_center_rounded),
  _ChipSpec('a-school', Symbols.school_rounded),
  _ChipSpec('a-book', Symbols.local_library_rounded),
  _ChipSpec('a-star', Symbols.star_rounded),
  _ChipSpec('a-museum', Symbols.museum_rounded),
  _ChipSpec('a-theatre', Symbols.theater_comedy_rounded),
  _ChipSpec('a-cinema', Symbols.movie_rounded),
  _ChipSpec('a-castle', Symbols.castle_rounded),
  _ChipSpec('a-hotel', Symbols.hotel_rounded),
  _ChipSpec('a-parking', Symbols.local_parking_rounded),
  _ChipSpec('a-fuel', Symbols.local_gas_station_rounded),
  _ChipSpec('a-charge', Symbols.ev_station_rounded),
  _ChipSpec('a-garage', Symbols.directions_car_rounded),
  _ChipSpec('a-bike', Symbols.pedal_bike_rounded),
  _ChipSpec('a-worship', Symbols.church_rounded),
  _ChipSpec('a-sport', Symbols.sports_soccer_rounded),
  _ChipSpec('a-camp', Symbols.camping_rounded),
  _ChipSpec('a-toilets', Symbols.wc_rounded),
  _ChipSpec('a-info', Symbols.info_i_rounded),
  _ChipSpec('a-bus', Symbols.directions_bus_rounded),
  _ChipSpec('a-train', Symbols.train_rounded),
  _ChipSpec('a-tram', Symbols.tram_rounded),
  _ChipSpec('a-metro', Symbols.subway_rounded),
  _ChipSpec('a-plane', Symbols.flight_rounded),
  _ChipSpec('a-ferry', Symbols.directions_boat_rounded),
  _ChipSpec('a-park', Symbols.park_rounded),
  _ChipSpec('a-poi', Symbols.circle_rounded),
];

/// The glyph a chip wears.
IconData chipGlyph(String chip) => _kChips
    .firstWhere((s) => s.name == chip, orElse: () => _kChips.last)
    .glyph;

// ── Rendering ─────────────────────────────────────────────────────────────

final Map<String, Uint8List> _chipCache = {};

/// Bump when the chip artwork changes.
const _kChipRev = 5;

Future<Uint8List> _diskChip(_ChipSpec spec, bool dark, bool plain) async {
  File? f;
  try {
    final dir = Directory('${Directory.systemTemp.path}/chips$_kChipRev');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    f = File('${dir.path}/${spec.name.replaceAll(RegExp(r'[^a-z0-9-]'), '_')}_$dark${plain ? 'p' : ''}.png');
    if (f.existsSync()) {
      final b = await f.readAsBytes();
      if (b.length > 64) return b;
    }
  } catch (_) {}
  final b = await _renderChip(spec, dark, plain);
  try {
    await f?.writeAsBytes(b, flush: false);
  } catch (_) {}
  return b;
}

/// Draws one chip and returns PNG bytes for addImage(): a category-colored
/// gradient disc with a dark glyph on dark maps and a white glyph on light
/// ones.
Future<Uint8List> _renderChip(_ChipSpec spec, bool dark, bool plain) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final s = kChipSrc;
  final center = Offset(s / 2, s / 2);
  final r = s * 0.44;

  final color = chipColor(spec.name, dark: dark, plain: plain);
  final ring = dark ? const Color(0xFF1B2230) : Colors.white;
  final glyphColor = dark
      ? Color.lerp(color, Colors.black, 0.78)!
      : Colors.white;

  canvas.drawCircle(
    center + Offset(0, s * 0.017),
    r,
    Paint()
      ..color = Colors.black.withValues(alpha: dark ? 0.40 : 0.22)
      ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, s * 0.02),
  );
  canvas.drawCircle(center, r, Paint()..color = ring);
  final bodyR = r - s * 0.026;
  final body = Rect.fromCircle(center: center, radius: bodyR);
  canvas.drawCircle(
    center,
    bodyR,
    Paint()
      ..shader = ui.Gradient.linear(body.topCenter, body.bottomCenter, [
        Color.lerp(color, Colors.white, plain ? 0 : dark ? 0.16 : 0.12)!,
        Color.lerp(color, Colors.black, plain ? 0 : dark ? 0.14 : 0.10)!,
      ]),
  );

  _glyph(canvas, center, spec.glyph, s * (spec.name == 'a-poi' ? 0.32 : 0.56),
      glyphColor);

  final picture = recorder.endRecording();
  final img = await picture.toImage(s.toInt(), s.toInt());
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// Size of the picture of a chosen place, and the disc in it.
const Size kChosenSize = Size(200, 262);
const double kChosenDisc = 176;

/// The chosen place: its chip grown large, floating over a dot that stays
/// on the spot. The dot sits on the lower edge.
Future<Uint8List> chosenPng(String chip,
    {required bool dark, bool plain = false, Uint8List? photo}) async {
  final picture = photo == null ? null : await decodePhoto(photo);
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  final color = chipColor(chip, dark: dark, plain: plain);
  final rim = picture != null || !dark
      ? const Color(0xFFF6F9FD)
      : const Color(0xFF1B2230);
  final at = Offset(kChosenSize.width / 2, 98);
  const r = kChosenDisc / 2;
  final tail = Path()
    ..moveTo(at.dx - 17, at.dy + r - 5)
    ..quadraticBezierTo(at.dx - 5, at.dy + r + 6, at.dx, at.dy + r + 20)
    ..quadraticBezierTo(at.dx + 5, at.dy + r + 6, at.dx + 17, at.dy + r - 5)
    ..close();
  final body = Path.combine(PathOperation.union, tail,
      Path()..addOval(Rect.fromCircle(center: at, radius: r)));
  c.drawPath(
    body.shift(const Offset(0, 5)),
    Paint()
      ..color = Colors.black.withValues(alpha: dark ? 0.5 : 0.28)
      ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 6),
  );
  c.drawPath(body, Paint()..color = rim);
  c.drawCircle(
    at,
    r - 6,
    Paint()
      ..shader = ui.Gradient.linear(at.translate(0, -r), at.translate(0, r), [
        Color.lerp(color, Colors.white, 0.18)!,
        Color.lerp(color, Colors.black, 0.12)!,
      ]),
  );
  if (picture != null) {
    drawRound(c, picture, at, r - 7);
    picture.dispose();
  } else {
    _glyph(c, at, chipGlyph(chip), chip == 'a-poi' ? 60 : 104,
        dark ? Color.lerp(color, Colors.black, 0.78)! : Colors.white);
  }
  final dot = Offset(at.dx, kChosenSize.height - 13);
  c
    ..drawCircle(dot, 12, Paint()..color = rim)
    ..drawCircle(dot, 8, Paint()..color = color);
  final img = await rec
      .endRecording()
      .toImage(kChosenSize.width.toInt(), kChosenSize.height.toInt());
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return data!.buffer.asUint8List();
}

void _glyph(Canvas c, Offset at, IconData icon, double size, Color color) {
  final p = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontSize: size,
        height: 1,
        color: color,
        fontVariations: const [
          ui.FontVariation('FILL', 1),
          ui.FontVariation('wght', 500),
          ui.FontVariation('opsz', 24),
        ],
      ),
    ),
  )..layout();
  p.paint(c, at - Offset(p.width / 2, p.height / 2));
}

/// Badge color of a chip.
Color chipColor(String chip, {required bool dark, bool plain = false}) {
  final t = chipTone(chip, plain: plain);
  return Color(int.parse('FF${dark ? t.badgeNight : t.badgeDay}', radix: 16));
}

/// Three representative chip hues for the Settings theme previews.
List<Color> poiChipSwatches({required bool dark}) => [
  for (final s in [_kChips[0], _kChips[3], _kChips[5]])
    chipColor(s.name, dark: dark),
];

/// Registers all chips for the active basemap; every addImage is isolated.
/// [cacheId] keys the bitmap cache per basemap; [tag] is the basemap's own
/// image-id namespace (see chipTagFor).
Future<void> registerPoiChips(
  Future<void> Function(String name, Uint8List bytes) addImage,
  bool dark, {
  bool plain = false,
  String cacheId = '',
  String tag = '',
}) async {
  for (final spec in _kChips) {
    final key = '${spec.name}|$dark|$cacheId';
    try {
      final bytes = _chipCache[key] ??= await _diskChip(spec, dark, plain);
      await addImage('${spec.name}$tag', bytes);
    } catch (_) {
      // A missing chip degrades to a label-only POI — never fatal.
    }
  }
}
