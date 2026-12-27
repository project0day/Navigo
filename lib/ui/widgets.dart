/// Shared UI atoms: glass surfaces, pills and small buttons.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/lux_theme.dart';
import '../core/strings.dart';

/// Palette of the moment for atoms without a provider dependency.
LuxTheme luxThemeOf(BuildContext context) =>
    context.read<AppState>().effectiveTheme;

class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 20,
  });

  final Widget child;
  final EdgeInsets padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: t.isDark ? t.surface.withValues(alpha: 0.96) : t.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: t.outline.withValues(alpha: 0.7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: t.isDark ? 0.45 : 0.14),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Round 48px floating control (44px+ touch target).
class RoundFab extends StatelessWidget {
  const RoundFab({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.active = false,
    this.busy = false,
    this.size = 50,
    this.child,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final bool active;
  final bool busy;
  final double size;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final fg = active ? t.onPrimary : t.onBackground;
    return Tooltip(
      message: tooltip ?? '',
      child: LiquidGlass(
        tint: active ? t.primary : null,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size,
              child: busy
                  ? Padding(
                      padding: const EdgeInsets.all(14),
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        strokeCap: StrokeCap.round,
                        color: active ? t.onPrimary : t.primary,
                      ),
                    )
                  : child ??
                        Icon(icon, size: 23, color: fg, fill: active ? 1 : 0),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tells the glass over the map when the map moves. The blur is redrawn with
/// every map frame, so it rests until the map does.
class MapMotion {
  MapMotion._();
  static final ValueNotifier<bool> moving = ValueNotifier(false);
  static final Stopwatch _still = Stopwatch()..start();
  static Timer? _check;

  static void touch() {
    _still.reset();
    if (moving.value) return;
    moving.value = true;
    _check?.cancel();
    _check = Timer.periodic(const Duration(milliseconds: 120), (t) {
      if (_still.elapsedMilliseconds < 300) return;
      t.cancel();
      moving.value = false;
    });
  }
}

/// Frosted, translucent surface with a lit rim, used for every control that
/// floats over the map.
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.radius = 999,
    this.tint,
  });

  final Widget child;
  final double radius;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final br = BorderRadius.circular(radius);
    List<Color> fill(bool moving) => tint != null
        ? [tint!.withValues(alpha: 0.94), tint!.withValues(alpha: 0.82)]
        : t.isDark
            ? moving
                ? const [Color(0xE62B3344), Color(0xE0151A24)]
                : const [Color(0x9E2B3344), Color(0x80151A24)]
            : moving
                ? const [Color(0xF0FFFFFF), Color(0xE6FFFFFF)]
                : const [Color(0xC7FFFFFF), Color(0x99FFFFFF)];
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: t.isDark ? 0.30 : 0.13),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: br,
        child: ValueListenableBuilder<bool>(
          valueListenable: MapMotion.moving,
          child: child,
          builder: (_, moving, child) => BackdropFilter.grouped(
            enabled: !moving,
            filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: CustomPaint(
              foregroundPainter: _GlassRim(radius, t.isDark, tint != null),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                decoration: BoxDecoration(
                  borderRadius: br,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: fill(moving),
                  ),
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassRim extends CustomPainter {
  const _GlassRim(this.radius, this.dark, this.tinted);
  final double radius;
  final bool dark, tinted;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(radius, size.shortestSide / 2);
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect.deflate(0.6), Radius.circular(r));
    final hi = dark || tinted ? 0.42 : 0.95;
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = ui.Gradient.linear(
          rect.topLeft,
          rect.bottomRight,
          [
            Colors.white.withValues(alpha: hi),
            Colors.white.withValues(alpha: dark ? 0.04 : 0.25),
            Colors.white.withValues(alpha: dark ? 0.16 : 0.6),
          ],
          const [0, 0.55, 1],
        ),
    );
    final sheen = Rect.fromLTWH(0, 0, size.width, size.height * 0.5);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(r)));
    canvas.drawRect(
      sheen,
      Paint()
        ..shader = ui.Gradient.linear(
          sheen.topCenter,
          sheen.bottomCenter,
          [
            Colors.white.withValues(alpha: dark ? 0.08 : 0.22),
            Colors.white.withValues(alpha: 0),
          ],
        ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlassRim old) =>
      old.radius != radius || old.dark != dark || old.tinted != tinted;
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.enabled = true,
    this.progress = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool enabled;
  final bool progress;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: enabled ? 1 : 0.5,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: t.primary,
          foregroundColor: t.onPrimary,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        onPressed: enabled && !progress ? onTap : null,
        child: progress
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 20),
                    const SizedBox(width: 8),
                  ],
                  Text(label),
                ],
              ),
      ),
    );
  }
}

final Set<String> _openSheetTags = <String>{};

/// True while ANY lux sheet is on screen. The map-tap handler uses this to
/// ignore taps under a modal barrier.
bool get luxSheetOpen => _openSheetTags.isNotEmpty;

