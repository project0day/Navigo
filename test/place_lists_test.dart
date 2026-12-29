import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/ui/place_editor.dart';
import 'package:navigo/ui/place_lists.dart';
import 'package:navigo/ui/saved_sheet.dart';
import 'package:navigo/ui/widgets.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _cafe = LuxPlace(name: 'Café', lat: 48.86, lon: 2.33, kind: 'poi');

void main() {
  late AppState st;
  setUp(() async {
    SharedPreferences.setMockInitialValues({'lux.lang': 'ru'});
    st = AppState();
    await pumpEventQueue();
  });

  test('places keep their lists, a dropped list keeps its places', () async {
    await st.saveFavorite(_cafe.copyWith(kind: 'favorite', lists: ['food', 'x']));
    st.saveList(const PlaceList(id: 'x', name: 'Mine', icon: 'heart'));
    final copy = await st.exportPlaces();
    final again = AppState();
    await pumpEventQueue();
    expect([for (final l in again.lists) l.id], ['want', 'food', 'x']);
    expect(again.inList('x').single.name, 'Café');
    await again.dropList('x');
    expect(again.favorites.single.lists, ['food']);
    SharedPreferences.setMockInitialValues({});
    final other = AppState();
    await pumpEventQueue();
    await other.importPlaces(copy);
    expect(other.lists.last.name, 'Mine');
    expect(other.inList('x').length, 1);
    expect(jsonDecode(copy)['lists'], hasLength(3));
  });

  testWidgets('a place goes into a list and is found there', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: st,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Builder(
          builder: (c) => Scaffold(
            body: Column(children: [
              const SizedBox(height: 40),
              TextButton(
                  onPressed: () => editPlace(c, _cafe), child: const Text('e')),
              TextButton(
                  onPressed: () => showSavedSheet(c), child: const Text('s')),
            ]),
          ),
        ),
      ),
    ));
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.text('e'));
    await tap(find.text('Кафе и рестораны'));
    await tap(find.byType(PrimaryButton));
    expect(st.inList('food').single.name, 'Café');
    await tap(find.text('s'));
    await tap(find.text('Хочу посетить'));
    expect(find.text('Café'), findsNothing);
    await t.drag(find.byType(ListChip).first, const Offset(-250, 0));
    await t.pumpAndSettle();
    await tap(find.text('Кафе и рестораны  1'));
    expect(find.text('Café'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
