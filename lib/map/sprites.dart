library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_state.dart';
import '../core/place_icons.dart';

/// v5.7: the moving marker canvas (glyph fills ~70% — the rest is halo +
/// shadow). The pins are 72×92 teardrops (~52 dp head, tip on the point).
const int kPuckSpriteSize = 88;
const int kPinSpriteW = 72;
const int kPinSpriteH = 92;

/// How much of the picture lies below the tip.
const double kPinTip = 10 / kPinSpriteH;

/// Draws one sprite and returns RGBA bytes for MapLibre.
Future<ui.Image> _render(int w, int h, void Function(Canvas, Size) draw) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  draw(canvas, Size(w.toDouble(), h.toDouble()));
  final picture = recorder.endRecording();
  return picture.toImage(w, h);
}

Future<Uint8List> _png(ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

Future<Uint8List> _renderPng(
  int w,
  int h,
  void Function(Canvas, Size) draw,
) async {
  final img = await _render(w, h, draw);
  return _png(img);
}

// ── 24×24 glyph paths (Material-style, hand-tuned) ────────────────────────
Path _gFood() => Path()
  ..moveTo(7, 2)
  ..lineTo(7, 10)
  ..cubicTo(7, 11.2, 8, 12, 9, 12)
  ..lineTo(9, 22)
  ..lineTo(11, 22)
  ..lineTo(11, 12)
  ..cubicTo(12, 12, 13, 11.2, 13, 10)
  ..lineTo(13, 2)
  ..lineTo(11.5, 2)
  ..lineTo(11.5, 8.5)
  ..lineTo(10.7, 8.5)
  ..lineTo(10.7, 2)
  ..lineTo(9.3, 2)
  ..lineTo(9.3, 8.5)
  ..lineTo(8.5, 8.5)
  ..close()
  ..moveTo(17.5, 2)
  ..cubicTo(15.8, 2, 15, 4.4, 15, 7)
  ..lineTo(15, 10)
  ..lineTo(17, 10)
  ..lineTo(17, 22)
  ..lineTo(19, 22)
  ..lineTo(19, 2)
  ..close();

Path _gCafe() => Path()
  ..moveTo(4, 4)
  ..lineTo(15, 4)
  ..lineTo(15, 12)
  ..cubicTo(15, 14.2, 13.2, 16, 11, 16)
  ..lineTo(8, 16)
  ..cubicTo(5.8, 16, 4, 14.2, 4, 12)
  ..close()
  ..moveTo(16.5, 6)
  ..lineTo(19, 6)
  ..cubicTo(20.4, 6, 21, 7, 21, 8.2)
  ..lineTo(21, 9.8)
  ..cubicTo(21, 11.6, 19.6, 13, 18, 13)
  ..lineTo(16.5, 13)
  ..lineTo(16.5, 11.2)
  ..lineTo(18, 11.2)
  ..cubicTo(18.6, 11.2, 19.2, 10.6, 19.2, 9.8)
  ..lineTo(19.2, 8.4)
  ..cubicTo(19.2, 7.9, 18.9, 7.7, 18.4, 7.7)
  ..lineTo(16.5, 7.7)
  ..close()
  ..moveTo(3, 18.5)
  ..lineTo(19, 18.5)
  ..lineTo(19, 20.5)
  ..lineTo(3, 20.5)
  ..close();

Path _gShop() => Path()
  ..moveTo(6, 7)
  ..cubicTo(6, 4.2, 7.8, 2.5, 12, 2.5)
  ..cubicTo(16.2, 2.5, 18, 4.2, 18, 7)
  ..lineTo(18, 8.5)
  ..lineTo(21, 8.5)
  ..lineTo(20, 21)
  ..lineTo(4, 21)
  ..lineTo(3, 8.5)
  ..lineTo(6, 8.5)
  ..close()
  ..moveTo(8, 8.5)
  ..lineTo(16, 8.5)
  ..lineTo(16, 7)
  ..cubicTo(16, 5.2, 14.8, 4.4, 12, 4.4)
  ..cubicTo(9.2, 4.4, 8, 5.2, 8, 7)
  ..close();

Path _gMarket() => Path()
  ..moveTo(4, 4)
  ..lineTo(20, 4)
  ..lineTo(20, 10)
  ..cubicTo(20, 11.1, 19.1, 12, 18, 12)
  ..lineTo(18, 20.5)
  ..lineTo(6, 20.5)
  ..lineTo(6, 12)
  ..cubicTo(4.9, 12, 4, 11.1, 4, 10)
  ..close()
  ..moveTo(10.9, 13.9)
  ..lineTo(13.1, 13.9)
  ..lineTo(13.1, 18.6)
  ..lineTo(10.9, 18.6)
  ..close();

Path _gFuel() => Path()
  ..moveTo(5, 3)
  ..lineTo(13, 3)
  ..cubicTo(14.1, 3, 15, 3.9, 15, 5)
  ..lineTo(15, 21)
  ..lineTo(3, 21)
  ..lineTo(3, 5)
  ..cubicTo(3, 3.9, 3.9, 3, 5, 3)
  ..close()
  ..moveTo(4.8, 5)
  ..lineTo(4.8, 10)
  ..lineTo(13.2, 10)
  ..lineTo(13.2, 5)
  ..close()
  ..moveTo(16, 8)
  ..lineTo(18.2, 6.2)
  ..cubicTo(19.3, 5.5, 20.6, 6.2, 20.6, 7.5)
  ..lineTo(20.6, 15.5)
  ..cubicTo(20.6, 16.6, 19.7, 17.5, 18.6, 17.5)
  ..lineTo(16.5, 17.5)
  ..lineTo(16.5, 15.6)
  ..lineTo(18.4, 15.6)
  ..cubicTo(18.6, 15.6, 18.8, 15.4, 18.8, 15.2)
  ..lineTo(18.8, 9.2)
  ..lineTo(16, 11.2)
  ..close();

Path _gParking() => Path()
  ..moveTo(8, 4)
  ..lineTo(13.2, 4)
  ..cubicTo(16.5, 4, 18.6, 6, 18.6, 9)
  ..cubicTo(18.6, 12, 16.5, 14, 13.2, 14)
  ..lineTo(11, 14)
  ..lineTo(11, 20)
  ..lineTo(8, 20)
  ..close()
  ..moveTo(11, 6.4)
  ..lineTo(11, 11.6)
  ..lineTo(12.9, 11.6)
  ..cubicTo(14.6, 11.6, 15.6, 10.6, 15.6, 9)
  ..cubicTo(15.6, 7.4, 14.6, 6.4, 12.9, 6.4)
  ..close();

Path _gBus() => Path()
  ..moveTo(5, 3)
  ..lineTo(19, 3)
  ..cubicTo(20.1, 3, 21, 3.9, 21, 5)
  ..lineTo(21, 16)
  ..cubicTo(21, 17, 20.4, 17.8, 19.5, 18.1)
  ..lineTo(19.5, 20)
  ..lineTo(16.8, 20)
  ..lineTo(16.8, 18.5)
  ..lineTo(7.2, 18.5)
  ..lineTo(7.2, 20)
  ..lineTo(4.5, 20)
  ..lineTo(4.5, 18.1)
  ..cubicTo(3.6, 17.8, 3, 17, 3, 16)
  ..lineTo(3, 5)
  ..cubicTo(3, 3.9, 3.9, 3, 5, 3)
  ..close()
  ..moveTo(5, 5.5)
  ..lineTo(5, 12)
  ..lineTo(19, 12)
  ..lineTo(19, 5.5)
  ..close()
  ..moveTo(6, 14)
  ..cubicTo(6.8, 14, 7.5, 14.7, 7.5, 15.5)
  ..cubicTo(7.5, 16.3, 6.8, 17, 6, 17)
  ..cubicTo(5.2, 17, 4.5, 16.3, 4.5, 15.5)
  ..cubicTo(4.5, 14.7, 5.2, 14, 6, 14)
  ..close()
  ..moveTo(18, 14)
  ..cubicTo(18.8, 14, 19.5, 14.7, 19.5, 15.5)
  ..cubicTo(19.5, 16.3, 18.8, 17, 18, 17)
  ..cubicTo(17.2, 17, 16.5, 16.3, 16.5, 15.5)
  ..cubicTo(16.5, 14.7, 17.2, 14, 18, 14)
  ..close();

Path _gHealth() => Path()
  ..moveTo(9.5, 3)
  ..lineTo(14.5, 3)
  ..lineTo(14.5, 9.5)
  ..lineTo(21, 9.5)
  ..lineTo(21, 14.5)
  ..lineTo(14.5, 14.5)
  ..lineTo(14.5, 21)
  ..lineTo(9.5, 21)
  ..lineTo(9.5, 14.5)
  ..lineTo(3, 14.5)
  ..lineTo(3, 9.5)
  ..lineTo(9.5, 9.5)
  ..close();

Path _gHotel() => Path()
  ..moveTo(3, 5)
  ..lineTo(5.6, 5)
  ..lineTo(5.6, 12.4)
  ..lineTo(18.4, 12.4)
  ..lineTo(18.4, 8)
  ..lineTo(21, 8)
  ..lineTo(21, 19)
  ..lineTo(18.4, 19)
  ..lineTo(18.4, 16.4)
  ..lineTo(5.6, 16.4)
  ..lineTo(5.6, 19)
  ..lineTo(3, 19)
  ..close()
  ..moveTo(7.2, 7.6)
  ..cubicTo(8.4, 7.6, 9.4, 8.5, 9.4, 9.8)
  ..cubicTo(9.4, 11, 8.4, 12, 7.2, 12)
  ..cubicTo(6, 12, 5, 11, 5, 9.8)
  ..cubicTo(5, 8.5, 6, 7.6, 7.2, 7.6)
  ..close();

Path _gStar() => Path()
  ..moveTo(12, 2.5)
  ..lineTo(14.9, 8.6)
  ..lineTo(21.5, 9.4)
  ..lineTo(16.6, 13.9)
  ..lineTo(17.9, 20.5)
  ..lineTo(12, 17.3)
  ..lineTo(6.1, 20.5)
  ..lineTo(7.4, 13.9)
  ..lineTo(2.5, 9.4)
  ..lineTo(9.1, 8.6)
  ..close();

Path _gMoney() => Path()
  ..moveTo(4, 5)
  ..lineTo(20, 5)
  ..cubicTo(20.6, 5, 21, 5.4, 21, 6)
  ..lineTo(21, 9.5)
  ..cubicTo(19.6, 9.5, 18.6, 10.6, 18.6, 12)
  ..cubicTo(18.6, 13.4, 19.6, 14.5, 21, 14.5)
  ..lineTo(21, 18)
  ..cubicTo(21, 18.6, 20.6, 19, 20, 19)
  ..lineTo(4, 19)
  ..cubicTo(3.4, 19, 3, 18.6, 3, 18)
  ..lineTo(3, 14.5)
  ..cubicTo(4.4, 14.5, 5.4, 13.4, 5.4, 12)
  ..cubicTo(5.4, 10.6, 4.4, 9.5, 3, 9.5)
  ..lineTo(3, 6)
  ..cubicTo(3, 5.4, 3.4, 5, 4, 5)
  ..close()
  ..moveTo(12, 8.4)
  ..cubicTo(10.4, 8.4, 9.4, 10, 9.4, 12)
  ..cubicTo(9.4, 14, 10.4, 15.6, 12, 15.6)
  ..cubicTo(13.6, 15.6, 14.6, 14, 14.6, 12)
  ..cubicTo(14.6, 10, 13.6, 8.4, 12, 8.4)
  ..close();

Path _gHouse() => Path()
  ..moveTo(12, 3)
  ..lineTo(21, 11)
  ..lineTo(18.5, 11)
  ..lineTo(18.5, 20.5)
  ..lineTo(13.5, 20.5)
  ..lineTo(13.5, 14.5)
  ..lineTo(10.5, 14.5)
  ..lineTo(10.5, 20.5)
  ..lineTo(5.5, 20.5)
  ..lineTo(5.5, 11)
  ..lineTo(3, 11)
  ..close();

Path _gWork() => Path()
  ..moveTo(9, 3)
  ..lineTo(15, 3)
  ..cubicTo(15.6, 3, 16, 3.4, 16, 4)
  ..lineTo(16, 6)
  ..lineTo(20, 6)
  ..cubicTo(20.6, 6, 21, 6.4, 21, 7)
  ..lineTo(21, 20)
  ..cubicTo(21, 20.6, 20.6, 21, 20, 21)
  ..lineTo(4, 21)
  ..cubicTo(3.4, 21, 3, 20.6, 3, 20)
  ..lineTo(3, 7)
  ..cubicTo(3, 6.4, 3.4, 6, 4, 6)
  ..lineTo(8, 6)
  ..lineTo(8, 4)
  ..cubicTo(8, 3.4, 8.4, 3, 9, 3)
  ..close()
  ..moveTo(9.8, 4.8)
  ..lineTo(9.8, 6)
  ..lineTo(14.2, 6)
  ..lineTo(14.2, 4.8)
  ..close()
  ..moveTo(10.9, 11)
  ..lineTo(10.9, 13)
  ..lineTo(13.1, 13)
  ..lineTo(13.1, 11)
  ..lineTo(10.9, 11)
  ..close();

// ── v5.7 premium teardrop pins ────────────────────────────────────────────

/// Round-headed marker: solid body, white rim, short tail whose tip lands
/// on the point (iconAnchor: bottom), soft ground shadow.
void _pinBody(Canvas c, double w, double h, Color base) {
  final cx = w / 2;
  const cy = 34.0;
  const r = 24.0;
  final tipY = h * (1 - kPinTip);
  final head = Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));
  final tail = Path()
    ..moveTo(cx - 11, cy + r - 6)
    ..quadraticBezierTo(cx - 3, tipY - 6, cx, tipY)
    ..quadraticBezierTo(cx + 3, tipY - 6, cx + 11, cy + r - 6)
    ..close();
  final body = Path.combine(PathOperation.union, head, tail);
  c.drawOval(
    Rect.fromCenter(center: Offset(cx, tipY + 2), width: 16, height: 6),
    Paint()
      ..color = Colors.black.withValues(alpha: 0.32)
      ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 2.5),
  );
  c.save();
  c.translate(0, 2.5);
  c.drawPath(
    body,
    Paint()
      ..color = Colors.black.withValues(alpha: 0.30)
      ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 4),
  );
  c.restore();
  c.drawPath(body, Paint()..color = Colors.white);
  final inner = Path()
    ..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r - 4));
  c.drawPath(
    inner,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(cx, cy - r),
        Offset(cx, cy + r),
        [Color.lerp(base, Colors.white, 0.12)!, Color.lerp(base, Colors.black, 0.2)!],
      ),
  );
  c.drawPath(
    Path.combine(
      PathOperation.intersect,
      inner,
      Path()..addOval(Rect.fromCenter(center: Offset(cx, cy - r * 0.62), width: r * 1.7, height: r * 1.1)),
    ),
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(cx, cy - r),
        Offset(cx, cy),
        [Colors.white.withValues(alpha: 0.18), Colors.white.withValues(alpha: 0)],
      ),
  );
}

