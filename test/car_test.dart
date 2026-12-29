import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/core/car_spot.dart';
import 'package:navigo/map/landmarks.dart';
import 'package:navigo/ui/car_sheet.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppState> _state() async {
  SharedPreferences.setMockInitialValues({});
  final st = AppState();
  for (var i = 0; i < 50 && !st.loaded; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  return st;
}

void main() {
  test('floor, spot and time survive a restart and a slip of the finger', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final st = await _state();
    await parkHere(st, (lat: 48.8566, lon: 2.3522, rough: false));
    await st.setSpot(st.spot!.copyWith(floor: -3, place: '401'));
    expect(st.spot!.short, '−3 · 401');

    // The radio marks the same stop once more: nothing written is lost.
    await parkHere(st, (lat: 48.8567, lon: 2.3523, rough: true));
    expect(st.spot!.short, '−3 · 401');

    final again = AppState();
    while (!again.loaded) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(again.car, isNotNull);
    expect(again.spot!.floor, -3);

    await again.setCar(null);
    expect(again.spot, isNull);
    await again.bringCarBack();
    expect(again.spot!.place, '401');

    // Another town is another stop.
    await parkHere(again, (lat: 52.52, lon: 13.405, rough: false));
    expect(again.spot!.blank, isTrue);
  });

  test('a copy carries the car and the settings', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final st = await _state();
    await parkHere(st, (lat: 48.8566, lon: 2.3522, rough: false));
    await st.setSpot(st.spot!.copyWith(floor: -2));
    await st.setRise(false);
    final text = await st.exportPlaces();
    final other = await _state();
    await other.importPlaces(text);
    expect(other.spot!.floor, -2);
    expect(other.riseOn, isFalse);
    await other.setRise(true);
  });

  testWidgets('one tap marks, one tap sets the floor', (t) async {
    late AppState st;
    await t.runAsync(() async => st = await _state());
    await t.binding.setSurfaceSize(const Size(393, 873));
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: st,
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CarView(
                here: () => (lat: 48.8566, lon: 2.3522, rough: true),
                onRoute: (_) {}),
          ),
        ),
      ),
    ));
    await t.tap(find.byType(FilledButton));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.text(CarSpot.floorText(-3)));
    await t.pump();
    expect(st.spot!.floor, -3);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  test('hospitals, malls and parks of the search server', () {
    Map<String, Object> f(String v, String name, List<double>? box) => {
          'geometry': {'coordinates': [2.35, 48.85]},
          'properties': {'name': name, 'osm_value': v, 'extent': ?box},
        };
    final l = Landmarks.parseQuick({
      'features': [
        f('hospital', 'A', [2.34, 48.853, 2.35, 48.85]),
        f('mall', 'B', [2.34, 48.852, 2.343, 48.85]),
        f('park', 'C', [2.34, 48.8501, 2.3401, 48.85]),
      ],
    });
    expect(l.map((m) => m.kind), ['hospital', 'mall']);
    expect(l.first.from, 11);
  });
}
