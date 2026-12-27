/// Building blocks of the full-screen settings pages.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'widgets.dart';

const kLuxAmber = Color(0xFFD98300);
const kLuxGreen = Color(0xFF2FA24F);
const kLuxRed = Color(0xFFE0484F);

Future<T?> openLuxPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push(
      PageRouteBuilder<T>(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (_, _, _) => page,
        transitionsBuilder: (_, a, _, child) {
          final curve = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curve,
            child: SlideTransition(
              position: Tween(begin: const Offset(0.06, 0), end: Offset.zero)
                  .animate(curve),
              child: child,
            ),
          );
        },
      ),
    );

class LuxPageHeader extends StatelessWidget {
  const LuxPageHeader({super.key, required this.title, required this.subtitle});
  final String title, subtitle;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            LuxRoundButton(
              icon: Symbols.arrow_back_rounded,
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onTap: () => Navigator.of(context).pop(),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: t.onBackground,
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 18),
          child: Text(
            subtitle,
            style: TextStyle(fontSize: 14, height: 1.35, color: t.textMuted),
          ),
        ),
      ],
    );
  }
}

class LuxSection extends StatelessWidget {
  const LuxSection(this.text, {super.key, this.trailing});
  final String text;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final style = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.6,
      color: t.textMuted,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Row(
        children: [
          Expanded(child: Text(text.toUpperCase(), style: style)),
          if (trailing != null) Text(trailing!, style: style),
        ],
      ),
    );
  }
}

class LuxCard extends StatelessWidget {
  const LuxCard({super.key, required this.child, this.padding = EdgeInsets.zero});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class LuxDivider extends StatelessWidget {
  const LuxDivider({super.key});

  @override
  Widget build(BuildContext context) => Divider(
        height: 1,
        thickness: 1,
        indent: 64,
        color: luxThemeOf(context).onBackground.withValues(alpha: 0.06),
      );
}

class LuxNote extends StatelessWidget {
  const LuxNote(this.icon, this.text, {super.key});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 16, color: t.textMuted),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 12.5, height: 1.35, color: t.textMuted),
          ),
        ),
      ],
    );
  }
}

class LuxIconTile extends StatelessWidget {
  const LuxIconTile(this.icon, this.color, {super.key});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, size: 20, color: Colors.white, fill: 1),
      );
}

class LuxItemRow extends StatelessWidget {
  const LuxItemRow({super.key, 
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.action,
    this.subtitleColor,
    this.onTap,
  });

  final Widget leading;
  final String title, subtitle;
  final Color? subtitleColor;
  final Widget action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w500,
                      color: t.onBackground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: subtitleColor ?? t.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            action,
          ],
        ),
      ),
    );
  }
}

class LuxActionButton extends StatelessWidget {
  const LuxActionButton({super.key, 
    required this.icon,
    required this.color,
    required this.tooltip,
    this.onTap,
    this.progress,
  });

  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback? onTap;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: color.withValues(alpha: 0.13),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 42,
            height: 42,
            child: p == null
                ? Icon(icon, size: 22, color: color, fill: 1)
                : Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 34,
                        height: 34,
                        child: CircularProgressIndicator(
                          value: p <= 0 ? null : p,
                          strokeWidth: 2.6,
                          strokeCap: StrokeCap.round,
                          color: color,
                          backgroundColor: color.withValues(alpha: 0.18),
                        ),
                      ),
                      Text(
                        '${(p * 100).round()}',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: color,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// A rounded chip; [active] ones are switched on.
class LuxChoice extends StatelessWidget {
  const LuxChoice({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.iconColor,
    this.active = false,
    this.more = false,
  });

  final String label;
  final IconData? icon;
  final Color? iconColor;
  final bool active;

  /// Opens a choice instead of switching.
  final bool more;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final fg = active ? t.primary : t.onBackground;
    return Material(
      color: active ? t.primary.withValues(alpha: 0.14) : t.surfaceAlt,
      shape: StadiumBorder(
        side: BorderSide(
          color: active ? t.primary : Colors.transparent,
          width: 1.4,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon,
                    size: 19,
                    fill: 1,
                    color: active ? t.primary : iconColor ?? t.textMuted),
                const SizedBox(width: 7),
              ],
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 190),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
              if (more) ...[
                const SizedBox(width: 3),
                Icon(Symbols.expand_more_rounded, size: 19, color: fg),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