void _iconGlyph(Canvas c, Offset center, IconData icon, double size,
    {Color color = Colors.white}) {
  final tp = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontSize: size,
        color: color,
        fontVariations: const [
          ui.FontVariation('FILL', 1),
          ui.FontVariation('wght', 500),
        ],
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(c, center - Offset(tp.width / 2, tp.height / 2));
}

const _stopIcons = {
  'stop': Symbols.flag_rounded,
  'fuel': Symbols.local_gas_station_rounded,
  'charging': Symbols.ev_station_rounded,
  'toilets': Symbols.wc_rounded,
  'cafe': Symbols.local_cafe_rounded,
  'restaurant': Symbols.restaurant_rounded,
  'supermarket': Symbols.shopping_cart_rounded,
  'pharmacy': Symbols.local_pharmacy_rounded,
  'parking': Symbols.local_parking_rounded,
};

/// The pin of a stop on the way, with what the place is.
String stopPin(LuxPlace p) {
  final k = switch (p.cls ?? '') {
    'fast_food' => 'restaurant',
    'charging_station' => 'charging',
    'convenience' => 'supermarket',
    final c => c,
  };
  return 'lux-pin-stop-${_stopIcons.containsKey(k) ? k : 'stop'}';
}

Future<Uint8List> _pinPng(Color base, {IconData? icon}) =>
    _renderPng(kPinSpriteW, kPinSpriteH, (c, s) {
      _pinBody(c, s.width, s.height, base);
      final head = Offset(s.width / 2, 34);
      if (icon != null) {
        _iconGlyph(c, head, icon, 27);
      } else {
        c.drawCircle(head, 7, Paint()..color = Colors.white);
      }
    });

