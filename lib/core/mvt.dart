/// Points of a vector tile.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

class TilePoint {
  const TilePoint(this.x, this.y, this.props);

  /// From the top left corner, the tile is one wide.
  final double x, y;
  final Map<String, Object> props;

  (double, double) place(int z, int tx, int ty) {
    final n = math.pow(2, z);
    final t = math.pi * (1 - 2 * (ty + y) / n);
    final lat = math.atan((math.exp(t) - math.exp(-t)) / 2) * 180 / math.pi;
    return (lat, (tx + x) / n * 360 - 180);
  }
}

class _Reader {
  _Reader(this.b);
  final Uint8List b;
  int i = 0;
  bool get more => i < b.length;

  int varint() {
    var r = 0, s = 0;
    while (true) {
      final c = b[i++];
      r |= (c & 127) << s;
      if (c < 128) return r;
      s += 7;
    }
  }

  Uint8List bytes(int n) {
    final v = Uint8List.sublistView(b, i, i + n);
    i += n;
    return v;
  }

  /// Field number and its content: a number or bytes.
  (int, Object) next() {
    final t = varint();
    return (
      t >> 3,
      switch (t & 7) {
        0 => varint(),
        1 => bytes(8),
        2 => bytes(varint()),
        5 => bytes(4),
        _ => throw const FormatException('tile'),
      }
    );
  }
}

int _signed(int v) => (v >> 1) ^ -(v & 1);

Object _value(Uint8List b) {
  final (f, v) = _Reader(b).next();
  return switch ((f, v)) {
    (1, final Uint8List s) => utf8.decode(s),
    (2, final Uint8List s) => ByteData.sublistView(s).getFloat32(0, Endian.little),
    (3, final Uint8List s) => ByteData.sublistView(s).getFloat64(0, Endian.little),
    (6, final int n) => _signed(n),
    (7, final int n) => n != 0,
    _ => v,
  };
}

List<TilePoint> readPoints(Uint8List tile, String layer) {
  final out = <TilePoint>[];
  final top = _Reader(tile);
  while (top.more) {
    final (f, v) = top.next();
    if (f != 3 || v is! Uint8List) continue;
    var name = '', extent = 4096;
    final keys = <String>[], values = <Object>[], features = <Uint8List>[];
    final l = _Reader(v);
    while (l.more) {
      switch (l.next()) {
        case (1, final Uint8List s):
          name = utf8.decode(s);
        case (2, final Uint8List s):
          features.add(s);
        case (3, final Uint8List s):
          keys.add(utf8.decode(s));
        case (4, final Uint8List s):
          values.add(_value(s));
        case (5, final int n):
          extent = n;
      }
    }
    if (name != layer) continue;
    for (final raw in features) {
      final props = <String, Object>{};
      var point = false;
      Uint8List? shape;
      final r = _Reader(raw);
      while (r.more) {
        switch (r.next()) {
          case (2, final Uint8List s):
            final t = _Reader(s);
            while (t.more) {
              final k = t.varint();
              props[keys[k]] = values[t.varint()];
            }
          case (3, final int n):
            point = n == 1;
          case (4, final Uint8List s):
            shape = s;
        }
      }
      if (!point || shape == null) continue;
      final g = _Reader(shape)..varint();
      final x = _signed(g.varint()), y = _signed(g.varint());
      out.add(TilePoint(x / extent, y / extent, props));
    }
  }
  return out;
}
