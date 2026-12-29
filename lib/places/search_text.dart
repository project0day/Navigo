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

/// Whether every one of [words] is a whole word of [text], not only the
/// start of one: what the user typed in full.
bool whole(List<String> words, String text) {
  if (words.isEmpty) return false;
  final have = fold(text).split(' ').toSet();
  return words.every(have.contains);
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

/// Words that narrow a kind down; the longest are tried first.
const Map<String, List<String>> _wants = {
  'always': ['круглосуточно', 'круглосуточная', 'круглосуточный',
    'круглосуточные', '24 часа', '24 7', '24h', '24 h', '24 hours', '24 24',
    '24 horas', '24 stunden', 'rund um die uhr'],
  'open': ['открыто сейчас', 'открыта сейчас', 'открыт сейчас',
    'работает сейчас', 'открытая', 'открытый', 'открытые', 'открыто',
    'открыта', 'открыт', 'open now', 'open', 'ouvert maintenant',
    'ouverte maintenant', 'ouvert', 'ouverte', 'ouverts', 'abierto ahora',
    'abierta ahora', 'abierto', 'abierta', 'jetzt geoffnet', 'jetzt offen',
    'geoffnet', 'offen'],
  'free': ['бесплатная', 'бесплатный', 'бесплатное', 'бесплатные',
    'бесплатно', 'free', 'gratuit', 'gratuite', 'gratuits', 'gratis',
    'gratuito', 'gratuita', 'kostenlos', 'kostenlose', 'kostenloser',
    'kostenfrei'],
  'along': ['по пути', 'по дороге', 'по маршруту', 'on the way', 'on my way',
    'along the route', 'along the way', 'en route', 'sur la route',
    'sur le trajet', 'sur le chemin', 'en el camino', 'de camino',
    'unterwegs', 'auf dem weg'],
};

const _now = {'сейчас', 'now', 'maintenant', 'ahora', 'jetzt'};

/// The narrowing words of [s] and what is left of it.
(Set<String>, String) _narrow(String s) {
  final got = <String>{};
  var rest = ' $s ';
  final all = [
    for (final e in _wants.entries)
      for (final w in e.value) (e.key, w),
  ]..sort((a, b) => b.$2.length.compareTo(a.$2.length));
  for (final (k, w) in all) {
    if (!rest.contains(' $w ')) continue;
    got.add(k);
    rest = rest.replaceAll(' $w ', ' ');
  }
  if (got.isNotEmpty) {
    rest = rest.split(' ').where((e) => !_now.contains(e)).join(' ');
  }
  return (got, rest.replaceAll(RegExp(r'\s+'), ' ').trim());
}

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
  'bikes': [
    'велопрокат', 'прокат велосипедов', 'прокат', 'велосипеды', 'велосипед', 'велик', 'велики',
    'velo', 'velos', 'velib', 'velos en libre service', 'bike', 'bikes', 'bike share', 'bicycle', 'fahrrad', 'bici',
  ],
  'scooters': [
    'самокат', 'самокаты', 'прокат самокатов', 'электросамокат', 'trottinette', 'trottinettes',
    'scooter', 'scooters', 'e scooter', 'patinete',
  ],
  'carshare': ['каршеринг', 'прокат авто', 'прокат машин', 'autopartage', 'carsharing', 'car sharing', 'car share'],
  'charging': ['зарядка', 'электрозаправка', 'ev charging', 'borne',
    'recharge', 'ladestation', 'punto de recarga'],
  'bank': ['банк', 'банкомат', 'bank', 'atm', 'banque', 'distributeur',
    'banco', 'cajero', 'geldautomat'],
  'hotel': ['отель', 'гостиница', 'хостел', 'hotel', 'hostel'],
  'hospital': ['больница', 'клиника', 'госпиталь', 'скорая помощь', 'hospital',
    'clinic', 'hopital', 'clinique', 'urgences', 'krankenhaus'],
  'bakery': ['пекарня', 'булочная', 'хлеб', 'bakery', 'boulangerie',
    'panaderia', 'backerei'],
  'bar': ['бар', 'паб', 'пиво', 'bar', 'pub', 'kneipe'],
  'cinema': ['кинотеатр', 'кино', 'cinema', 'cine', 'kino'],
  'post': ['почта', 'отделение почты', 'post office', 'bureau de poste',
    'correos', 'postamt'],
  'police': ['полиция', 'police', 'gendarmerie', 'policia', 'polizei'],
  'school': ['школа', 'school', 'ecole', 'escuela', 'schule'],
  'library': ['библиотека', 'library', 'bibliotheque', 'mediatheque',
    'biblioteca', 'bibliothek'],
  'beauty': ['парикмахерская', 'салон красоты', 'барбершоп', 'маникюр',
    'hairdresser', 'coiffeur', 'peluqueria', 'friseur'],
  'car_repair': ['автосервис', 'шиномонтаж', 'ремонт машины', 'автомастерская',
    'сто', 'car repair', 'garage auto', 'taller', 'werkstatt'],
  'car_wash': ['автомойка', 'мойка', 'car wash', 'lavage auto', 'lavado',
    'waschanlage'],
  'dentist': ['стоматолог', 'стоматология', 'зубной', 'дантист', 'dentist',
    'dentiste', 'dentista', 'zahnarzt'],
  'doctors': ['врач', 'доктор', 'поликлиника', 'терапевт', 'doctor',
    'medecin', 'medico', 'arzt'],
  'veterinary': ['ветклиника', 'ветеринар', 'veterinary', 'veterinaire',
    'veterinario', 'tierarzt'],
  'mall': ['торговый центр', 'тц', 'трц', 'молл', 'mall', 'shopping centre',
    'centre commercial', 'centro comercial', 'einkaufszentrum'],
  'sport': ['спортзал', 'фитнес', 'тренажерный зал', 'качалка', 'gym',
    'fitness', 'salle de sport', 'gimnasio', 'fitnessstudio'],
  'pool': ['бассейн', 'swimming pool', 'piscine', 'piscina', 'schwimmbad'],
  'museum': ['музей', 'музеи', 'museum', 'musee', 'museo'],
  'theatre': ['театр', 'theatre', 'theater', 'teatro'],
  'park': ['парк', 'сквер', 'park', 'parc', 'jardin public', 'parque'],
  'toilets': ['туалет', 'уборная', 'wc', 'toilet', 'toilets', 'toilettes',
    'aseos', 'toilette'],
  'laundry': ['прачечная', 'стирка', 'laundry', 'laverie', 'lavanderia',
    'waschsalon'],
  'clothes': ['одежда', 'магазин одежды', 'clothes', 'vetements', 'ropa',
    'kleidung'],
  'station': ['вокзал', 'жд вокзал', 'train station', 'gare', 'estacion',
    'bahnhof'],
};