Future<Uint8List> favPinPng(LuxPlace p) => _pinPng(
      kFavPinColors[p.colorIdx.clamp(0, kFavPinColors.length - 1)],
      icon: placeIcon(p.icon),
    );

/// The parked car: the own car of the road, grey and at rest.
Future<Uint8List> parkedCarPng() =>
    puckPng(PuckKind.car, const Color(0xFFB4BFD0), scale: 1.15);

/// "P · My car" over the parked car; the clear foot keeps it off the roof.
Future<Uint8List> carTagPng(String name, {double foot = 58}) {
  const k = 2.6;
  final text = TextPainter(
    textDirection: TextDirection.ltr,
    maxLines: 1,
    text: TextSpan(
      text: name,
      style: const TextStyle(
        fontFamily: 'Roboto',
        fontSize: 12.5 * k,
        fontWeight: FontWeight.w800,
        color: Color(0xFFEEF2F8),
      ),
    ),
  )..layout(maxWidth: 520);
  const p = 18 * k, gap = 6 * k, padX = 10 * k, padY = 6 * k;
  final w = padX * 2 + p + gap + text.width;
  final h = padY * 2 + p;
  const shadow = 10.0;
  return _renderPng((w + shadow * 2).ceil(), (h + shadow * 2 + foot).ceil(),
      (c, _) {
    final box = RRect.fromRectAndRadius(
        Rect.fromLTWH(shadow, shadow, w, h), const Radius.circular(13 * k));
    c.drawRRect(
      box.shift(const Offset(0, 4)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.4)
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 8),
    );
    c.drawRRect(box, Paint()..color = const Color(0xF00E1420));
    c.drawRRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = Colors.white.withValues(alpha: 0.18),
    );
    final sq = Rect.fromLTWH(shadow + padX, shadow + padY, p, p);
    c.drawRRect(RRect.fromRectAndRadius(sq, const Radius.circular(5 * k)),
        Paint()..color = const Color(0xFF1F6FEB));
    final letter = TextPainter(
      textDirection: TextDirection.ltr,
      text: const TextSpan(
        text: 'P',
        style: TextStyle(
            fontFamily: 'Roboto',
            fontSize: 11.5 * k,
            fontWeight: FontWeight.w900,
            color: Colors.white),
      ),
    )..layout();
    letter.paint(c, sq.center - Offset(letter.width / 2, letter.height / 2));
    text.paint(
        c, Offset(sq.right + gap, shadow + padY + (p - text.height) / 2));
    // A short stem points down at the car.
    final mid = shadow + w / 2;
    c.drawPath(
      Path()
        ..moveTo(mid - 7 * k / 2, shadow + h - 1)
        ..lineTo(mid + 7 * k / 2, shadow + h - 1)
        ..lineTo(mid, shadow + h + 5 * k)
        ..close(),
      Paint()..color = const Color(0xF00E1420),
    );
  });
}

