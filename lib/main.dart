import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import 'app_shell.dart';
import 'core/app_state.dart';
import 'core/dlog.dart';
import 'map/gl/gl.dart' show tidyTiles, tileFolder;

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  DLog.init();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
  );
  // Not the cache folder: maps saved for the road must stay.
  // Out of the backup too, which would be too large with them.
  tileFolder =
      '${(await getApplicationSupportDirectory()).parent.path}/no_backup/tiles';
  Timer(const Duration(seconds: 40), () => unawaited(tidyTiles()));
  final state = AppState();
  // The first frame is the map itself, not a passing screen.
  if (!state.loaded) {
    binding.deferFirstFrame();
    var waits = true;
    void go() {
      if (!waits || !state.loaded) return;
      waits = false;
      state.removeListener(go);
      binding.allowFirstFrame();
    }

    state.addListener(go);
  }
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['fluentui-emoji'],
        await rootBundle.loadString('assets/places/LICENSE'));
  });
  runApp(
    ChangeNotifierProvider(
      create: (_) => state,
      child: const NavigoApp(),
    ),
  );
}
