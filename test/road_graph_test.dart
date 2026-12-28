import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/offline/road_graph.dart';
import 'package:navigo/route/route_service.dart';

Uint8List tar(Map<String, List<int>> files) {
  final b = BytesBuilder();
  files.forEach((name, data) {
    final h = Uint8List(512);
    h.setAll(0, ascii.encode(name));
    h.setAll(124, ascii.encode(data.length.toRadixString(8).padLeft(11, '0')));
    h[156] = 0x30;
    b.add(h);
    b.add(data);
    b.add(Uint8List((512 - data.length % 512) % 512));
  });
  b.add(Uint8List(1024));
  return Uint8List.fromList(gzip.encode(b.toBytes()));
}

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('graph'));
  tearDown(() => dir.delete(recursive: true));

  const near = '2/000/781/220.gph', shared = '1/048/784.gph', far = '2/000/781/221.gph';
  final one = tar({shared: List.filled(700, 1), near: List.generate(5000, (i) => i % 251), '../x.gph': [1, 2]});
  final two = tar({shared: List.filled(700, 1), far: [9, 9, 9]});

  Map<String, Object> area(String id, Uint8List file, {String rev = '2026-10-25'}) => {
        'id': id,
        'name': '$id area',
        'country': 'FR',
        'bounds': {'south': 45.0, 'west': 4.0, 'north': 46.0, 'east': 5.0},
        'downloadBytes': file.length,
        'sha256': '${sha256.convert(file)}',
        'url': 'https://github.com/vincenzobpt/MOTO-HUB-road-data/releases/download/valhalla-france/$id.tar.gz',
        'rev': rev,
        'tileSet': 'france',
        'format': 'valhalla-3.9.1',
      };

  RoadGraph graph({Uint8List? spoiled}) => RoadGraph(
        root: dir,
        client: MockClient((r) async => http.Response.bytes(
            spoiled ?? (r.url.path.endsWith('one.tar.gz') ? one : two), 200)),
      );

  test('squares are named as the router names them', () {
    expect(RoadGraph.tileFile(45.7578, 4.8351), '2/000/782/659.gph.gz');
    expect(RoadGraph.tileFile(45.6, 4.6), '2/000/781/218.gph.gz');
  });

  test('an area is unpacked, found again and shares files with its neighbour', () async {
    final g = graph();
    final a = RoadArea.read(area('one', one))!, b = RoadArea.read(area('two', two))!;
    await g.download(a);
    await g.download(b);
    final folder = '${dir.path}/graph/france_2026-10-25';
    expect(gzip.decode(File('$folder/$near.gz').readAsBytesSync()), List.generate(5000, (i) => i % 251));
    expect(gzip.decode(File('$folder/$far.gz').readAsBytesSync()), [9, 9, 9]);
    expect(File('${dir.path}/graph/x.gph.gz').existsSync(), isFalse);
    expect(File('${dir.path}/graph/one.part').existsSync(), isFalse);

    final again = graph();
    await again.load();
    expect(again.installed.length, 2);
    expect(await again.folderFor([(45.6, 5.1), (45.6, 5.4)]), isNotNull);
    expect(await again.folderFor([(45.6, 5.1), (48.8, 2.3)]), isNull);

    await again.delete('one');
    expect(File('$folder/$near.gz').existsSync(), isFalse);
    expect(File('$folder/$shared.gz').existsSync(), isTrue);
    await again.delete('two');
    expect(Directory(folder).existsSync(), isFalse);
  });

  test('a spoiled file is not installed and does not stay', () async {
    final bad = Uint8List.fromList(one)..[40] ^= 255;
    final g = graph(spoiled: bad);
    await expectLater(g.download(RoadArea.read(area('one', one))!), throwsFormatException);
    expect(g.has('one'), isFalse);
    expect(g.progress('one'), isNull);
    expect(File('${dir.path}/graph/one.part').existsSync(), isFalse);
  });

  test('entries that point elsewhere are refused', () {
    expect(RoadArea.read({...area('one', one), 'url': 'https://example.org/a'}), isNull);
    expect(RoadArea.read({...area('one', one), 'tileSet': '../..'}), isNull);
    expect(RoadArea.read({...area('one', one), 'format': 'other-1'}), isNull);
  });

  test('the request carries the heading and drops the hard ban on tolls', () {
    final r = RouteService.valhallaRequest(
      mode: TravelMode.car,
      points: const [(45.1, 4.1), (45.2, 4.2)],
      options: const RouteOptions(avoidTolls: true),
      alternatives: true,
      heading: 370,
    );
    final j = jsonDecode(r) as Map;
    expect((j['locations'] as List).first['heading'], 10);
    expect(j['alternates'], 2);
    expect(j['costing_options']['auto']['exclude_tolls'], true);
    expect((jsonDecode(RouteService.softTolls(r)) as Map)['costing_options']['auto'], {'use_tolls': 0});
  });
}