/// The name of a saved place, drawn under its pin.
Future<Uint8List> favNamePng(String name, {required bool dark}) {
  TextPainter paint(Paint? edge) => TextPainter(
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        maxLines: 2,
        ellipsis: '…',
        text: TextSpan(
          text: name,
          style: TextStyle(
            fontSize: 30,
            height: 1.1,
            fontWeight: FontWeight.w700,
            foreground: edge ??
                (Paint()
                  ..color = dark ? Colors.white : const Color(0xFF1F2933)),
          ),
        ),
      )..layout(maxWidth: 300);
  final edge = paint(Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 6
    ..strokeJoin = StrokeJoin.round
    ..color = dark ? const Color(0xFF14181E) : Colors.white);
  final fill = paint(null);
  return _renderPng(fill.width.ceil() + 10, fill.height.ceil() + 8, (c, _) {
    edge.paint(c, const Offset(5, 3));
    fill.paint(c, const Offset(5, 3));
  });
}

/// Route origin: white disc with a coloured core, centred on the point.
Future<Uint8List> _startPng(Color base) => _renderPng(56, 56, (c, s) {
      final o = Offset(s.width / 2, s.height / 2);
      c.drawCircle(
        o.translate(0, 1.5),
        19,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.32)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 4),
      );
      c.drawCircle(
        o,
        28,
        Paint()
          ..shader = ui.Gradient.radial(o, 28,
              [base.withValues(alpha: 0.55), base.withValues(alpha: 0)], const [0.6, 1]),
      );
      c.drawCircle(o, 18, Paint()..color = Colors.white);
      c.drawCircle(
        o,
        13.5,
        Paint()
          ..shader = ui.Gradient.linear(o.translate(0, -13.5), o.translate(0, 13.5),
              [Color.lerp(base, Colors.white, 0.24)!, Color.lerp(base, Colors.black, 0.2)!]),
      );
      c.drawCircle(o, 5.5, Paint()..color = Colors.white);
    });

