/// The first screen: what the app is, a start button and the language.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../places/place_text.dart';
import 'settings_sheet.dart' show SettingsPage;

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  static const _langs = {'ru': 'langRu', 'en': 'langEn', 'fr': 'langFr', 'es': 'langEs', 'de': 'langDe'};

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = st.effectiveTheme;
    final pad = MediaQuery.paddingOf(context);
    Widget line(IconData icon, Color tint, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: t.isDark ? 0.18 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: tint, fill: 1),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(text, style: TextStyle(fontSize: 15, height: 1.35, color: t.onBackground)),
              ),
            ],
          ),
        );
    return Scaffold(
      backgroundColor: t.background,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 300 + pad.top,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _RouteArt(dark: t.isDark, ground: t.background)),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 90,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [t.background.withValues(alpha: 0), t.background],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.asset('assets/brand/icon.png', width: 40, height: 40),
                      ),
                      const SizedBox(width: 10),
                      Text(S.of('appName'),
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: t.onBackground)),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    pt('wTitle'),
                    style: TextStyle(
                      fontSize: 32,
                      height: 1.12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: t.onBackground,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(pt('wLead'), style: TextStyle(fontSize: 15.5, height: 1.45, color: t.textMuted)),
                  const SizedBox(height: 22),
                  line(Symbols.traffic_rounded, const Color(0xFFE0703A), pt('wF1')),
                  line(Symbols.download_for_offline_rounded, const Color(0xFF2FA24F), pt('wF2')),
                  line(Symbols.query_stats_rounded, const Color(0xFF3FA8FF), pt('wF3')),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 16 + pad.bottom),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: t.primary,
                    foregroundColor: t.onPrimary,
                    minimumSize: const Size.fromHeight(54),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  onPressed: () => context.read<AppState>().setWelcomed(),
                  child: Text(pt('wStart')),
                ),
                const SizedBox(height: 6),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: t.textMuted,
                    minimumSize: const Size.fromHeight(44),
                    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  onPressed: () => SettingsPage.pickLanguage(context),
                  icon: const Icon(Symbols.language_rounded, size: 20),
                  label: Text(S.of(_langs[st.locale.languageCode] ?? 'langEn')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A made-up piece of town with a route across it.
class _RouteArt extends CustomPainter {
  const _RouteArt({required this.dark, required this.ground});
  final bool dark;
  final Color ground;

  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawRect(Offset.zero & s, Paint()..color = dark ? const Color(0xFF0E1830) : const Color(0xFFEAF0F7));
    final park = Paint()..color = dark ? const Color(0xFF15301F) : const Color(0xFFCDE8C8);
    final water = Paint()..color = dark ? const Color(0xFF13284A) : const Color(0xFFB8D7F2);
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(s.width * 0.62, s.height * 0.12, s.width * 0.3, s.height * 0.26),
            const Radius.circular(18)),
        park);
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(s.width * 0.06, s.height * 0.5, s.width * 0.22, s.height * 0.2),
            const Radius.circular(16)),
        park);
    canvas.drawPath(
      Path()
        ..moveTo(0, s.height * 0.82)
        ..cubicTo(s.width * 0.3, s.height * 0.74, s.width * 0.6, s.height * 0.95, s.width, s.height * 0.84)
        ..lineTo(s.width, s.height)
        ..lineTo(0, s.height)
        ..close(),
      water,
    );
    final street = Paint()
      ..color = dark ? const Color(0xFF223352) : Colors.white
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    final lane = Paint()
      ..color = dark ? const Color(0xFF1A2842) : const Color(0xFFF8FAFD)
      ..strokeWidth = 3.5;
    final rnd = math.Random(7);
    for (var i = 0; i < 7; i++) {
      final y = s.height * (0.1 + i * 0.13) + rnd.nextDouble() * 8;
      canvas.drawLine(Offset(-10, y), Offset(s.width + 10, y + s.height * 0.08), i.isEven ? street : lane);
    }
    for (var i = 0; i < 6; i++) {
      final x = s.width * (0.08 + i * 0.18) + rnd.nextDouble() * 10;
      canvas.drawLine(Offset(x, -10), Offset(x - s.width * 0.1, s.height + 10), i.isOdd ? street : lane);
    }
    final a = Offset(s.width * 0.2, s.height * 0.72), b = Offset(s.width * 0.78, s.height * 0.3);
    final route = Path()
      ..moveTo(a.dx, a.dy)
      ..cubicTo(s.width * 0.42, s.height * 0.72, s.width * 0.36, s.height * 0.36, s.width * 0.56, s.height * 0.4)
      ..cubicTo(s.width * 0.68, s.height * 0.42, s.width * 0.7, s.height * 0.3, b.dx, b.dy);
    canvas.drawPath(
        route,
        Paint()
          ..color = const Color(0xFF0B4FB8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 11
          ..strokeCap = StrokeCap.round);
    canvas.drawPath(
        route,
        Paint()
          ..color = const Color(0xFF3FA8FF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round);
    canvas.drawCircle(a, 9, Paint()..color = Colors.white);
    canvas.drawCircle(a, 5.5, Paint()..color = const Color(0xFF1E78FF));
    final pin = Path()
      ..moveTo(b.dx, b.dy)
      ..quadraticBezierTo(b.dx - 13, b.dy - 16, b.dx - 13, b.dy - 26)
      ..arcToPoint(Offset(b.dx + 13, b.dy - 26), radius: const Radius.circular(13))
      ..quadraticBezierTo(b.dx + 13, b.dy - 16, b.dx, b.dy)
      ..close();
    canvas.drawPath(pin, Paint()..color = const Color(0xFFE5484D));
    canvas.drawCircle(b.translate(0, -26), 5, Paint()..color = Colors.white);
    final tp = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: pt('wMin'),
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white),
      ),
    )..layout();
    final at = Offset(s.width * 0.47, s.height * 0.5);
    final box = RRect.fromRectAndRadius(
        Rect.fromLTWH(at.dx, at.dy, tp.width + 20, tp.height + 12), const Radius.circular(12));
    canvas.drawRRect(box.shift(const Offset(0, 2)), Paint()..color = Colors.black.withValues(alpha: 0.25));
    canvas.drawRRect(box, Paint()..color = const Color(0xFF1E78FF));
    tp.paint(canvas, at + const Offset(10, 6));
  }

  @override
  bool shouldRepaint(_RouteArt o) => o.dark != dark;
}
