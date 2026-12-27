import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/sky.dart';
import '../core/strings.dart';

/// Colours of the night pages, the same in both themes.
class Night {
  static const ground = Color(0xFF070B14);
  static const card = Color(0xFF101828);
  static const cardOn = Color(0xFF1D2A44);
  static const text = Color(0xFFE9EEF7);
  static const muted = Color(0xFF9AA8BF);
  static const line = Color(0xFF1B2538);
  static const warm = Color(0xFFFFC46B);
  static const onWarm = Color(0xFF241700);
  static const cool = Color(0xFF8FB8FF);
  static const route = Color(0xFF4C9BFF);
}

String hm(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:'
      '${l.minute.toString().padLeft(2, '0')}';
}

String dayMonth(DateTime t) {
  final l = t.toLocal();
  try {
    return DateFormat.MMMMd(S.current.languageCode).format(l);
  } catch (_) {
    return '${l.day}.${l.month.toString().padLeft(2, '0')}';
  }
}

Future<ui.Image> decodeImage(Uint8List bytes, {int? width}) async {
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: width);
  final img = (await codec.getNextFrame()).image;
  codec.dispose();
  return img;
}

Future<ui.Image> assetImage(String path, {int? width}) async =>
    decodeImage((await rootBundle.load(path)).buffer.asUint8List(),
        width: width);

/// The Moon as it looks at [at], lit from the right side.
class MoonView extends StatefulWidget {
  const MoonView({super.key, required this.at, required this.size, this.south = false});
  final DateTime at;
  final double size;

  /// Seen from the southern half of the Earth: upside down.
  final bool south;

  @override
  State<MoonView> createState() => _MoonViewState();
}

class _MoonViewState extends State<MoonView> {
  static Future<(ui.FragmentProgram, ui.Image)>? _loading;
  static (ui.FragmentProgram, ui.Image)? _ready;
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    if (_ready case final r?) {
      _shader = r.$1.fragmentShader();
      return;
    }
    (_loading ??= () async {
      return (
        await ui.FragmentProgram.fromAsset('shaders/moon.frag'),
        await assetImage('assets/sky/moon.jpg'),
      );
    }())
        .then((r) {
      _ready = r;
      if (mounted) setState(() => _shader = r.$1.fragmentShader());
    }, onError: (_) => _loading = null);
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sh = _shader;
    return SizedBox.square(
      dimension: widget.size,
      child: sh == null
          ? null
          : TweenAnimationBuilder<double>(
              tween: Tween(end: MoonPhase.at(widget.at).angle),
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              builder: (_, a, _) => CustomPaint(
                painter: _MoonPainter(sh, _ready!.$2, a, widget.south),
              ),
            ),
    );
  }
}

class _MoonPainter extends CustomPainter {
  _MoonPainter(this.shader, this.tex, this.angle, this.south);
  final ui.FragmentShader shader;
  final ui.Image tex;
  final double angle;
  final bool south;

  @override
  void paint(Canvas canvas, Size size) {
    final a = angle * math.pi / 180, flip = south ? -1.0 : 1.0;
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, math.sin(a) * flip)
      ..setFloat(3, 0)
      ..setFloat(4, -math.cos(a))
      ..setFloat(5, flip)
      ..setImageSampler(0, tex, filterQuality: FilterQuality.medium);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_MoonPainter o) => o.angle != angle || o.south != south;
}

/// A still field of faint stars.
class StarDust extends StatelessWidget {
  const StarDust({super.key});

  @override
  Widget build(BuildContext context) => const RepaintBoundary(
      child: CustomPaint(painter: _DustPainter(), size: Size.infinite));
}

class _DustPainter extends CustomPainter {
  const _DustPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.Random(7);
    final p = Paint();
    for (var i = 0; i < 130; i++) {
      final b = r.nextDouble();
      p.color = Colors.white.withValues(alpha: 0.12 + 0.5 * b * b);
      canvas.drawCircle(
        Offset(r.nextDouble() * size.width, r.nextDouble() * size.height),
        0.4 + b * b * 0.8,
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_DustPainter o) => false;
}

class NightBack extends StatelessWidget {
  const NightBack({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: MaterialLocalizations.of(context).backButtonTooltip,
        child: Material(
          color: Night.card,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => Navigator.of(context).pop(),
            child: const SizedBox.square(
              dimension: 46,
              child: Icon(Icons.arrow_back_ios_new_rounded,
                  size: 18, color: Night.text),
            ),
          ),
        ),
      );
}

class NightButton extends StatelessWidget {
  const NightButton({super.key, required this.text, required this.onTap, this.icon});
  final String text;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        height: 54,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Night.warm,
            foregroundColor: Night.onWarm,
            disabledBackgroundColor: Night.cardOn,
            disabledForegroundColor: Night.muted,
            shape: const StadiumBorder(),
            textStyle:
                const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          onPressed: onTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 21), const SizedBox(width: 9)],
              Flexible(child: Text(text, overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
      );
}

/// Light status bar icons over the dark ground.
class NightPage extends StatelessWidget {
  const NightPage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
        ),
        child: Scaffold(backgroundColor: Night.ground, body: child),
      );
}
