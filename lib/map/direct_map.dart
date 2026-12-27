import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl_platform_interface/maplibre_gl_platform_interface.dart';

import '../core/dlog.dart';

/// Puts the map on the screen as its own system layer. Otherwise it is drawn
/// to a virtual display first and copied into every Flutter frame.
class DirectMap extends MapLibreMethodChannel {
  /// Flutter cannot read the pixels of such a map: no blur over it, no copies.
  static bool on = false;

  static Future<void> init() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      on = await HybridAndroidViewController.checkIfSupported()
          .timeout(const Duration(seconds: 2));
    } catch (e) {
      DLog.w('map', 'direct check failed $e');
    }
    DLog.w('map', 'direct=$on');
    if (on) MapLibrePlatform.createInstance = DirectMap.new;
  }

  /// Stops the map where it is: latitude, longitude, zoom, bearing and tilt.
  static Future<List<double>?> settle() =>
      const MethodChannel('navigo/zoom').invokeMethod<List<double>>('settle');

  /// The map's pixels, [scale] times the screen size; null while it is away.
  /// With [keep] it is also stored for the next start, see LastMap.
  static Future<ui.Image?> shot(double scale, {String? keep}) async {
    final m = await const MethodChannel('navigo/zoom')
        .invokeMapMethod<String, Object?>('shot', {'scale': scale, 'keep': keep});
    if (m == null) return null;
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(m['px']! as Uint8List, m['w']! as int,
        m['h']! as int, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }

  static const _type = 'plugins.flutter.io/maplibre_gl';

  @override
  Widget buildView(
    Map<String, dynamic> creationParams,
    OnPlatformViewCreatedCallback onPlatformViewCreated,
    Set<Factory<OneSequenceGestureRecognizer>>? gestureRecognizers,
  ) =>
      PlatformViewLink(
        viewType: _type,
        surfaceFactory: (_, controller) => AndroidViewSurface(
          controller: controller as AndroidViewController,
          gestureRecognizers: gestureRecognizers ?? const {},
          hitTestBehavior: PlatformViewHitTestBehavior.opaque,
        ),
        onCreatePlatformView: (params) {
          final c = PlatformViewsService.initHybridAndroidView(
            id: params.id,
            viewType: _type,
            layoutDirection: TextDirection.ltr,
            creationParams: creationParams,
            creationParamsCodec: const StandardMessageCodec(),
            onFocus: () => params.onFocusChanged(true),
          )
            ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
            ..addOnPlatformViewCreatedListener(onPlatformViewCreated);
          unawaited(c.create());
          return c;
        },
      );
}
