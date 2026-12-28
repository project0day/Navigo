import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/offline/road_graph.dart';
import 'package:navigo/route/route_service.dart';

void main() {
  final vh = Platform.environment['VH']!;
  test('Lyon is unpacked and its route is read', () async {
    final all = RoadGraph.parseIndex(File('$vh/idx.json').readAsStringSync());
    final a = RoadGraph.around(all, 45.7578, 4.8351)!;
    print('areas=${all.length} here=${a.id} ${a.name}');
    final s = Stopwatch()..start();
    final files = await RoadGraph.unpack('$vh/lyon.tar.gz', '$vh/app', all.firstWhere((a) => a.id == 'fr-47').sha);
    print('files=${files.length} ${s.elapsedMilliseconds}ms');
    for (final r in RouteService.parseValhalla(jsonDecode(File('$vh/t/city.json').readAsStringSync()) as Map<String, dynamic>)) {
      print('${r.meters.round()}m ${r.seconds.round()}s ${r.steps.map((s) => '${s.maneuver}:${s.road}:${s.lanes.length}').take(8).join(' > ')}');
    }
  }, timeout: const Timeout(Duration(seconds: 80)));
  test('a small area comes over the net, even half of it', () async {
    final all = RoadGraph.parseIndex(File('$vh/idx.json').readAsStringSync());
    final a = all.firstWhere((a) => a.id == 'fr-2');
    final dir = Directory('$vh/net/graph')..createSync(recursive: true);
    final got = await HttpClient().getUrl(Uri.parse(a.url)).then((r) { r.headers.set('range', 'bytes=0-4999999'); return r.close(); });
    final part = File('${dir.path}/fr-2.part')..writeAsBytesSync(await got.expand((b) => b).toList());
    File('${dir.path}/fr-2.tag').writeAsStringSync(a.sha);
    print('part=${part.lengthSync()} of ${a.bytes}');
    final g = RoadGraph(root: Directory('$vh/net'));
    await g.download(a);
    print('installed=${g.installed.map((e) => e.id)}');
  }, timeout: const Timeout(Duration(seconds: 80)));
}
