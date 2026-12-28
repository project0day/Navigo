/// Small movements shared by the buttons and the lists.
library;

import 'package:flutter/material.dart';

/// Gives way a little under the finger.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.to = 0.93});
  final Widget child;
  final double to;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (v != _down) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _set(true),
        onPointerUp: (_) => _set(false),
        onPointerCancel: (_) => _set(false),
        child: AnimatedScale(
          scale: _down ? widget.to : 1,
          duration: Duration(milliseconds: _down ? 70 : 190),
          curve: _down ? Curves.easeOut : Curves.easeOutBack,
          child: widget.child,
        ),
      );
}

/// Rows that come in together, one after another. What is scrolled to later
/// is simply there.
class Wave {
  Wave() : _from = DateTime.now();
  DateTime _from;

  void again() => _from = DateTime.now();

  Widget call(int i, Widget child, {Key? key}) =>
      WaveIn(key: key, wave: this, index: i, child: child);
}

class WaveIn extends StatefulWidget {
  const WaveIn({super.key, required this.wave, required this.index, required this.child});
  final Wave wave;
  final int index;
  final Widget child;

  @override
  State<WaveIn> createState() => _WaveInState();
}

class _WaveInState extends State<WaveIn> with SingleTickerProviderStateMixin {
  static const _step = 32, _rise = 260, _most = 10;
  AnimationController? _c;
  Animation<double>? _a;

  @override
  void initState() {
    super.initState();
    if (widget.index >= _most ||
        DateTime.now().difference(widget.wave._from).inMilliseconds > 400) {
      return;
    }
    final wait = widget.index * _step, all = wait + _rise;
    _c = AnimationController(vsync: this, duration: Duration(milliseconds: all))
      ..forward();
    _a = CurvedAnimation(
        parent: _c!, curve: Interval(wait / all, 1, curve: Curves.easeOutCubic));
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    if (a == null) return widget.child;
    return FadeTransition(
      opacity: a,
      child: AnimatedBuilder(
        animation: a,
        builder: (_, child) => Transform.translate(
            offset: Offset(0, 16 * (1 - a.value)), child: child),
        child: widget.child,
      ),
    );
  }
}
