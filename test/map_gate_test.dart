import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/map_gate.dart';

void main() {
  test('a hidden or waking map is not asked', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final g = MapGate.I;
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
    ]) {
      g.note(s);
      expect(await g.ready(), isFalse);
    }
    g.note(AppLifecycleState.resumed);
    final t = Stopwatch()..start();
    expect(await g.ready(), isTrue);
    expect(t.elapsedMilliseconds, greaterThan(800));
    g.note(AppLifecycleState.inactive);
    g.note(AppLifecycleState.resumed);
    final waiting = g.ready();
    g.note(AppLifecycleState.paused);
    expect(await waiting, isFalse);
    g.note(AppLifecycleState.resumed);
  });
}
