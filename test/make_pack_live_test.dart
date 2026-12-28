import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/map/landmarks.dart';
import 'package:navigo/map/street_bits.dart';
import 'package:navigo/map/transit_net.dart';
import 'package:navigo/offline/pack.dart';
import 'package:navigo/route/speed_cameras.dart';

/// Turns the tiles of `pack/tool/extract.mjs` into the pack the app reads.
/// IN, OUT and MADE come from the environment.
void main() {
  test('make', () async {
    final env = Platform.environment;
    final kinds = <String, Map<String, String>>{};
    void put(String kind, String key, String text) =>
        (kinds[kind] ??= {})[key] = text == '[]' ? '' : text;
    for (final path in env['IN']!.split(';')) await for (final l in File(path)
        .openRead()
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      final j = jsonDecode(l) as Map<String, dynamic>;
      final kind = j['k'] as String, key = j['key'] as String;
      final e = j['e'] as List? ?? const [];
      switch (kind) {
        case 'bits':
          final parts = StreetBits.split(StreetBits.parse(e));
          final [x, y] = key.split('_').map(int.parse).toList();
          for (var i = 0; i < 4; i++) {
            for (var k = 0; k < 4; k++) {
              put(kind, '${x * 4 + i}_${y * 4 + k}',
                  jsonEncode(parts[(x * 4 + i, y * 4 + k)] ?? const []));
            }
          }
        case 'rail' || 'bus':
          put(kind, key, e.isEmpty ? '' : NetTile.parse(e).encode(short: true));
        case 'land':
          put(kind, key, jsonEncode(Landmarks.parse(e)));
        case 'cams':
          final [a, o] = key.split(',').map(int.parse).toList();
          put(kind, key, jsonEncode([
            for (final c in CameraStore.parse({'elements': e}))
              if ((c.lat / 0.25).floor() == a && (c.lon / 0.25).floor() == o)
                c.toJson(),
          ]));
        default:
          put(kind, key, j['t'] as String);
      }
    }
    final out = File(env['OUT']!)..parent.createSync(recursive: true);
    out.writeAsBytesSync(PackFile.write(env['MADE']!, kinds));
    File(env['OUT']!.replaceAll('.pack', '.txt')).writeAsStringSync(env['MADE']!);
    for (final k in kinds.entries) {
      final t = k.value.values.where((v) => v.isNotEmpty);
      debugPrintLine('${k.key} tiles=${k.value.length} full=${t.length} '
          'text=${t.fold(0, (n, v) => n + v.length) ~/ 1000}K '
          'packed=${t.fold(0, (n, v) => n + zlib.encode(utf8.encode(v)).length) ~/ 1000}K');
    }
    debugPrintLine('file ${out.lengthSync() ~/ 1000}K');
  }, timeout: const Timeout(Duration(minutes: 5)));
}

// ignore: avoid_print
void debugPrintLine(String s) => print(s);