/// v5.8: fixed speed camera marker — a red disc with a white camera
/// silhouette. Reads instantly at navigation zooms and never collides with
/// the POI circles (bigger and red).
Future<Uint8List> _camPng() => _renderPng(40, 40, (c, s) {
  final center = Offset(s.width / 2, s.height / 2);
  const body = Color(0xFFD5452F);
  // Drop shadow + white halo + red disc.
  c.drawCircle(
    center.translate(0, 2.5),
    15,
    Paint()
      ..color = Colors.black.withValues(alpha: 0.3)
      ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 3),
  );
  c.drawCircle(center, 16, Paint()..color = Colors.white);
  c.drawCircle(center, 14, Paint()..color = body);
  // Camera body.
  c.translate(center.dx, center.dy);
  final rrect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(-9, -5.5, 18, 12),
    const Radius.circular(2.6),
  );
  c.drawRRect(rrect, Paint()..color = Colors.white);
  // Viewfinder hump.
  c.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(-3.4, -8, 6.8, 4),
      const Radius.circular(1.6),
    ),
    Paint()..color = Colors.white,
  );
  // Lens.
  c.drawCircle(const Offset(0, 0.5), 3.4, Paint()..color = body);
  c.drawCircle(const Offset(0, 0.5), 1.7, Paint()..color = Colors.white);
});

