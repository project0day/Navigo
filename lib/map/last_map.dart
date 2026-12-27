import 'dart:io';
import 'dart:ui' as ui;

import 'package:path_provider/path_provider.dart';

import '../core/app_state.dart';
import '../core/dlog.dart';

/// The map as it was left. It stands in for the live one while that starts.
class LastMap {
  static ui.Image? _image;
  static String _of = '';

  /// What a picture shows: only the very same view may be replaced by it.
  static String key(String style, LuxCam c) {
    final s = ui.PlatformDispatcher.instance.views.first.physicalSize;
    return '$style|${c.lat.toStringAsFixed(5)},${c.lon.toStringAsFixed(5)}'
        '|${c.zoom.toStringAsFixed(2)}|${c.bearing.toStringAsFixed(1)}'
        '|${c.tilt.toStringAsFixed(1)}|${s.width.round()}x${s.height.round()}';
  }

  static Future<void> load() async {
    try {
      final dir = await getTemporaryDirectory();
      _of = await File('${dir.path}/last_map.txt').readAsString();
      final buf = await ui.ImmutableBuffer.fromFilePath(
          '${dir.path}/last_map.jpg');
      final codec =
          await (await ui.ImageDescriptor.encoded(buf)).instantiateCodec();
      _image = (await codec.getNextFrame()).image;
    } on FileSystemException {
      _of = '';
    } catch (e) {
      DLog.w('map', 'last picture $e');
    }
  }

  /// Hands the picture over once, null when it shows another view.
  static ui.Image? take(String key) {
    final img = _image;
    _image = null;
    if (img != null && key == _of) return img;
    img?.dispose();
    return null;
  }
}
