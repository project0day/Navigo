/// Dart end of the native guidance camera (NavCam.kt).
library;

import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../core/dlog.dart';

class NavCam {
  NavCam({required this.onReleased}) {
    _ch.setMethodCallHandler((c) async {
      if (c.method == 'released') {
        following = false;
        onReleased();
      }
      if (c.method == 'log') DLog.w('navcam', '${c.arguments}');
    });
  }

  /// A finger took the map over.
  final void Function() onReleased;

  static const _ch = MethodChannel('navigo/cam');

  /// The native marker is on the map; false means the plain one is used.
  bool live = false;
  bool running = false;
  bool following = false;

  static Float64List _flat(List<List<double>> line) {
    final out = Float64List(line.length * 2);
    for (var i = 0; i < line.length; i++) {
      out[2 * i] = line[i][0];
      out[2 * i + 1] = line[i][1];
    }
    return out;
  }

  Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _ch.invokeMethod<T>(method, args);
    } catch (e) {
      DLog.w('navcam', '$method failed $e');
      return null;
    }
  }

  Future<void> start(String image, List<List<double>> line) async {
    running = true;
    live = await _call<bool>(
            'start', {'image': image, 'line': _flat(line)}) ??
        false;
    DLog.w('navcam', 'start puck=$live points=${line.length}');
  }

  Future<void> route(List<List<double>> line) => _call('route', _flat(line));

  /// After a style or map rebuild.
  Future<void> style() async {
    if (!running) return;
    live = await _call<bool>('style') ?? false;
    DLog.w('navcam', 'style puck=$live');
    if (following) await _call('follow', true);
  }

  Future<void> fix({
    required bool onRoute,
    required double s,
    required double lat,
    required double lon,
    required double speed,
    required double bearing,
    required double zoom,
    required double tilt,
  }) =>
      _call(
        'fix',
        Float64List.fromList(
            [onRoute ? 1 : 0, s, lat, lon, speed, bearing, zoom, tilt]),
      );

  Future<void> follow(bool on) {
    following = on;
    return _call('follow', on);
  }

  /// North up and flat, for a map nobody is steering.
  Future<void> level() => _call('level');

  Future<void> north(bool on) => _call('north', on);

  Future<void> stop() {
    running = false;
    live = false;
    following = false;
    return _call('stop');
  }
}
