/// A still map under a way: water, green, roads and the way on top, drawn
/// from the same tiles as the live map.
library;

import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:vmap/vmap.dart' show GeometrySink, MvtTile;

import '../core/lux_theme.dart';
import '../map/gl/gl.dart' show MapLibreMapController;

Color _hex(String s) {
  final h = s.replaceFirst('#', '');
  return Color(int.parse(h.length == 6 ? 'FF$h' : h, radix: 16));
}

/// One drawn shape in tile units of the chosen zoom.
typedef _Shape = (int kind, bool fill, Float32List xy, Int32List rings);

class MiniMap extends StatefulWidget {
  const MiniMap({super.key, required this.lines, required this.theme, this.ends = false});

  final List<List<List<double>>> lines;
  final LuxTheme theme;
  final bool ends;

  /// Stands in for the map engine in tests.
  static Future<Uint8List?> Function(int z, int x, int y)? reader;

  @override
  State<MiniMap> createState() => _MiniMapState();
}

class _MiniMapState extends State<MiniMap> {
  List<_Shape> _shapes = const [];
  late final (int, double, double, double, double) _box = _fit();

  static const _kinds = [
    'water', 'park', 'waterway', 'path', 'minor', 'tertiary', 'secondary',
    'primary', 'trunk', 'motorway', 'rail', //
  ];

  (int, double, double, double, double) _fit() {
    var a0 = 90.0, a1 = -90.0, o0 = 180.0, o1 = -180.0;
    for (final l in widget.lines) {
      for (final p in l) {
        a0 = math.min(a0, p[0]);
        a1 = math.max(a1, p[0]);
        o0 = math.min(o0, p[1]);
        o1 = math.max(o1, p[1]);
      }
    }
    var z = 14;
    for (; z > 3; z--) {
      final (x0, y0) = _tileXY(a1, o0, z);
      final (x1, y1) = _tileXY(a0, o1, z);
      if (x1 - x0 < 2.6 && y1 - y0 < 2.6) break;
    }
    final (x0, y0) = _tileXY(a1, o0, z);
    final (x1, y1) = _tileXY(a0, o1, z);
    return (z, x0, y0, x1, y1);
  }

  static (double, double) _tileXY(double lat, double lon, int z) {
    final n = (1 << z).toDouble();
    final r = lat.clamp(-85.0, 85.0) * math.pi / 180;
    return (
      (lon + 180) / 360 * n,
      (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n,
    );
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final engine = MapLibreMapController.live?.engine;
    final read = engine == null
        ? MiniMap.reader
        : (int z, int x, int y) => engine.readTile('openmaptiles', z, x, y);
    if (read == null) return;
    final (z, x0, y0, x1, y1) = _box;
    final n = 1 << z;
    final want = [
      for (var x = x0.floor() - 1; x <= x1.floor() + 1; x++)
        for (var y = y0.floor() - 1; y <= y1.floor() + 1; y++)
          if (y >= 0 && y < n) (x, y),
    ];
    final got = await Future.wait([
      for (final (x, y) in want)
        (engine == null ? read(z, x % n, y) : read(z, x % n, y).timeout(const Duration(seconds: 8)))
            .then((b) => b == null || b.isEmpty ? null : (x, y, b))
            .catchError((_) => null),
    ]);
    final tiles = [for (final t in got) ?t];
    if (tiles.isEmpty || !mounted) return;
    final shapes = engine == null
        ? [for (final t in tiles) ..._read(t, z)]
        : await _readAll(tiles, z);
    if (mounted) setState(() => _shapes = shapes);
  }

  static Future<List<_Shape>> _readAll(List<(int, int, Uint8List)> tiles, int z) =>
      Isolate.run(() => [for (final t in tiles) ..._read(t, z)]);

  static List<_Shape> _read((int, int, Uint8List) t, int z) {
    final least = z >= 12 ? 3 : z >= 10 ? 4 : z >= 8 ? 6 : 7;
    final tile = MvtTile.decode(t.$3);
    final out = <_Shape>[];
    final sink = GeometrySink();
    void take(String layer, int? Function(Map<String, Object?>) kindOf, bool fill) {
      final l = tile.layers[layer];
      if (l == null) return;
      for (final f in l.features) {
        if (fill ? f.type != 3 : f.type != 2) continue;
        final k = kindOf(f.allTags(l));
        if (k == null) continue;
        sink.clear();
        f.readGeometry(sink);
        if (sink.coordCount < 4) continue;
        final xy = Float32List(sink.coordCount);
        for (var i = 0; i < sink.coordCount; i += 2) {
          xy[i] = t.$1 + sink.coords[i] / l.extent;
          xy[i + 1] = t.$2 + sink.coords[i + 1] / l.extent;
        }
        out.add((k, fill, xy, Int32List.fromList(sink.ringStarts)));
      }
    }

    take('water', (_) => 0, true);
    take('park', (_) => 1, true);
    take('landcover', (g) => const {'wood', 'grass', 'forest'}.contains(g['class']) ? 1 : null, true);
    take('waterway', (_) => 2, false);
    take('transportation', (g) {
      final i = _kinds.indexOf(switch (g['class']) {
        'motorway' => 'motorway',
        'trunk' => 'trunk',
        'primary' => 'primary',
        'secondary' => 'secondary',
        'tertiary' => 'tertiary',
        'minor' || 'service' => 'minor',
        'path' || 'track' => 'path',
        'rail' => 'rail',
        _ => '',
      });
      return i < 0 || (i < least && i != 10) || (i == 10 && z < 11) ? null : i;
    }, false);
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.theme.map;
    final painter = _MiniPainter(
          shapes: _shapes,
          box: _box,
          lines: widget.lines,
          ends: widget.ends,
          colors: [
            _hex(m.water),
            _hex(m.park),
            _hex(m.waterway),
            _hex(m.path),
            _hex(m.minorRoad),
            _hex(m.tertiary),
            _hex(m.secondary),
            _hex(m.primaryRoad),
            _hex(m.trunk),
            _hex(m.motorway),
            _hex(m.rail),
          ],
          ground: _hex(m.background),
          route: _hex(m.route),
          casing: _hex(m.routeCasing),
        );
    return RepaintBoundary(
      child: LayoutBuilder(builder: (context, box) {
        final size = box.biggest;
        if (_shapes.isNotEmpty && size.isFinite && !size.isEmpty) {
          final key = Object.hash(identityHashCode(_shapes), identityHashCode(widget.lines),
              identityHashCode(widget.theme), size);
          if (key != _shotKey) {
            _shotKey = key;
            _snap(painter, size, MediaQuery.devicePixelRatioOf(context), key);
          }
          if (_shot case final img? when _shotOf == key) {
            return RawImage(image: img, fit: BoxFit.fill, width: size.width, height: size.height);
          }
        }
        return CustomPaint(size: Size.infinite, painter: painter);
      }),
    );
  }

  // A still picture of the map: drawing its many lines again in every
  // frame of a scroll is what made the list stutter.
  ui.Image? _shot;

  @override
  void dispose() {
    _shot?.dispose();
    super.dispose();
  }
  int? _shotKey, _shotOf;

  Future<void> _snap(_MiniPainter painter, Size size, double dpr, int key) async {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..scale(dpr);
    painter.paint(canvas, size);
    final pic = rec.endRecording();
    final img = await pic.toImage((size.width * dpr).round(), (size.height * dpr).round());
    pic.dispose();
    if (!mounted || key != _shotKey) {
      img.dispose();
      return;
    }
    final old = _shot;
    setState(() {
      _shot = img;
      _shotOf = key;
    });
    old?.dispose();
  }
}

class _MiniPainter extends CustomPainter {
  _MiniPainter({
    required this.shapes,
    required this.box,
    required this.lines,
    required this.ends,
    required this.colors,
    required this.ground,
    required this.route,
    required this.casing,
  });

