import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'sprites.dart';

/// A sheet that stays for as long as the map does. A picture added later is
/// written into free room; the others keep their places and their pixels.
class LastingSheet extends SpriteSheet {
  LastingSheet() : super.empty();

  static const side = 1024;
  static const _most = 4096;
  static const _gap = 1;

  Uint8List _pixels = Uint8List(side * 512 * 4);
  int _height = 512;

  final Map<String, (VmapImage, int, int)> _held = {};

  /// Rows of pictures: the top, the height and the room taken in each.
  final List<_Shelf> _shelves = [];

  /// Places given up, by size.
  final Map<(int, int), List<(int, int)>> _free = {};

  /// Counts what was written, for those who keep a copy.
  int changes = 0;

  ui.Image? _drawn;
  int _drawnAt = -1;

  @override
  int get width => side;
  @override
  int get height => _height;

  ByteData get pixels => ByteData.sublistView(_pixels);

  bool holds(String name, VmapImage image) => _held[name]?.$1 == image;
  Iterable<String> get names => _held.keys;

  /// The sheet as one picture, for the canvas only: the GPU is handed
  /// [pixels].
  @override
  ui.Image get image {
    if (_drawn case final kept? when _drawnAt == changes) return kept;
    _drawn?.dispose();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    for (final (picture, x, y) in _held.values) {
      canvas.drawImage(
        picture.image,
        ui.Offset(x.toDouble(), y.toDouble()),
        ui.Paint(),
      );
    }
    final picture = recorder.endRecording();
    final out = picture.toImageSync(side, _height);
    picture.dispose();
    _drawnAt = changes;
    return _drawn = out;
  }

  void take(String name) {
    final held = _held.remove(name);
    if (held == null) return;
    entries.remove(name);
    forgetPattern(name);
    final (image, x, y) = held;
    (_free[(image.image.width, image.image.height)] ??= []).add((x, y));
  }

  /// Puts [image], whose premultiplied [rgba] it is, under [name]. False
  /// when there is no room left.
  bool put(String name, VmapImage image, ByteData rgba) {
    final w = image.image.width, h = image.image.height;
    if (w > side || rgba.lengthInBytes < w * h * 4) return false;
    take(name);
    final at = _place(w, h);
    if (at == null) return false;
    final (x, y) = at;
    final from = rgba.buffer.asUint8List(rgba.offsetInBytes, w * h * 4);
    for (var row = 0; row < h; row++) {
      final to = ((y + row) * side + x) * 4;
      _pixels.setRange(to, to + w * 4, from, row * w * 4);
    }
    _held[name] = (image, x, y);
    entries[name] = SpriteImage(
      ui.Rect.fromLTWH(
        x.toDouble(),
        y.toDouble(),
        w.toDouble(),
        h.toDouble(),
      ),
      w / image.pixelRatio,
      h / image.pixelRatio,
      image.pixelRatio,
      sdf: image.sdf,
    );
    return true;
  }

  (int, int)? _place(int w, int h) {
    if (_free[(w, h)] case final list? when list.isNotEmpty) {
      return list.removeLast();
    }
    for (final s in _shelves) {
      if (s.height >= h && s.height <= h + h ~/ 4 + 4 && s.taken + w <= side) {
        final x = s.taken;
        s.taken += w + _gap;
        return (x, s.top);
      }
    }
    final top = _shelves.isEmpty
        ? 0
        : _shelves.last.top + _shelves.last.height + _gap;
    if (top + h > _most) return null;
    if (top + h > _height) {
      while (top + h > _height) {
        _height = math.min(_most, _height * 2);
      }
      _pixels = Uint8List(side * _height * 4)..setAll(0, _pixels);
    }
    _shelves.add(_Shelf(top, h)..taken = w + _gap);
    return (0, top);
  }

  @override
  void dispose() {
    _drawn?.dispose();
    _drawn = null;
    super.dispose();
  }
}

class _Shelf {
  _Shelf(this.top, this.height);
  final int top, height;
  int taken = 0;
}