Future<T?> showLuxSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool scrollable = true,
  String tag = 'sheet',
}) {
  // Duplicate guard: the SAME sheet is already up (double-tap, rebuild) —
  // a second request is a no-op. Different tags stack freely.
  if (_openSheetTags.contains(tag)) return Future<T?>.value();
  _openSheetTags.add(tag);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.32),
    builder: (ctx) => _SheetFrame(builder: builder, scrollable: scrollable),
  ).whenComplete(() => _openSheetTags.remove(tag));
}

/// Pushes [route] under the same one-of-a-kind rule as [showLuxSheet].
Future<T?> openLuxRoute<T>(BuildContext context, String tag, Route<T> route) {
  if (!_openSheetTags.add(tag)) return Future<T?>.value();
  return Navigator.of(context)
      .push(route)
      .whenComplete(() => _openSheetTags.remove(tag));
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.builder, required this.scrollable});

  final WidgetBuilder builder;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final mq = MediaQuery.of(context);
    final kb = mq.viewInsets.bottom;
    return Padding(
      // The sheet itself rides above the keyboard — the map stays put.
      padding: EdgeInsets.only(bottom: kb),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: mq.size.height * (kb > 0 ? 0.72 : 0.9),
        ),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          border: Border(
            top: BorderSide(color: t.outline.withValues(alpha: 0.9)),
          ),
          boxShadow: const [
            BoxShadow(
              color: Colors.black38,
              blurRadius: 28,
              offset: Offset(0, -8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag handle — tap to close, drag anywhere on the sheet to
            // dismiss (built-in enableDrag).
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).maybePop(),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 10),
                alignment: Alignment.center,
                child: Container(
                  width: 46,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: t.outline,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
            Flexible(
              child: Padding(
                // One gutter for every sheet: the frame used to place content
                // flush on the glass, so card rims read as cut-off edges.
                padding: const EdgeInsets.symmetric(horizontal: 12),
                // Rows need a surface of their own to show the touch on.
                child: Material(
                  type: MaterialType.transparency,
                  child: scrollable
                      ? SingleChildScrollView(child: builder(context))
                      : builder(context),
                ),
              ),
            ),
            // Clear the system gesture bar while the keyboard is closed
            // (the keyboard covers it while typing).
            SizedBox(
              height: kb > 0 ? 8 : math.max(mq.viewPadding.bottom, 10.0),
            ),
          ],
        ),
      ),
    );
  }
}

// ── v6.7 SHEET VOCABULARY ────────────────────────────────────────────────
// Settings, offline maps and the theme picker had each grown their own
// header, card and row — four icon sizes, three radii, two switch styles.
// These four atoms are now the only vocabulary the sheets are built from.

/// Sheet header: tinted icon chip, title, one-line subtitle, optional pill
/// and the close button.
class LuxSheetHeader extends StatelessWidget {
  const LuxSheetHeader({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.badge,
    this.onClose,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? badge;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  t.primary.withValues(alpha: 0.22),
                  t.primary.withValues(alpha: 0.08),
                ],
              ),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: t.primary.withValues(alpha: 0.28)),
            ),
            child: Icon(icon, size: 20, color: t.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    if (badge != null) ...[
                      const SizedBox(width: 8),
                      LuxPill(label: badge!),
                    ],
                  ],
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: t.textMuted,
                        height: 1.25,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: S.of('close'),
            onPressed: onClose ?? () => Navigator.of(context).maybePop(),
            icon: Icon(Symbols.close_rounded, size: 21, color: t.textMuted),
          ),
        ],
      ),
    );
  }
}

/// Tiny rounded label (version, size hint, count).
class LuxPill extends StatelessWidget {
  const LuxPill({
    super.key,
    required this.label,
    this.icon,
    this.color,
    this.dense = false,
  });

  final String label;
  final IconData? icon;
  final Color? color;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final c = color ?? t.primary;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 6 : 8,
        vertical: dense ? 2 : 3.5,
      ),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 10 : 12, color: c),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: dense ? 9.5 : 11,
              fontWeight: FontWeight.w800,
              color: c,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

/// One titled group: a card with a small caps header and hairline-separated
/// rows inside.
class LuxGroupCard extends StatelessWidget {
  const LuxGroupCard({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
    this.headerTrailing,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;
  final Widget? headerTrailing;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    // Only real rows get a separator — chips/segments blocks would gain a
    // floating line with nothing above them.
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          Container(
            height: 0.7,
            margin: const EdgeInsets.only(left: 43),
            color: t.outline.withValues(alpha: 0.5),
          ),
        );
      }
      rows.add(children[i]);
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: t.outline.withValues(alpha: t.isDark ? 0.9 : 0.75),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: t.isDark ? 0.30 : 0.055),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 6),
            child: Row(
              children: [
                Icon(icon, size: 13, color: t.primary),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    title.toUpperCase(),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: t.textMuted,
                      letterSpacing: 0.9,
                    ),
                  ),
                ),
                if (headerTrailing != null) headerTrailing!,
              ],
            ),
          ),
          ...rows,
        ],
      ),
    );
  }
}