/// A kind of place named at the start or the end of [q], and the rest of the
/// text, which is then a town.
({String kind, String where, bool exact, Set<String> wants})? kindIn(String q) {
  final (wants, s) = _narrow(fold(q));
  final k = _kindIn(s);
  return k == null
      ? null
      : (kind: k.kind, where: k.where, exact: k.exact, wants: wants);
}

({String kind, String where, bool exact})? _kindIn(String s) {
  if (s.length < 2) return null;
  String place(String w) => w
      .split(' ')
      .where((e) => !_empty.contains(e) && !_near.contains(e))
      .join(' ');
  // A whole word first: "парк" is not the beginning of a parking.
  for (final e in _kinds.entries) {
    if (e.value.contains(s)) return (kind: e.key, where: '', exact: true);
  }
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

/// A point typed or pasted as coordinates, in any of the usual ways:
/// "48.8584, 2.2945", "48,8584 2,2945", "N 48.8584 E 2.2945",
/// "48°51'30.2"N 2°17'40.2"E", "geo:48.85,2.29" or a link with "@48.85,2.29".
(double, double)? coordsIn(String text) {
  var s = text.trim().replaceAll('−', '-').replaceAll('’', "'").replaceAll('”', '"');
  if (s.isEmpty || s.length > 120) return null;
  (double, double)? ok(double a, double b) =>
      a.abs() <= 90 && b.abs() <= 180 && !(a == 0 && b == 0) ? (a, b) : null;
  final link = RegExp(r'(?:@|[?&](?:q|ll|query)=|geo:)(-?\d{1,2}\.\d+),\s*(-?\d{1,3}\.\d+)').firstMatch(s);
  if (link != null) return ok(double.parse(link[1]!), double.parse(link[2]!));
  // Degrees, minutes and seconds, each with its side of the world.
  final dms = RegExp(
          r'''(\d{1,3}(?:[.,]\d+)?)\s*[°º]\s*(?:(\d{1,2}(?:[.,]\d+)?)\s*['′]\s*)?(?:(\d{1,2}(?:[.,]\d+)?)\s*(?:"|″|'')\s*)?([NSEWnsew])''')
      .allMatches(s)
      .toList();
  if (dms.length == 2) {
    double v(RegExpMatch m) {
      double n(String? x) => x == null ? 0 : double.parse(x.replaceAll(',', '.'));
      final d = n(m[1]) + n(m[2]) / 60 + n(m[3]) / 3600;
      return 'SWsw'.contains(m[4]!) ? -d : d;
    }
    final a = dms[0], b = dms[1];
    final latFirst = 'NSns'.contains(a[4]!);
    return latFirst ? ok(v(a), v(b)) : ok(v(b), v(a));
  }
  // European commas: "48,8584 2,2945" or "48,8584; 2,2945".
  if (RegExp(r'^-?\d{1,3},\d+\s*[;\s]\s*-?\d{1,3},\d+$').hasMatch(s)) {
    s = s.replaceAll(';', ' ').replaceAll(',', '.');
  }
  final m = RegExp(
          r'^([NSns])?\s*(-?\d{1,2}\.\d{2,})\s*°?\s*([NSns])?\s*[,;\s]\s*([EWew])?\s*(-?\d{1,3}\.\d{2,})\s*°?\s*([EWew])?$')
      .firstMatch(s);
  if (m == null) return null;
  var a = double.parse(m[2]!), b = double.parse(m[5]!);
  if ('Ss'.contains(m[1] ?? m[3] ?? 'N')) a = -a.abs();
  if ('Ww'.contains(m[4] ?? m[6] ?? 'E')) b = -b.abs();
  return ok(a, b);
}
