/// Text side of the search: comparing words, splitting "what" from "where",
/// recognising kinds of places.
library;

const _accents = {
  'à': 'a', 'â': 'a', 'ä': 'a', 'á': 'a', 'ã': 'a', 'ç': 'c', 'é': 'e',
  'è': 'e', 'ê': 'e', 'ë': 'e', 'î': 'i', 'ï': 'i', 'í': 'i', 'ô': 'o',
  'ö': 'o', 'ó': 'o', 'õ': 'o', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ú': 'u',
  'ÿ': 'y', 'ñ': 'n', 'œ': 'oe', 'æ': 'ae', 'ß': 'ss', 'ё': 'е',
  '-': ' ', "'": ' ', '’': ' ', ',': ' ', '.': ' ', '(': ' ', ')': ' ',
  '·': ' ', '|': ' ', '/': ' ', '«': ' ', '»': ' ', '"': ' ',
};

/// Lower case, no accents, no punctuation.
String fold(String s) {
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    b.write(_accents[ch] ?? ch);
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

const _empty = {
  'de', 'du', 'la', 'le', 'les', 'des', 'et', 'l', 'd', 'a', 'au', 'aux',
  'the', 'of', 'in', 'в', 'на', 'и', 'der', 'die', 'das', 'el', 'en',
};

/// Words that carry meaning.
List<String> tokens(String q) {
  final all = fold(q).split(' ').where((w) => w.isNotEmpty).toList();
  final real = all.where((w) => !_empty.contains(w)).toList();
  return real.isEmpty ? all : real;
}

/// Share of [words] that start a word of [text].
double hits(List<String> words, String text) {
  if (words.isEmpty) return 0;
  final have = fold(text).split(' ');
  var n = 0;
  for (final w in words) {
    if (have.any((h) => h.startsWith(w))) n++;
  }
  return n / words.length;
}

final _settled = RegExp(
    'город|столиц|коммун|муницип|пос[её]л|село|деревн|city|capital|commune|'
    'ville|town|village|ciudad|municip|stadt|gemeinde',
    caseSensitive: false);

/// Wikipedia marks towers and museums as "city" now and then; the short
/// description tells them apart.
bool isTown(String about) => about.isEmpty || _settled.hasMatch(about);

final cyrillic = RegExp(r'[\u0400-\u04FF]');

/// "Paris louvre" may be a town and a thing in it, either way round.
/// Best guesses first; an address with a number is left alone.
List<({String what, String where})> splits(String q) {
  final w = q.trim().split(RegExp(r'[\s,]+')).where((e) => e.isNotEmpty).toList();
  if (w.length < 2 || w.length > 7 || RegExp(r'\d').hasMatch(q)) {
    return const [];
  }
  String join(Iterable<String> s) => s.join(' ');
  // "Gare de Lyon" is one name, "аптека в Париже" is not.
  bool name(String what) => RegExp(r"(^|[\s'’])(de|du|des|d|la|le|les|of)$",
          caseSensitive: false)
      .hasMatch(what);
  String trim(String what) =>
      what.replaceAll(RegExp(r'\s+(в|во|на|in|à|a|en)$'), '');
  final out = <({String what, String where})>[
    (what: join(w.take(w.length - 1)), where: w.last),
    (what: join(w.skip(1)), where: w.first),
    if (w.length > 2)
      (what: join(w.take(w.length - 2)), where: join(w.skip(w.length - 2))),
    if (w.length > 3)
      (what: join(w.take(w.length - 3)), where: join(w.skip(w.length - 3))),
  ];
  return [
    for (final s in out)
      if (s.where.length > 2 && s.what.length > 1 && !name(s.what))
        (what: trim(s.what), where: s.where),
  ];
}

/// "201 RUE CARNOT" to "201 Rue Carnot".
String nice(String s) {
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s != s.toUpperCase()) return s;
  return s.toLowerCase().replaceAllMapped(
        RegExp(r"(^|[\s\-'’(])(\p{L})(\p{L}*)", unicode: true),
        (m) => _empty.contains('${m[2]}${m[3]}') && m.start > 0
            ? m[0]!
            : '${m[1]}${m[2]!.toUpperCase()}${m[3]}',
      );
}

