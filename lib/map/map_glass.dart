import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The small blurred copy of a map that Flutter itself cannot see.
class MapGlass extends ValueNotifier<ui.Image?> {
  MapGlass._() : super(null);
  static final MapGlass I = MapGlass._();

  /// Whether the buttons show the blurred map; otherwise nothing is copied.
  static final ValueNotifier<bool> on = ValueNotifier(false);

  void clear() {
    final old = value;
    value = null;
    old?.dispose();
  }

  void take(Map<Object?, Object?> m) {
    ui.decodeImageFromPixels(m['px']! as Uint8List, m['w']! as int,
        m['h']! as int, ui.PixelFormat.rgba8888, (img) {
      final old = value;
      if (!on.value) return img.dispose();
      value = img;
      old?.dispose();
    });
  }
}

/// Paints the blurred map that lies behind it, then its child.
class GlassPane extends SingleChildRenderObjectWidget {
  const GlassPane({super.key, required this.bare, super.child});

  /// Shown until the map has been seen once.
  final Color bare;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPane(bare, MediaQuery.sizeOf(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderPane).put(bare, MediaQuery.sizeOf(context));
}

class _RenderPane extends RenderProxyBox {
  _RenderPane(this._bare, this._screen);
  Color _bare;
  Size _screen;

  void put(Color bare, Size screen) {
    if (bare == _bare && screen == _screen) return;
    _bare = bare;
    _screen = screen;
    markNeedsPaint();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    MapGlass.I.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    MapGlass.I.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final img = MapGlass.I.value, box = offset & size;
    if (img == null || _screen.isEmpty) {
      context.canvas.drawRect(box, Paint()..color = _bare);
    } else {
      final at = localToGlobal(Offset.zero);
      final kx = img.width / _screen.width, ky = img.height / _screen.height;
      context.canvas.drawImageRect(
        img,
        Rect.fromLTWH(
            at.dx * kx, at.dy * ky, size.width * kx, size.height * ky),
        box,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }
    super.paint(context, offset);
  }
}
