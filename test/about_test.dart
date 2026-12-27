import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/core/strings.dart';
import 'package:navigo/ui/about_page.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final lang in ['ru', 'en', 'fr', 'es', 'de']) {
    testWidgets('about in $lang', (t) async {
      SharedPreferences.setMockInitialValues({'lux.lang': lang});
      S.current = Locale(lang);
      t.view.physicalSize = const Size(1080, 6000);
      t.view.devicePixelRatio = 2.75;
      addTearDown(t.view.reset);
      Future<void> put(Widget w) async {
        await t.pumpWidget(ChangeNotifierProvider(
            create: (_) => AppState(), child: MaterialApp(home: w)));
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull);
        // An untranslated key shows up as itself.
        expect(find.textContaining(RegExp(r'^(ab|data)[A-Z]\w+$')), findsNothing);
      }

      await put(const AboutPage());
      expect(find.textContaining(kAppVersion), findsOneWidget);
      expect(find.text('github.com/project0day/Navigo'), findsOneWidget);
      await put(const DataPage());
      expect(find.textContaining('OpenStreetMap'), findsOneWidget);
    });
  }
}
