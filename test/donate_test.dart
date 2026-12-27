import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/core/strings.dart';
import 'package:navigo/ui/donate_page.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('addresses are the checked ones', () {
    expect([for (final c in kCoins) c.address], [
      'bc1qlp2l088jrcj9k970ngrdst2y6ep7st3pqydnt7',
      '0xfFf9ADb3C3043B1ACdbA7A03390d3d290466698f',
      'UQAvfvh141q7M2ZmPE6YCmTFQW6pdoUXVTGrM2YBpt4iqOBF',
    ]);
    for (final c in kCoins) {
      expect(c.link, contains(c.address));
      if (c.comment != null) expect(c.link, endsWith('?text=${c.comment}'));
    }
  });

  for (final lang in ['ru', 'en', 'fr', 'es', 'de']) {
    testWidgets('every coin opens and is copied, $lang', (t) async {
      SharedPreferences.setMockInitialValues({'lux.lang': lang});
      S.current = Locale(lang);
      t.view.physicalSize = const Size(1080, 5000);
      t.view.devicePixelRatio = 2.75;
      addTearDown(t.view.reset);
      String? copied;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (c) async {
        if (c.method == 'Clipboard.setData') copied = c.arguments['text'];
        return null;
      });
      await t.pumpWidget(ChangeNotifierProvider(
        create: (_) => AppState(),
        child: const MaterialApp(home: DonatePage()),
      ));
      await t.pump(const Duration(milliseconds: 300));
      for (final c in kCoins) {
        await t.tap(find.text(c.name));
        await t.pumpAndSettle();
        expect(find.textContaining(RegExp(r'^donate[A-Z]')), findsNothing);
        await t.tap(
            find.byWidgetPredicate((w) => w is FilledButton));
        await t.pump();
        expect(copied, c.address);
        expect(find.textContaining('126120282'),
            c.comment == null ? findsNothing : findsOneWidget);
        expect(t.takeException(), isNull);
      }
    });
  }
}
