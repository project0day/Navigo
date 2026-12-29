import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/places/search_text.dart';
import 'package:navigo/route/route_service.dart';
import 'package:navigo/route/turn_photos.dart';

void main() {
  test('words that narrow a kind down', () {
    final cases = {
      'бесплатная парковка': ('parking', {'free'}),
      'аптека открыта сейчас': ('pharmacy', {'open'}),
      'pharmacie ouverte': ('pharmacy', {'open'}),
      'toilets 24/7': ('toilets', {'always'}),
      'круглосуточная аптека': ('pharmacy', {'always'}),
      'заправка по пути': ('fuel', {'along'}),
      'free parking': ('parking', {'free'}),
      'tankstelle unterwegs': ('fuel', {'along'}),
      'farmacia abierta ahora': ('pharmacy', {'open'}),
      'парковка': ('parking', <String>{}),
    };
    cases.forEach((q, want) {
      final k = kindIn(q);
      expect(k?.kind, want.$1, reason: q);
      expect(k?.wants, want.$2, reason: q);
      expect(k?.where, '', reason: q);
    });
    expect(kindIn('open space'), isNull);
    expect(kindIn('кафе в лионе')?.where, 'лионе');
  });

  test('only real turns get a picture', () {
    RouteStep s(String m) =>
        RouteStep(name: '', maneuver: m, meters: 0, seconds: 0, lat: 0, lon: 0);
    expect(TurnPhotos.worth(s('turn|left')), isTrue);
    expect(TurnPhotos.worth(s('roundabout|right|2')), isTrue);
    expect(TurnPhotos.worth(s('depart|')), isFalse);
    expect(TurnPhotos.worth(s('arrive|')), isFalse);
    expect(TurnPhotos.worth(s('continue|straight')), isFalse);
  });
}
