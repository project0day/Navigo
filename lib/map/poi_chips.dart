/// POI chips: category-colored gradient discs drawn on a Flutter canvas at
/// style-load time and registered via addImage(). Names (a-food, a-shop, …)
/// match the icon-image expressions of the styles; colors come from
/// carto/carto_palette.dart so chips and their labels share one tone.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'sprites.dart';
import 'carto/carto_palette.dart';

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

// ── Category palette ──────────────────────────────────────────
const Color _kOrange = Color(0xFFF28322);
const Color _kPink = Color(0xFFE0517E);
const Color _kRed = Color(0xFFE2484F);
const Color _kBlue = Color(0xFF4C84E0);
const Color _kGray = Color(0xFF8E97A3);
const Color _kTeal = Color(0xFF1FBFD8);
const Color _kBrown = Color(0xFF8A6F5C);
const Color _kGreen = Color(0xFF3FAE54);
const Color _kPurple = Color(0xFFA06BE8);

const Color _kOrangeD = Color(0xFFF6883C);
const Color _kPinkD = Color(0xFFE180C5);
const Color _kRedD = Color(0xFFF3757C);
const Color _kBlueD = Color(0xFF65A1FD);
const Color _kGrayD = Color(0xFF9BA7B5);
const Color _kTealD = Color(0xFF16B7D3);
const Color _kBrownD = Color(0xFFB09A88);
const Color _kGreenD = Color(0xFF3BB183);
const Color _kPurpleD = Color(0xFFA992FE);

class _ChipSpec {
  const _ChipSpec(this.name, this.glyph, this.light, this.dark);
  final String name;
  final Path Function() glyph;
  final Color light; // glyph color on the white chip
  final Color dark; // glyph color on the charcoal chip
}

const List<_ChipSpec> _kChips = [
  _ChipSpec('a-food', poiGlyphFood, _kOrange, _kOrangeD),
  _ChipSpec('a-cafe', poiGlyphCafe, _kOrange, _kOrangeD),
  _ChipSpec('a-bar', _gBar, _kOrange, _kOrangeD),
  _ChipSpec('a-shop', poiGlyphShop, _kPink, _kPinkD),
  _ChipSpec('a-health', poiGlyphHealth, _kRed, _kRedD),
  _ChipSpec('a-bank', poiGlyphMoney, _kGray, _kGrayD),
  _ChipSpec('a-post', _gPost, _kGray, _kGrayD),
  _ChipSpec('a-civic', _gCivic, _kBlue, _kBlueD),
  _ChipSpec('a-office', poiGlyphWork, _kGray, _kGrayD),
  _ChipSpec('a-school', _gSchool, _kBlue, _kBlueD),
  _ChipSpec('a-book', _gBook, _kBlue, _kBlueD),
  _ChipSpec('a-star', poiGlyphStar, _kPurple, _kPurpleD),
  _ChipSpec('a-hotel', poiGlyphHotel, _kTeal, _kTealD),
  _ChipSpec('a-parking', poiGlyphParking, _kBlue, _kBlueD),
  _ChipSpec('a-fuel', poiGlyphFuel, _kGray, _kGrayD),
  _ChipSpec('a-bike', _gBike, _kBlue, _kBlueD),
  _ChipSpec('a-worship', _gWorship, _kBrown, _kBrownD),
  _ChipSpec('a-sport', _gSport, _kGreen, _kGreenD),
  _ChipSpec('a-camp', _gCamp, _kGreen, _kGreenD),
  _ChipSpec('a-info', _gInfo, _kGray, _kGrayD),
  _ChipSpec('a-bus', poiGlyphBus, _kBlue, _kBlueD),
  _ChipSpec('a-train', _gTrain, _kBlue, _kBlueD),
  _ChipSpec('a-plane', _gPlane, _kBlue, _kBlueD),
  _ChipSpec('a-ferry', _gFerry, _kBlue, _kBlueD),
  _ChipSpec('a-park', _gTree, _kGreen, _kGreenD),
  _ChipSpec('a-poi', _gPoi, _kGray, _kGrayD),
];

