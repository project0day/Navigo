import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Diagnostic log: logcat plus a rolling file in the app's external files
/// folder (Android/data/<package>/files/navigo.log), readable over adb.
class DLog {
  static IOSink? _sink;
  static final List<String> _early = [];
  static bool _starting = false;

  static Future<void> init() async {
    if (_starting) return;
    _starting = true;
    try {
      final dir =
          await getExternalStorageDirectory() ?? await getApplicationSupportDirectory();
      final f = File('${dir.path}/navigo.log');
      if (await f.exists() && await f.length() > 2 * 1024 * 1024) {
        await f.rename('${dir.path}/navigo.old.log');
      }
      final s = f.openWrite(mode: FileMode.append);
      s.writeln('---- start ${DateTime.now().toIso8601String()}');
      _early.forEach(s.writeln);
      _early.clear();
      _sink = s;
    } catch (_) {}
  }

  static void w(String tag, String msg) {
    final t = DateTime.now().toIso8601String().substring(11, 23);
    final line = '$t [$tag] $msg';
    debugPrint('NAVLOG $line');
    final s = _sink;
    if (s != null) {
      s.writeln(line);
    } else if (_early.length < 200) {
      _early.add(line);
    }
  }

  static String host(String url) {
    final u = Uri.tryParse(url);
    return u == null ? url : '${u.host}${u.path.length > 40 ? u.path.substring(0, 40) : u.path}';
  }
}