/// A single row inside a [LuxGroupCard]: icon chip + title/sub + trailing.
class LuxTile extends StatelessWidget {
  const LuxTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.selected = false,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            Container(
              width: 31,
              height: 31,
              decoration: BoxDecoration(
                color: (selected ? t.primary : t.onBackground).withValues(
                  alpha: selected ? 0.15 : 0.06,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                icon,
                size: 16,
                color: selected ? t.primary : t.textMuted,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 1.5),
                      child: Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: t.textMuted,
                          height: 1.25,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 10),
              DefaultTextStyle(style: const TextStyle(), child: trailing!),
            ],
          ],
        ),
      ),
    );
  }
}

/// The switch used by every settings row (compact, palette-tinted).
class LuxSwitch extends StatelessWidget {
  const LuxSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Transform.scale(
      scale: 0.86,
      child: Switch.adaptive(
        value: value,
        onChanged: onChanged,
        activeThumbColor: t.primary,
        activeTrackColor: t.primary.withValues(alpha: 0.32),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

class LuxSegment<T> extends StatelessWidget {
  const LuxSegment({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.compact = false,
  });

  final List<ButtonSegment<T>> segments;
  final Set<T> selected;
  final ValueChanged<Set<T>> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      height: (compact ? 34 : 38) + 6,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.onBackground.withValues(alpha: t.isDark ? 0.06 : 0.04),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: t.outline.withValues(alpha: t.isDark ? 0.9 : 0.75),
        ),
      ),
      child: Row(
        children: [
          for (final s in segments)
            Expanded(
              child: _LuxSegmentPill<T>(
                segment: s,
                on: selected.contains(s.value),
                radius: 10,
                onTap: () => onChanged({s.value}),
                fontSize: compact ? 11 : 11.5,
                iconSize: compact ? 14 : 15,
              ),
            ),
        ],
      ),
    );
  }
}

class _LuxSegmentPill<T> extends StatelessWidget {
  const _LuxSegmentPill({
    required this.segment,
    required this.on,
    required this.radius,
    required this.onTap,
    required this.fontSize,
    required this.iconSize,
  });

  final ButtonSegment<T> segment;
  final bool on;
  final double radius;
  final VoidCallback onTap;
  final double fontSize;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return InkWell(
      borderRadius: BorderRadius.circular(radius),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 170),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: on ? t.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(radius),
          boxShadow: on
              ? [
                  BoxShadow(
                    color: t.primary.withValues(alpha: 0.32),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: DefaultTextStyle(
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
            color: on ? t.onPrimary : t.textMuted,
          ),
          child: IconTheme(
            data: IconThemeData(
              size: iconSize,
              color: on ? t.onPrimary : t.textMuted,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (segment.icon != null) ...[
                  segment.icon!,
                  if (segment.label != null) const SizedBox(width: 6),
                ],
                if (segment.label != null) segment.label!,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Segmented picker with a sliding thumb.
class LuxSeg<T> extends StatelessWidget {
  const LuxSeg({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<(T, String, IconData?)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final n = options.length;
    final idx = options.indexWhere((o) => o.$1 == value).clamp(0, n - 1);
    final withIcons = options.any((o) => o.$3 != null);
    final h = withIcons && n > 2 ? 58.0 : 38.0;
    final thumb = t.isDark
        ? Color.lerp(t.surface, Colors.white, 0.13)!
        : Colors.white;
    return Container(
      height: h,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.isDark
            ? Colors.black.withValues(alpha: 0.28)
            : t.onBackground.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment(n == 1 ? 0 : -1 + 2 * idx / (n - 1), 0),
            child: FractionallySizedBox(
              widthFactor: 1 / n,
              heightFactor: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: thumb,
                  borderRadius: BorderRadius.circular(9),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x26000000),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Row(
            children: [
              for (final (i, o) in options.indexed)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(o.$1),
                    child: _segLabel(t, o, i == idx, h > 40),
                  ),
                ),
            ],
          ),
          ),
        ],
      ),
    );
  }

  Widget _segLabel(LuxTheme t, (T, String, IconData?) o, bool on, bool tall) {
    final c = on ? t.onBackground : t.textMuted;
    final text = Text(
      o.$2,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: tall ? 12 : 13.5,
        fontWeight: on ? FontWeight.w700 : FontWeight.w500,
        color: c,
      ),
    );
    if (o.$3 == null) return Center(child: text);
    final icon = Icon(o.$3, size: tall ? 20 : 17, color: on ? t.primary : c, fill: on ? 1 : 0);
    return tall
        ? Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [icon, const SizedBox(height: 3), text],
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [icon, const SizedBox(width: 6), Flexible(child: text)],
          );
  }
}

/// 44px round surface button.
class LuxRoundButton extends StatelessWidget {
  const LuxRoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: t.surface,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 22, color: t.onBackground),
          ),
        ),
      ),
    );
  }
}
