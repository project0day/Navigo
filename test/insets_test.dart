import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/core/strings.dart';
import 'package:navigo/ui/settings_sheet.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the last row stands above the system bar', (t) async {
    SharedPreferences.setMockInitialValues({'lux.lang': 'ru'});
    S.current = const Locale('ru');
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    t.view.padding = const FakeViewPadding(top: 80, bottom: 132);
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AppState(),
      child: const MaterialApp(home: SettingsPage()),
    ));
    await t.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 6; i++) {
      await t.drag(find.byType(ListView).first, const Offset(0, -1500));
      await t.pump(const Duration(milliseconds: 600));
    }
    final box = t.getRect(find.textContaining('Navigo $kAppVersion'));
    expect(box.bottom, lessThan((2400 - 132) / 2.75 - 20));
  });
}
