/// Dart end of `navigo/nav`: the guidance notification and the app window.
library;

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// What the guidance notification shows.
class NavNote {
  const NavNote({
    required this.title,
    required this.text,
    required this.progress,
    required this.eta,
    required this.etaLabel,
    required this.done,
    required this.left,
    required this.sound,
    required this.soundOn,
    required this.stop,
    required this.icon,
  });

  final String title, text, eta, etaLabel, done, left, sound, stop;

  /// Part of the trip behind, 0–1.
  final double progress;
  final bool soundOn;
  final IconData icon;

  String get sig => [
        title, text, eta, done, left, soundOn, (progress * 200).round(),
      ].join('|');
}

class NavNotifications {
  NavNotifications._();

  static const MethodChannel _ch = MethodChannel('navigo/nav');

  /// [action]: a notification button, "sound" or "stop".
  /// [pip]: the app went into or out of the small window.
  /// [window]: guidance outlived its window and has got a new one.
  static void listen({
    required void Function(String) action,
    required void Function(bool) pip,
    required void Function() window,
  }) {
    _ch.setMethodCallHandler((c) async {
      switch (c.method) {
        case 'action':
          action(c.arguments as String);
        case 'pip':
          pip(c.arguments == true);
        case 'window':
          window();
      }
    });
  }

  static Future<void> _call(String method, [Object? args]) async {
    try {
      await _ch.invokeMethod<void>(method, args);
    } catch (_) {}
  }

  /// Notifications and background location, so that guidance goes on with
  /// the screen locked.
  static Future<void> requestPermissions() => _call('requestPermissions');

  /// Notifications only.
  static Future<void> askNotify() => _call('askNotify');

  /// A plain notification. The first call starts the foreground service.
  static Future<void> update({required String title, required String text}) =>
      _call('show', {'title': title, 'text': text});

  static IconData? _iconSent;

  static Future<void> guide(NavNote n) async {
    Uint8List? icon;
    if (_iconSent != n.icon) {
      icon = await _png(n.icon);
      _iconSent = n.icon;
    }
    await _call('show', {
      'title': n.title,
      'text': n.text,
      'progress': n.progress,
      'eta': n.eta,
      'etaLabel': n.etaLabel,
      'done': n.done,
      'left': n.left,
      'sound': n.sound,
      'soundOn': n.soundOn,
      'stop': n.stop,
      'icon': ?icon,
    });
  }

  static Future<Uint8List?> _png(IconData icon) async {
    const size = 120.0;
    final rec = ui.PictureRecorder();
    final p = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size,
          height: 1,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: Colors.white,
          fontVariations: const [ui.FontVariation('wght', 600)],
        ),
      ),
    )..layout();
    p.paint(Canvas(rec), Offset((size - p.width) / 2, (size - p.height) / 2));
    final pic = rec.endRecording();
    final img = await pic.toImage(size.toInt(), size.toInt());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    pic.dispose();
    img.dispose();
    p.dispose();
    return data?.buffer.asUint8List();
  }

  static Future<void> stop() => _call('stop');

  static Future<void> keepScreenOn(bool on) => _call('keepScreenOn', {'on': on});

  /// Whether leaving the app shrinks it to a small window.
  static Future<void> allowPip(bool on) => _call('pip', on);

  /// Steps aside without closing.
  static Future<void> leaveApp() => _call('leave');

  /// Asks where to save [text]; false when the user changed their mind.
  static Future<bool> saveFile(String name, String text) async =>
      await _files.invokeMethod<String>(
          'saveFile', {'name': name, 'text': text}) !=
      null;

  static Future<String?> openFile() => _files.invokeMethod<String>('openFile');

  /// Path of a picked picture, made small and square.
  static Future<String?> pickFace() => _files.invokeMethod<String>('face');

  static const _files = MethodChannel('navigo/nav');

  static Future<void> shareText(String title, String text) =>
      _call('share', {'title': title, 'text': text});
}
