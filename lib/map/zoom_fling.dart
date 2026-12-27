/// Dart end of the native pinch momentum (ZoomFling.kt).
library;

import 'package:flutter/services.dart';

import '../core/dlog.dart';
import 'map_glass.dart';

class ZoomFling {
  ZoomFling({required this.onCam, required this.onTouch}) {
    MapGlass.on.addListener(_glass);
    _ch.setMethodCallHandler((c) async {
      if (c.method == 'log') DLog.w('zoom', '${c.arguments}');
      if (c.method == 'glass') MapGlass.I.take(c.arguments as Map);
      if (c.method == 'pace') DLog.w('pace', '${c.arguments}');
      if (c.method == 'cam') onCam(c.arguments as List<double>);
    });
  }

  /// Latitude, longitude, zoom, bearing and tilt of each momentum step.
  final void Function(List<double> cam) onCam;
  final void Function() onTouch;

  static const _ch = MethodChannel('navigo/zoom');
  int _fingers = 0;

  Future<void> attach() async {
    try {
      final ok = await _ch.invokeMethod<bool>('attach');
      DLog.w('zoom', 'attach $ok');
      _glass();
    } catch (e) {
      DLog.w('zoom', 'attach failed $e');
    }
  }

  void _glass() {
    if (!MapGlass.on.value) MapGlass.I.clear();
    _ch.invokeMethod<void>('glass', MapGlass.on.value).ignore();
  }

  void down() {
    onTouch();
    if (_fingers++ == 0) _ch.invokeMethod<void>('down').ignore();
  }

  void up() {
    if (_fingers > 0) _fingers--;
  }
}
