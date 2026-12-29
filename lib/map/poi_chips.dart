/// The pictures of places: chips as shapes the map colours itself, and the
/// large one of a chosen place. Names (a-food, a-shop, …) match the styles.
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'carto/carto_palette.dart';
import 'gl/gl.dart' show VmapImage;
import 'sights.dart' show decodePhoto, drawRound;

/// Side of the round pictures that are no chips, in pixels.
const double kChipSrc = 192;

/// Side of a chip on the screen; the disc fills most of it.
const double kChipSide = 28;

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
  _ChipSpec('a-hospital', Symbols.local_hospital_rounded),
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
  _ChipSpec('a-star', Symbols.things_to_do_rounded),
  _ChipSpec('a-museum', Symbols.museum_rounded),
  _ChipSpec('a-theatre', Symbols.theater_comedy_rounded),
  _ChipSpec('a-cinema', Symbols.movie_rounded),
  _ChipSpec('a-castle', Symbols.castle_rounded),
  _ChipSpec('s-play', Symbols.playground_rounded),
  _ChipSpec('s-soccer', Symbols.sports_soccer_rounded),
  _ChipSpec('s-tennis', Symbols.sports_tennis_rounded),
  _ChipSpec('s-basket', Symbols.sports_basketball_rounded),
  _ChipSpec('s-sport', Symbols.sports_and_outdoors_rounded),
  _ChipSpec('s-water', Symbols.water_drop_rounded),
  _ChipSpec('s-bike', Symbols.pedal_bike_rounded),
  _ChipSpec('s-pool', Symbols.pool_rounded),
  _ChipSpec('s-wc', Symbols.wc_rounded),
  _ChipSpec('s-monument', Symbols.things_to_do_rounded),
  _ChipSpec('s-grave', Symbols.deceased_rounded),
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
        Color.lerp(color, Colors.white, 0.26)!,
        Color.lerp(color, Colors.black, 0.3)!,
      ]),
  );
  if (picture != null) {
    drawRound(c, picture, at, r - 7);
    picture.dispose();
  } else {
    final ink = dark ? Color.lerp(color, Colors.black, 0.78)! : Colors.white;
    chip == 'a-hospital'
        ? _letterH(c, at, 104, ink)
        : _glyph(c, at, chipGlyph(chip), chip == 'a-poi' ? 60 : 104, ink);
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

/// A playground slide, bolder than any font glyph, [size] as for a glyph.
/// The letters WC, known everywhere, [size] as for a glyph.
void drawWc(Canvas c, Offset at, double size, Color color) {
  final p = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: 'WC',
      style: TextStyle(fontSize: size * 0.56, height: 1, fontWeight: FontWeight.w900, color: color, letterSpacing: -size * 0.02),
    ),
  )..layout();
  p.paint(c, at - Offset(p.width / 2, p.height / 2));
}

void drawSlide(Canvas c, Offset at, double size, Color color) {
  final k = size * 0.9;
  Paint pen(double w) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = w * k
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  Offset o(double x, double y) => at + Offset(x * k, y * k);
  final rail = pen(0.075), rung = pen(0.06);
  c
    ..drawLine(o(-0.36, 0.40), o(-0.36, -0.34), rail)
    ..drawLine(o(-0.14, 0.40), o(-0.14, -0.34), rail)
    ..drawLine(o(-0.36, 0.20), o(-0.14, 0.20), rung)
    ..drawLine(o(-0.36, 0.0), o(-0.14, 0.0), rung)
    ..drawLine(o(-0.36, -0.18), o(-0.14, -0.18), rung)
    ..drawLine(o(-0.40, -0.34), o(-0.06, -0.34), rail);
  final a = o(-0.06, -0.34), b = o(0.10, 0.40), e = o(0.44, 0.36);
  c.drawPath(Path()..moveTo(a.dx, a.dy)..quadraticBezierTo(b.dx, b.dy, e.dx, e.dy), pen(0.094));
}

/// The H of a hospital, [size] as for a glyph.
void _letterH(Canvas c, Offset at, double size, Color color) {
  final h = size * 0.78, w = size * 0.66, bar = size * 0.19;
  final p = Paint()..color = color;
  final r = Radius.circular(bar * 0.22);
  final box = Rect.fromCenter(center: at, width: w, height: h);
  c
    ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(box.left, box.top, bar, h), r), p)
    ..drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(box.right - bar, box.top, bar, h), r), p)
    ..drawRect(Rect.fromCenter(center: at, width: w - bar, height: bar), p);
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

Future<Map<String, VmapImage>>? _made;

/// The same shapes serve every theme.
Future<Map<String, VmapImage>> chipImages() => _made ??= _drawChips();

/// Pixels of a stored shape to a logical pixel, and how much finer the
/// drawing it is measured on.
const int _dots = 3, _fine = 3;