const _latin = {
  'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ж': 'j',
  'з': 'z', 'и': 'i', 'й': 'i', 'к': 'k', 'л': 'l', 'м': 'm', 'н': 'n',
  'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'ou', 'ф': 'f',
  'х': 'h', 'ц': 'ts', 'ч': 'ch', 'ш': 'ch', 'щ': 'ch', 'ъ': '', 'ы': 'y',
  'ь': '', 'э': 'e', 'ю': 'iou', 'я': 'ia', 'ё': 'e',
};

/// A French-sounding spelling of a Russian word, for fuzzy matching.
String toLatin(String s) =>
    s.toLowerCase().split('').map((c) => _latin[c] ?? c).join();

const _near = {
  'рядом', 'ближайшая', 'ближайший', 'near', 'nearby', 'me', 'nearest',
  'proche', 'proximite', 'cerca', 'nahe',
};

/// Everyday words for the kinds of places that can be listed nearby.
const Map<String, List<String>> _kinds = {
  'fuel': ['азс', 'заправка', 'бензин', 'fuel', 'gas station', 'petrol',
    'station service', 'essence', 'carburant', 'gasolinera', 'tankstelle'],
  'parking': ['парковка', 'стоянка', 'паркинг', 'parking', 'car park',
    'aparcamiento', 'parkplatz', 'parkhaus'],
  'supermarket': ['супермаркет', 'продукты', 'магазин', 'supermarket',
    'grocery', 'supermarche', 'courses', 'supermercado', 'supermarkt'],
  'cafe': ['кафе', 'кофе', 'cafe', 'coffee', 'cafeteria'],
  'restaurant': ['ресторан', 'поесть', 'еда', 'restaurant', 'restaurants',
    'food', 'manger', 'restaurante'],
  'pharmacy': ['аптека', 'аптеки', 'pharmacy', 'pharmacie', 'pharmacies',
    'pharma', 'farmacia', 'apotheke', 'drugstore', 'chemist'],
  'charging': ['зарядка', 'электрозаправка', 'ev charging', 'borne',
    'recharge', 'ladestation', 'punto de recarga'],
  'bank': ['банк', 'банкомат', 'bank', 'atm', 'banque', 'distributeur',
    'banco', 'cajero', 'geldautomat'],
  'hotel': ['отель', 'гостиница', 'хостел', 'hotel', 'hostel'],
  'hospital': ['больница', 'клиника', 'hospital', 'clinic', 'hopital',
    'clinique', 'urgences', 'krankenhaus'],
};

/// A kind of place named at the start or the end of [q], and the rest of the
/// text, which is then a town.
({String kind, String where, bool exact})? kindIn(String q) {
  final s = fold(q);
  if (s.length < 3) return null;
  String place(String w) => w
      .split(' ')
      .where((e) => !_empty.contains(e) && !_near.contains(e))
      .join(' ');
  final short = s.length >= (cyrillic.hasMatch(s) ? 3 : 4);
  for (final e in _kinds.entries) {
    for (final word in e.value) {
      if (s == word || (short && word.startsWith(s))) {
        return (kind: e.key, where: '', exact: s == word);
      }
      if (s.startsWith('$word ')) {
        final w = place(s.substring(word.length + 1));
        return (kind: e.key, where: w, exact: w.isEmpty);
      }
      if (s.endsWith(' $word')) {
        final w = place(s.substring(0, s.length - word.length - 1));
        return (kind: e.key, where: w, exact: w.isEmpty);
      }
    }
  }
  // A slip of the finger: "farmacie", "aptkea".
  if (s.length >= 5 && !s.contains(' ')) {
    for (final e in _kinds.entries) {
      for (final word in e.value) {
        if (word.contains(' ')) continue;
        final room = s.length >= 8 ? 2 : 1;
        if ((word.length - s.length).abs() <= room && typos(s, word) <= room) {
          return (kind: e.key, where: '', exact: false);
        }
      }
    }
  }
  return null;
}

/// Letters to change, add or drop to turn [a] into [b].
int typos(String a, String b) {
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost]
          .reduce((x, y) => x < y ? x : y);
    }
    prev = cur;
  }
  return prev[b.length];
}