// ── Extra glyphs (24×24 design box) that sprites.dart does not have ───────

Path _gBar() => Path()
  ..moveTo(7, 2)
  ..lineTo(17, 2)
  ..cubicTo(17, 7.4, 15, 10.4, 13, 11.2)
  ..lineTo(13, 20)
  ..lineTo(16, 20)
  ..lineTo(16, 22)
  ..lineTo(8, 22)
  ..lineTo(8, 20)
  ..lineTo(11, 20)
  ..lineTo(11, 11.2)
  ..cubicTo(9, 10.4, 7, 7.4, 7, 2)
  ..close()
  ..moveTo(9.3, 4)
  ..cubicTo(9.5, 6.8, 10.6, 8.6, 12, 9.2)
  ..cubicTo(13.4, 8.6, 14.5, 6.8, 14.7, 4)
  ..close();

Path _gPost() => Path()
  ..fillType = PathFillType.evenOdd
  ..moveTo(3, 5)
  ..lineTo(21, 5)
  ..lineTo(21, 19)
  ..lineTo(3, 19)
  ..close()
  ..moveTo(5.1, 7)
  ..lineTo(12, 12.4)
  ..lineTo(18.9, 7)
  ..close();

Path _gCivic() => Path()
  ..moveTo(12, 2)
  ..lineTo(14, 4.5)
  ..lineTo(10, 4.5)
  ..close()
  ..moveTo(11.2, 5.5)
  ..lineTo(12.8, 5.5)
  ..lineTo(12.8, 8)
  ..lineTo(11.2, 8)
  ..close()
  ..moveTo(5, 9)
  ..lineTo(19, 9)
  ..lineTo(19, 21)
  ..lineTo(14.5, 21)
  ..lineTo(14.5, 15)
  ..lineTo(9.5, 15)
  ..lineTo(9.5, 21)
  ..lineTo(5, 21)
  ..close();

Path _gSchool() => Path()
  ..moveTo(12, 3)
  ..lineTo(22.5, 8)
  ..lineTo(12, 13)
  ..lineTo(1.5, 8)
  ..close()
  ..moveTo(6, 10.6)
  ..lineTo(6, 15)
  ..cubicTo(6, 16.8, 8.7, 18.2, 12, 18.2)
  ..cubicTo(15.3, 18.2, 18, 16.8, 18, 15)
  ..lineTo(18, 10.6)
  ..lineTo(12, 13.5)
  ..close()
  ..moveTo(20.6, 9.4)
  ..lineTo(21.6, 9.9)
  ..lineTo(21.6, 15.4)
  ..lineTo(20.6, 15.4)
  ..close();

Path _gBook() => Path()
  ..moveTo(12, 5.2)
  ..cubicTo(10, 3.7, 7.2, 3, 4, 3)
  ..lineTo(3, 3)
  ..lineTo(3, 19)
  ..lineTo(4, 19)
  ..cubicTo(7.2, 19, 10, 19.7, 12, 21.2)
  ..cubicTo(14, 19.7, 16.8, 19, 20, 19)
  ..lineTo(21, 19)
  ..lineTo(21, 3)
  ..lineTo(20, 3)
  ..cubicTo(16.8, 3, 14, 3.7, 12, 5.2)
  ..close()
  ..moveTo(12, 7.2)
  ..cubicTo(13.6, 6.2, 15.6, 5.6, 19, 5.1)
  ..lineTo(19, 16.9)
  ..cubicTo(16, 17.2, 13.7, 17.9, 12, 19)
  ..close();

Path _gWorship() => Path()
  // cross
  ..moveTo(11, 1.5)
  ..lineTo(13, 1.5)
  ..lineTo(13, 4.5)
  ..lineTo(15.5, 4.5)
  ..lineTo(15.5, 6.5)
  ..lineTo(13, 6.5)
  ..lineTo(13, 9)
  ..lineTo(11, 9)
  ..lineTo(11, 6.5)
  ..lineTo(8.5, 6.5)
  ..lineTo(8.5, 4.5)
  ..lineTo(11, 4.5)
  ..close()
  // chapel body
  ..moveTo(12, 10.5)
  ..lineTo(18, 14.6)
  ..lineTo(18, 21)
  ..lineTo(6, 21)
  ..lineTo(6, 14.6)
  ..close();

