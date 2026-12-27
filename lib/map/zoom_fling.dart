/// Dart end of the native pinch momentum (ZoomFling.kt).
library;

import 'package:flutter/services.dart';

import '../core/dlog.dart';

class ZoomFling {
  ZoomFling({required this.onCam, required this.onTouch}) {
    _ch.setMethodCallHandler((c) async {
      if (c.method == 'log') DLog.w('zoom', '${c.arguments}');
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
    } catch (e) {
      DLog.w('zoom', 'attach failed $e');
    }
  }

  void down() {
    onTouch();
    if (_fingers++ == 0) _ch.invokeMethod<void>('down').ignore();
  }

  void up() {
    if (_fingers > 0) _fingers--;
  }
}
