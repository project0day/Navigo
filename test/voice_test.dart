import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/voice/numbers.dart';
import 'package:navigo/voice/voice_packs.dart';

void main() {
  test('numbers are read as people say them', () {
    expect(spell('Через 300 метров', 'ru'), 'Через триста метров');
    expect(spell('Через 1,5 километра', 'ru'), 'Через полтора километра');
    expect(spell('Через 2,5 километра', 'ru'), 'Через два с половиной километра');
    expect(spell('Через 1,2 километра', 'ru'), 'Через один и две десятых километра');
    expect(spell('ограничение 90', 'ru'), 'ограничение девяносто');
    expect(spell('Rue du 8 Mai 1945', 'ru'),
        'Rue du восемь Mai тысяча девятьсот сорок пять');
    expect(spell('на A86, 15 метров', 'ru'), 'на A86, пятнадцать метров');
    expect(spell('Dans 1,5 kilomètre', 'fr'), 'Dans 1 virgule 5 kilomètre');
    expect(spell('In 1.5 kilometres', 'en'), 'In 1.5 kilometres');
  });

  test('the voice of many is the first choice in each language', () {
    for (final l in ['ru', 'en', 'fr', 'es', 'de']) {
      expect(VoicePacks.forLang(l).first.speakers, 10);
      expect(VoicePacks.forLang(l).length, 2);
    }
    final p = VoicePacks.many;
    expect(p.url(p.model), endsWith('/resolve/main/vector_estimator.int8.onnx'));
    expect(p.totalBytes, 145295768);
  });
}