Path _gSport() => Path()
  // trophy: cup + handles + stem + base (emoji_events silhouette)
  ..moveTo(7, 3)
  ..lineTo(17, 3)
  ..lineTo(17, 4.6)
  ..lineTo(20, 4.6)
  ..lineTo(20, 7.6)
  ..cubicTo(20, 9.9, 18.3, 11.8, 16.1, 12.3)
  ..cubicTo(15.6, 13.4, 14.7, 14.3, 13, 14.8)
  ..lineTo(13, 17)
  ..lineTo(16, 17)
  ..lineTo(16, 20)
  ..lineTo(8, 20)
  ..lineTo(8, 17)
  ..lineTo(11, 17)
  ..lineTo(11, 14.8)
  ..cubicTo(9.3, 14.3, 8.4, 13.4, 7.9, 12.3)
  ..cubicTo(5.7, 11.8, 4, 9.9, 4, 7.6)
  ..lineTo(4, 4.6)
  ..lineTo(7, 4.6)
  ..close()
  ..moveTo(7, 6.6)
  ..lineTo(6, 6.6)
  ..lineTo(6, 7.6)
  ..cubicTo(6, 8.7, 6.7, 9.7, 7.7, 10.1)
  ..cubicTo(7.3, 9.1, 7, 7.9, 7, 6.6)
  ..close()
  ..moveTo(17, 6.6)
  ..cubicTo(17, 7.9, 16.7, 9.1, 16.3, 10.1)
  ..cubicTo(17.3, 9.7, 18, 8.7, 18, 7.6)
  ..lineTo(18, 6.6)
  ..close();

Path _gCamp() => Path()
  ..moveTo(12, 3)
  ..lineTo(22, 20.5)
  ..lineTo(13.4, 20.5)
  ..lineTo(12, 16.5)
  ..lineTo(10.6, 20.5)
  ..lineTo(2, 20.5)
  ..close();

Path _gBike() {
  Path bar(double x1, double y1, double x2, double y2) {
    final d = Offset(x2 - x1, y2 - y1), n = Offset(-d.dy, d.dx) / d.distance * 0.8;
    final a = Offset(x1, y1), b = Offset(x2, y2);
    return Path()..addPolygon([a + n, b + n, b - n, a - n], true);
  }

  Path wheel(double x) => Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: Offset(x, 15.2), radius: 4.4)),
      Path()..addOval(Rect.fromCircle(center: Offset(x, 15.2), radius: 2.8)));
  return [
    wheel(18.2),
    bar(5.8, 15.2, 9, 8.6),
    bar(9, 8.6, 15.8, 8.6),
    bar(9, 8.6, 11.8, 15.2),
    bar(5.8, 15.2, 11.8, 15.2),
    bar(11.8, 15.2, 15.8, 8.6),
    bar(14.8, 5.6, 18.2, 15.2),
    bar(14.6, 5.6, 17.6, 5.6),
    bar(7.2, 7.8, 10.6, 7.8),
  ].fold(wheel(5.8), (a, b) => Path.combine(PathOperation.union, a, b));
}

Path _gInfo() => Path()
  ..addOval(Rect.fromCircle(center: Offset(12, 5.4), radius: 1.9))
  ..moveTo(10.4, 9.5)
  ..lineTo(13.6, 9.5)
  ..lineTo(13.6, 19)
  ..lineTo(10.4, 19)
  ..close();

