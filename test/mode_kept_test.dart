import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the last way of travel is kept', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(() async {
      Future<AppState> open() async {
        final s = AppState();
        while (!s.loaded) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        return s;
      }

      final first = await open();
      expect(first.mode, TravelMode.car);
      await first.setMode(TravelMode.foot);
      expect((await open()).mode, TravelMode.foot);
    });
  });
}
