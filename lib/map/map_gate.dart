import 'package:flutter/widgets.dart';

/// Tells when the map can be asked what it shows. A question put while the app
/// is hidden or just coming back is never answered and freezes the whole app.
class MapGate {
  MapGate._() {
    AppLifecycleListener(onStateChange: note);
  }
  static final MapGate I = MapGate._();

  static const _settle = Duration(milliseconds: 900);
  bool _up = true;
  final Stopwatch _since = Stopwatch()..start();

  void note(AppLifecycleState s) {
    final up = s == AppLifecycleState.resumed;
    if (up && !_up) _since.reset();
    _up = up;
  }

  /// Waits for a map that has just come back; false when it is not on screen.
  Future<bool> ready() async {
    while (_up && _since.elapsed < _settle) {
      await Future<void>.delayed(_settle - _since.elapsed);
    }
    return _up;
  }
}