/// Registers every sprite MapLibre needs. Returns the list of names for
/// diagnostics.
///
/// v5 hardening: one failing addImage (duplicate name after a style
/// reload, transient platform error) used to abort the WHOLE loop — later
/// sprites (including the user puck and the pins) silently never got
/// registered and MapLibre rendered nothing where an icon was expected.
/// Every registration is isolated.
Future<List<String>> registerSprites(
  Future<void> Function(String, Uint8List) addImage,
  Color accent,
) async {
  final added = <String>[];
  final jobs = <Future<void>>[];
  Future<void> put(String name, Future<Uint8List> png) async {
    try {
      await addImage(name, await png);
      added.add(name);
    } catch (_) {
      // Already registered / transient — keep going.
    }
  }

  void add(String name, Future<Uint8List> png) => jobs.add(put(name, png));

  // v5.7: BIG premium teardrop pins for the route endpoints.
  add('lux-pin-start', _startPng(accent));
  add(
    'lux-pin-finish',
    _pinPng(const Color(0xFFE5484D), icon: Symbols.sports_score_rounded),
  );
  add('lux-pin-drop', _pinPng(accent));
  for (final e in _stopIcons.entries) {
    add('lux-pin-stop-${e.key}', _pinPng(const Color(0xFFF08C00), icon: e.value));
  }
  add(
    'lux-home',
    _pinPng(const Color(0xFF2E9E62), icon: Symbols.home_rounded),
  );
  add(
    'lux-work',
    _pinPng(const Color(0xFF8A5CF6), icon: Symbols.work_rounded),
  );
  // v5.8: fixed speed cameras from OSM — red badge with a camera glyph.
  add('lux-cam', _camPng());
  for (final kind in const [
    PuckKind.arrow,
    PuckKind.car,
    PuckKind.bike,
    PuckKind.person,
  ]) {
    add('lux-puck-${kind.name}', puckPng(kind, accent));
    add('nav-puck-${kind.name}', puckPng(kind, accent, scale: 1.7));
  }
  await Future.wait(jobs);
  return added;
}