Path _gTrain() => Path()
  ..fillType = PathFillType.evenOdd
  ..moveTo(6, 2)
  ..lineTo(18, 2)
  ..cubicTo(19.7, 2, 21, 3.3, 21, 5)
  ..lineTo(21, 15)
  ..cubicTo(21, 16.7, 19.7, 18, 18, 18)
  ..lineTo(6, 18)
  ..cubicTo(4.3, 18, 3, 16.7, 3, 15)
  ..lineTo(3, 5)
  ..cubicTo(3, 3.3, 4.3, 2, 6, 2)
  ..close()
  ..moveTo(5.5, 4.6)
  ..lineTo(5.5, 10.4)
  ..lineTo(18.5, 10.4)
  ..lineTo(18.5, 4.6)
  ..close()
  ..moveTo(5.6, 19.4)
  ..lineTo(3.4, 22.6)
  ..lineTo(5.6, 22.6)
  ..lineTo(7.8, 19.4)
  ..close()
  ..moveTo(16.2, 19.4)
  ..lineTo(18.4, 22.6)
  ..lineTo(20.6, 22.6)
  ..lineTo(18.4, 19.4)
  ..close();

Path _gPlane() => Path()
  ..moveTo(21.5, 15.5)
  ..lineTo(13.5, 11)
  ..lineTo(13.5, 3.5)
  ..cubicTo(13.5, 2.67, 12.83, 2, 12, 2)
  ..cubicTo(11.17, 2, 10.5, 2.67, 10.5, 3.5)
  ..lineTo(10.5, 11)
  ..lineTo(2.5, 15.5)
  ..lineTo(2.5, 17.5)
  ..lineTo(10.5, 15)
  ..lineTo(10.5, 20.5)
  ..lineTo(8.5, 22)
  ..lineTo(8.5, 23.5)
  ..lineTo(12, 22.5)
  ..lineTo(15.5, 23.5)
  ..lineTo(15.5, 22)
  ..lineTo(13.5, 20.5)
  ..lineTo(13.5, 15)
  ..lineTo(21.5, 17.5)
  ..close();

Path _gFerry() => Path()
  ..addOval(Rect.fromCircle(center: Offset(12, 5), radius: 2.6))
  ..moveTo(11, 9)
  ..lineTo(13, 9)
  ..lineTo(13, 19.4)
  ..lineTo(11, 19.4)
  ..close()
  ..moveTo(6, 12)
  ..lineTo(9, 12)
  ..lineTo(9, 14)
  ..lineTo(6, 14)
  ..close()
  ..moveTo(15, 12)
  ..lineTo(18, 12)
  ..lineTo(18, 14)
  ..lineTo(15, 14)
  ..close()
  ..moveTo(4.6, 17.2)
  ..cubicTo(5.6, 20.4, 8.4, 22.4, 12, 22.4)
  ..cubicTo(15.6, 22.4, 18.4, 20.4, 19.4, 17.2);

Path _gTree() => Path()
  ..moveTo(12, 2)
  ..lineTo(17.6, 10)
  ..lineTo(15.2, 10)
  ..lineTo(19.4, 16.2)
  ..lineTo(13.1, 16.2)
  ..lineTo(13.1, 22)
  ..lineTo(10.9, 22)
  ..lineTo(10.9, 16.2)
  ..lineTo(4.6, 16.2)
  ..lineTo(8.8, 10)
  ..lineTo(6.4, 10)
  ..close();

Path _gPoi() =>
    Path()..addOval(Rect.fromCircle(center: Offset(12, 12), radius: 5.4));

// ── Rendering ─────────────────────────────────────────────────────────────

final Map<String, Uint8List> _chipCache = {};

/// Bump when the chip artwork changes.
const _kChipRev = 4;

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

  final glyph = spec.glyph();
  final box = s * 0.52;
  final scale = box / 24;
  canvas.save();
  canvas.translate(center.dx - box / 2, center.dy - box / 2);
  canvas.scale(scale);
  canvas.drawPath(
    glyph,
    Paint()
      ..color = glyphColor
      ..style = PaintingStyle.fill,
  );
  canvas.restore();

  final picture = recorder.endRecording();
  final img = await picture.toImage(s.toInt(), s.toInt());
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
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
