/// Numbers in words, for a voice that stumbles over digits.
library;

const _ones = [
  'ноль', 'один', 'два', 'три', 'четыре', 'пять', 'шесть', 'семь', 'восемь',
  'девять', 'десять', 'одиннадцать', 'двенадцать', 'тринадцать',
  'четырнадцать', 'пятнадцать', 'шестнадцать', 'семнадцать', 'восемнадцать',
  'девятнадцать', //
];
const _tens = [
  '', '', 'двадцать', 'тридцать', 'сорок', 'пятьдесят', 'шестьдесят',
  'семьдесят', 'восемьдесят', 'девяносто', //
];
const _hundreds = [
  '', 'сто', 'двести', 'триста', 'четыреста', 'пятьсот', 'шестьсот',
  'семьсот', 'восемьсот', 'девятьсот', //
];
const _tenths = [
  '', 'одна десятая', 'две десятых', 'три десятых', 'четыре десятых',
  'пять десятых', 'шесть десятых', 'семь десятых', 'восемь десятых',
  'девять десятых', //
];

final _number = RegExp(r'(?<![\p{L}\d])(\d{1,4})(?:[.,](\d))?(?![\p{L}\d])', unicode: true);

/// [text] as it is read aloud in [lang].
String spell(String text, String lang) => switch (lang) {
      'ru' => text.replaceAllMapped(_number, (m) {
          final n = int.parse(m[1]!), d = int.parse(m[2] ?? '0');
          if (d == 0) return _whole(n);
          if (d == 5) return n == 1 ? 'полтора' : '${_whole(n)} с половиной';
          return '${_whole(n)} и ${_tenths[d]}';
        }),
      'fr' => _point(text, 'virgule'),
      'de' => _point(text, 'Komma'),
      'es' => _point(text, 'coma'),
      'pt' => _point(text, 'vírgula'),
      'tr' => _point(text, 'virgül'),
      'pl' => _point(text, 'przecinek'),
      _ => text,
    };

String _point(String text, String word) => text.replaceAllMapped(
    _number, (m) => m[2] == null ? m[0]! : '${m[1]} $word ${m[2]}');

String _whole(int n) {
  if (n < 20) return _ones[n];
  final t = n ~/ 1000, r = n % 1000;
  return [
    if (t == 1) 'тысяча' else if (t == 2) 'две тысячи' else if (t > 2)
      '${_ones[t]} ${t < 5 ? 'тысячи' : 'тысяч'}',
    if (r >= 100) _hundreds[r ~/ 100],
    if (r % 100 >= 20) ...[
      _tens[r % 100 ~/ 10],
      if (r % 10 > 0) _ones[r % 10],
    ] else if (r % 100 > 0)
      _ones[r % 100],
  ].join(' ');
}