/// 88 px canvas, glyph ~66 px, NO disc. Every marker is drawn with:
///   1. a soft black drop shadow (reads over any basemap),
///   2. a thick white halo stroke,
///   3. a premium gradient body.
/// The glyph points NORTH (MapLibre rotates the icon by the course bearing).
Future<Uint8List> puckPng(PuckKind kind, Color accent, {double scale = 1}) =>
    _renderPng((kPuckSpriteSize * scale).round(),
        (kPuckSpriteSize * scale).round(), (c, _) {
      c.scale(scale);
      final s = Size(kPuckSpriteSize.toDouble(), kPuckSpriteSize.toDouble());
      final center = Offset(s.width / 2, s.height / 2);
      c.translate(center.dx, center.dy);

      final light = Color.lerp(accent, Colors.white, 0.28)!;
      final dark = Color.lerp(accent, Colors.black, 0.24)!;
      Paint bodyPaint(Rect rect) => Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, rect.top),
          Offset(0, rect.bottom),
          [light, dark],
        );

      /// Three-pass rendering: shadow → white halo → gradient body.
      void paintGlyph({required void Function(Paint) draw, Rect? bodyRect}) {
        // 1. Drop shadow.
        c.save();
        c.translate(0, 3);
        draw(
          Paint()
            ..color = Colors.black.withValues(alpha: 0.28)
            ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 5),
        );
        c.restore();
        // 2. White halo.
        final halo = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5.6
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round;
        draw(halo);
        // 3. Gradient body (stroke for open frame glyphs).
        if (bodyRect != null) {
          draw(bodyPaint(bodyRect));
        }
      }

      switch (kind) {
        case PuckKind.arrow:
          // Sleek navigation dart — the classic premium navigator arrow.
          final arrow = Path()
            ..moveTo(0, -33)
            ..cubicTo(7, -19, 15, 8, 24, 28)
            ..lineTo(0, 14)
            ..lineTo(-24, 28)
            ..cubicTo(-15, 8, -7, -19, 0, -33)
            ..close();
          paintGlyph(
            bodyRect: arrow.getBounds(),
            draw: (p) {
              c.drawPath(arrow, p);
            },
          );
          // Folded along the middle: one wing in the light, one in the shade.
          for (final (side, tone) in [
            (-1.0, Colors.white.withValues(alpha: 0.06)),
            (1.0, Colors.black.withValues(alpha: 0.2)),
          ]) {
            c.drawPath(
              Path.combine(
                PathOperation.intersect,
                arrow,
                Path()..addRect(Rect.fromLTRB(side < 0 ? -40 : 0, -40, side < 0 ? 0 : 40, 40)),
              ),
              Paint()..color = tone,
            );
          }
        case PuckKind.car:
          _paintCar(c, accent);
        case PuckKind.bike:
          _paintBeacon(c, const Color(0xFF12A05C));
        case PuckKind.person:
          _paintBeacon(c, accent);
        case PuckKind.dot:
          // Classic dot stays (user opt-in).
          c.save();
          c.translate(0, 2);
          c.drawCircle(
            Offset.zero,
            11,
            Paint()
              ..color = Colors.black.withValues(alpha: 0.3)
              ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 4),
          );
          c.restore();
          c.drawCircle(Offset.zero, 11, Paint()..color = accent);
          c.drawCircle(
            Offset.zero,
            11,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3
              ..color = Colors.white,
          );
      }
    });

/// A car from above: bonnet, windows, lights.
void _paintCar(Canvas c, Color accent) {
  final body = Path()
    ..moveTo(0, -35)
    ..cubicTo(9, -35, 14.5, -32, 16, -25)
    ..cubicTo(17, -19, 16.6, -12, 16.6, -6)
    ..lineTo(16.6, 22)
    ..cubicTo(16.6, 30, 13, 34, 7, 34.6)
    ..lineTo(-7, 34.6)
    ..cubicTo(-13, 34, -16.6, 30, -16.6, 22)
    ..lineTo(-16.6, -6)
    ..cubicTo(-16.6, -12, -17, -19, -16, -25)
    ..cubicTo(-14.5, -32, -9, -35, 0, -35)
    ..close();
  Path mirror(double k) => Path()
    ..moveTo(16 * k, -11)
    ..cubicTo(20 * k, -12.5, 22.5 * k, -10.5, 22 * k, -7.5)
    ..lineTo(16 * k, -6.5)
    ..close();
  final all = Path.combine(PathOperation.union, body,
      Path.combine(PathOperation.union, mirror(1), mirror(-1)));
  c.drawPath(
    all.shift(const Offset(0, 3)),
    Paint()
      ..color = Colors.black.withValues(alpha: 0.38)
      ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 5),
  );
  c.drawPath(
    all,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 4.4,
  );
  // Rounded sides: dark edges, a light middle.
  c.drawPath(
    all,
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(-17, 0),
        const Offset(17, 0),
        [
          Color.lerp(accent, Colors.black, 0.32)!,
          Color.lerp(accent, Colors.white, 0.16)!,
          Color.lerp(accent, Colors.white, 0.16)!,
          Color.lerp(accent, Colors.black, 0.32)!,
        ],
        const [0, 0.3, 0.7, 1],
      ),
  );
  final crease = Paint()
    ..color = Colors.black.withValues(alpha: 0.2)
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 1.1;
  c.drawLine(const Offset(-8.5, -31), const Offset(-10.5, -17), crease);
  c.drawLine(const Offset(8.5, -31), const Offset(10.5, -17), crease);

  final glass = Paint()
    ..shader = ui.Gradient.linear(
      const Offset(-8, -18),
      const Offset(10, 26),
      const [Color(0xFF3B4C61), Color(0xFF111A26)],
    );
  c.drawPath(
    Path()
      ..moveTo(-13.4, -12.5)
      ..quadraticBezierTo(0, -20.5, 13.4, -12.5)
      ..lineTo(10.8, -2.5)
      ..quadraticBezierTo(0, -6, -10.8, -2.5)
      ..close(),
    glass,
  );
  c.drawPath(
    Path()
      ..moveTo(-10.8, 19)
      ..quadraticBezierTo(0, 21.6, 10.8, 19)
      ..lineTo(12.8, 26.5)
      ..quadraticBezierTo(0, 30.6, -12.8, 26.5)
      ..close(),
    glass,
  );
  for (final k in const [-1.0, 1.0]) {
    c.drawPath(
      Path()
        ..moveTo(14.6 * k, -9)
        ..lineTo(12.2 * k, -0.5)
        ..lineTo(12.2 * k, 17)
        ..lineTo(14.6 * k, 23)
        ..close(),
      glass,
    );
    c.drawPath(
      Path()
        ..moveTo(9 * k, -33)
        ..quadraticBezierTo(14 * k, -31.4, 14.8 * k, -25.6)
        ..quadraticBezierTo(11 * k, -27.6, 9 * k, -33)
        ..close(),
      Paint()..color = const Color(0xFFFFF6D6),
    );
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(11.4 * k, 32), width: 6.4, height: 2.6),
        const Radius.circular(1.3),
      ),
      Paint()..color = const Color(0xFFFF4B3E),
    );
  }
  // Light on the roof.
  c.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(-9, -1.5, 18, 17.5),
      const Radius.circular(5),
    ),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, -2),
        const Offset(0, 16),
        [
          Colors.white.withValues(alpha: 0.34),
          Colors.white.withValues(alpha: 0.04),
        ],
      ),
  );
}