  final List<_Shape> shapes;
  final (int, double, double, double, double) box;
  final List<List<List<double>>> lines;
  final bool ends;
  final List<Color> colors;
  final Color ground, route, casing;

  static const _widths = [0, 0, 1.2, 0.8, 1.0, 1.4, 1.8, 2.2, 2.6, 3.0, 0.8];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = ground);
    final (z, x0, y0, x1, y1) = box;
    const pad = 22.0;
    final w = math.max(x1 - x0, 1e-6), h = math.max(y1 - y0, 1e-6);
    final s = math.min((size.width - pad * 2) / w, (size.height - pad * 2) / h);
    final dx = (size.width - w * s) / 2 - x0 * s, dy = (size.height - h * s) / 2 - y0 * s;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final thin = (z / 14).clamp(0.5, 1.0);
    for (final (k, fill, xy, rings) in shapes) {
      final path = Path()..fillType = PathFillType.evenOdd;
      for (var r = 0; r + 1 < rings.length; r++) {
        final a = rings[r], b = rings[r + 1];
        if (b - a < 2) continue;
        path.moveTo(xy[a * 2] * s + dx, xy[a * 2 + 1] * s + dy);
        for (var i = a + 1; i < b; i++) {
          path.lineTo(xy[i * 2] * s + dx, xy[i * 2 + 1] * s + dy);
        }
        if (fill) path.close();
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = k > 2 && z < 11 ? colors[k].withValues(alpha: k >= 8 ? 0.7 : 0.4) : colors[k]
          ..isAntiAlias = true
          ..style = fill ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = _widths[k] * thin
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    Offset at(List<double> p) {
      final n = (1 << z).toDouble();
      final r = p[0] * math.pi / 180;
      final tx = (p[1] + 180) / 360 * n;
      final ty = (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n;
      return Offset(tx * s + dx, ty * s + dy);
    }

    for (final (paint, width) in [(casing, 7.0), (route, 4.0)]) {
      final p = Paint()
        ..color = paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = lines.length > 30 ? width * 0.5 : width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      for (final l in lines) {
        if (l.length < 2) continue;
        final path = Path()..moveTo(at(l.first).dx, at(l.first).dy);
        for (var i = 1; i < l.length; i++) {
          final o = at(l[i]);
          path.lineTo(o.dx, o.dy);
        }
        canvas.drawPath(path, p);
      }
    }
    if (ends && lines.isNotEmpty && lines.first.length > 1) {
      final l = lines.first;
      canvas.drawCircle(at(l.first), 7, Paint()..color = casing);
      canvas.drawCircle(at(l.first), 4.5, Paint()..color = Colors.white);
      canvas.drawCircle(at(l.last), 8, Paint()..color = Colors.white);
      canvas.drawCircle(at(l.last), 5.5, Paint()..color = const Color(0xFFE5484D));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MiniPainter o) => !identical(o.shapes, shapes) || !identical(o.lines, lines);
}