/// The chips as shapes, not pictures: each pixel says how far the edge is,
/// so a chip is sharp at any size and between pixels, like a letter. The
/// disc is ink, the glyph a gap in it that the dark rim colour fills.
Future<Map<String, VmapImage>> _drawChips() async {
  const fine = kChipSide * _dots * _fine;
  final names = [for (final s in _kChips) s.name];
  final masks = <Uint8List>[];
  for (final name in names) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    const mid = Offset(fine / 2, fine / 2), white = Color(0xFFFFFFFF);
    name == 'a-hospital'
        ? _letterH(c, mid, fine * 0.56, white)
        : name == 's-play'
        ? drawSlide(c, mid, fine * 0.8, white)
        : name == 's-wc'
        ? drawWc(c, mid, fine * 0.8, white)
        : _glyph(c, mid, chipGlyph(name),
            fine * (name == 'a-poi' ? 0.32 : name.startsWith('s-') ? 0.8 : 0.56), white);
    final picture = rec.endRecording();
    final image = await picture.toImage(fine.toInt(), fine.toInt());
    final data = await image.toByteData();
    masks.add(Uint8List.sublistView(data!));
    picture.dispose();
    image.dispose();
  }
  final bare = [for (final n in names) n.startsWith('s-')];
  final fields = await Isolate.run(() => [for (final (i, m) in masks.indexed) chipField(m, bare: bare[i])]);
  final side = kChipSide.toInt() * _dots;
  final out = <String, VmapImage>{};
  for (final (n, name) in names.indexed) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(fields[n], side, side, ui.PixelFormat.rgba8888, done.complete);
    out[name] = VmapImage(await done.future, pixelRatio: _dots.toDouble(), sdf: true);
  }
  return out;
}

/// The distance field of a chip whose glyph is the white of [mask]: three
/// quarters at the edge, an eighth more for each logical pixel inside.
/// With [bare] the glyph itself is the ink, without a disc.
Uint8List chipField(Uint8List mask, {bool bare = false}) {
  final side = kChipSide.toInt() * _dots, big = side * _fine;
  const per = _dots * _fine;
  final to = _distances(mask, big, inside: false), out = _distances(mask, big, inside: true);
  final px = Uint8List(side * side * 4);
  const mid = kChipSide / 2, r = kChipSide * 0.42;
  for (var y = 0; y < side; y++) {
    for (var x = 0; x < side; x++) {
      final at = (y * _fine + _fine ~/ 2) * big + x * _fine + _fine ~/ 2;
      final dx = (x + 0.5) / _dots - mid, dy = (y + 0.5) / _dots - mid;
      final disc = r - math.sqrt(dx * dx + dy * dy);
      final glyph = (math.sqrt(out[at]) - math.sqrt(to[at])) / per;
      if (bare) {
        px.fillRange((y * side + x) * 4, (y * side + x) * 4 + 4, ((0.75 + glyph / 8) * 255).round().clamp(0, 255));
        continue;
      }
      var d = math.min(disc, -glyph);
      // Deep inside a glyph the rim colour still has to reach.
      if (disc > 0) d = math.max(d, -0.9);
      final a = ((0.75 + d / 8) * 255).round().clamp(0, 255);
      px.fillRange((y * side + x) * 4, (y * side + x) * 4 + 4, a);
    }
  }
  return px;
}

/// Squared distance of every pixel to the nearest one in the glyph, or with
/// [inside] to the nearest one out of it.
Float64List _distances(Uint8List mask, int n, {required bool inside}) {
  const far = 1e9;
  final d = Float64List(n * n);
  for (var i = 0; i < n * n; i++) {
    d[i] = (mask[i * 4 + 3] > 127) != inside ? 0 : far;
  }
  final f = Float64List(n), z = Float64List(n + 1), v = Int32List(n);
  void pass(int start, int step) {
    for (var q = 0; q < n; q++) {
      f[q] = d[start + q * step];
    }
    var k = 0;
    v[0] = 0;
    z[0] = -far;
    z[1] = far;
    for (var q = 1; q < n; q++) {
      double cross() => (f[q] + q * q - f[v[k]] - v[k] * v[k]) / (2 * q - 2 * v[k]);
      var s = cross();
      while (k > 0 && s <= z[k]) {
        k--;
        s = cross();
      }
      k++;
      v[k] = q;
      z[k] = s;
      z[k + 1] = far;
    }
    k = 0;
    for (var q = 0; q < n; q++) {
      while (z[k + 1] < q) {
        k++;
      }
      final a = q - v[k];
      d[start + q * step] = a * a + f[v[k]];
    }
  }

  for (var x = 0; x < n; x++) {
    pass(x, n);
  }
  for (var y = 0; y < n; y++) {
    pass(y * n, 1);
  }
  return d;
}