/// The marker on foot and by bike: a round badge with an arrow, a beam ahead of it.
void _paintBeacon(Canvas c, Color accent) {
  const r = 20.0;
  c.drawPath(
    Path()
      ..moveTo(0, 0)
      ..lineTo(-25, -35)
      ..quadraticBezierTo(0, -50, 25, -35)
      ..close(),
    Paint()
      ..shader = ui.Gradient.radial(Offset.zero, 43, [
        accent.withValues(alpha: 0.62),
        accent.withValues(alpha: 0),
      ], const [0.4, 1]),
  );
  c.drawCircle(
    const Offset(0, 3),
    r + 3,
    Paint()
      ..color = Colors.black.withValues(alpha: 0.32)
      ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 5),
  );
  c.drawCircle(Offset.zero, r + 3.6, Paint()..color = Colors.white);
  c.drawCircle(
    Offset.zero,
    r,
    Paint()
      ..shader = ui.Gradient.linear(const Offset(0, -r), const Offset(0, r), [
        Color.lerp(accent, Colors.white, 0.2)!,
        Color.lerp(accent, Colors.black, 0.14)!,
      ]),
  );
  final arrow = Path()
    ..moveTo(0, -11.5)
    ..lineTo(9, 9)
    ..lineTo(0, 4.6)
    ..lineTo(-9, 9)
    ..close();
  c.drawPath(
    arrow,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 2.6,
  );
  c.drawPath(arrow, Paint()..color = Colors.white);
}

// ── v6.5: public glyph access for poi_chips.dart (same 24×24 design box) ──
Path poiGlyphFood() => _gFood();
Path poiGlyphCafe() => _gCafe();
Path poiGlyphShop() => _gShop();
Path poiGlyphMarket() => _gMarket();
Path poiGlyphFuel() => _gFuel();
Path poiGlyphParking() => _gParking();
Path poiGlyphBus() => _gBus();
Path poiGlyphHealth() => _gHealth();
Path poiGlyphHotel() => _gHotel();
Path poiGlyphStar() => _gStar();
Path poiGlyphMoney() => _gMoney();
Path poiGlyphHouse() => _gHouse();
Path poiGlyphWork() => _gWork();

/// The head of the turn arrow drawn on the road, pointing north.
Future<Uint8List> turnHeadPng(Color edge) => _renderPng(72, 72, (c, _) {
      final head = Path()
        ..moveTo(36, 8)
        ..lineTo(64, 56)
        ..lineTo(36, 46)
        ..lineTo(8, 56)
        ..close();
      c.drawPath(
          head,
          Paint()
            ..color = edge
            ..style = PaintingStyle.stroke
            ..strokeWidth = 7
            ..strokeJoin = StrokeJoin.round);
      c.drawPath(head, Paint()..color = Colors.white);
    });
