/// French -> Russian practical transcription for map labels.
library;

const _vowels = 'aeiouyéèêëàâîïôûùœæ';
const _front = 'eiyéèêë';

const _particles = {
  'le': 'ле', 'la': 'ла', 'les': 'ле', 'de': 'де', 'du': 'дю', 'des': 'де',
  'en': 'ан', 'sur': 'сюр', 'sous': 'су', 'et': 'э', 'aux': 'о', 'au': 'о',
  'saint': 'сен', 'sainte': 'сент', 'lès': 'ле', 'lez': 'ле',
};

const _lowerParticles = {'de', 'du', 'des', 'en', 'sur', 'sous', 'et', 'aux',
  'au', 'lès', 'lez'};

bool _isVowel(String c) => c.isNotEmpty && _vowels.contains(c);

/// French -> Russian practical transcription of one name.
String frToRu(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'[\s\-]+'))
      .where((w) => w.isNotEmpty)
      .toList();
  final out = <String>[];
  for (var i = 0; i < parts.length; i++) {
    final raw = parts[i];
    final low = raw.toLowerCase();
    String ru;
    final elision = RegExp(r"^([dlj])['’](.+)$").firstMatch(low);
    if (elision != null) {
      final head = {'d': 'д', 'l': 'л', 'j': 'ж'}[elision.group(1)]!;
      ru = "$head'${_cap(_word(elision.group(2)!))}";
    } else if (_particles.containsKey(low)) {
      ru = _particles[low]!;
    } else if (RegExp(r'^[0-9ivxlcdm]+$').hasMatch(low) && raw == raw.toUpperCase()) {
      ru = raw;
    } else {
      ru = _word(low);
    }
    final keepLower = i > 0 && _lowerParticles.contains(low);
    out.add(keepLower || elision != null && i > 0 ? ru : _cap(ru));
  }
  return out.join('-');
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String _word(String w) {
  final b = StringBuffer();
  final n = w.length;
  String at(int k) => k >= 0 && k < n ? w[k] : '';
  bool startsAt(int k, String s) => w.startsWith(s, k);
  bool endAfter(int k) => k >= n || w.substring(k) == 'e' || w.substring(k) == 'es';
  bool nasalAt(int k) {
    final c = at(k);
    if (c != 'n' && c != 'm') return false;
    final nx = at(k + 1);
    return nx.isEmpty || (!_isVowel(nx) && nx != 'n' && nx != 'm' && nx != 'h');
  }

  var i = 0;
  void emitE(int k) {
    final prev = k == 0 ? '' : w[k - 1];
    b.write(k == 0 || (_isVowel(prev) && !'iy'.contains(prev)) ? 'э' : 'е');
  }
  bool front(int k) => at(k).isNotEmpty && _front.contains(at(k));

  while (i < n) {
    final c = w[i];
    final prevVowel = i > 0 && _isVowel(w[i - 1]);

    if (startsAt(i, 'eaux') || startsAt(i, 'eau')) {
      b.write('о');
      i += startsAt(i, 'eaux') ? 4 : 3;
      continue;
    }
    if (startsAt(i, 'aux') && i + 3 == n) {
      b.write('о');
      i += 3;
      continue;
    }
    if (startsAt(i, 'aill') || startsAt(i, 'eill') || startsAt(i, 'ouill')) {
      b.write(startsAt(i, 'ouill') ? 'уй' : (c == 'a' ? 'ай' : 'ей'));
      i += startsAt(i, 'ouill') ? 5 : 4;
      if (at(i) == 'e' && endAfter(i)) i = n;
      continue;
    }
    if (startsAt(i, 'oin') && nasalAt(i + 2)) {
      b.write('уэн');
      i += 3;
      continue;
    }
    if (startsAt(i, 'oi') || startsAt(i, 'oî')) {
      b.write('уа');
      i += 2;
      continue;
    }
    if (startsAt(i, 'ou') || startsAt(i, 'oû') || startsAt(i, 'où')) {
      b.write('у');
      i += 2;
      continue;
    }
    if (startsAt(i, 'au')) {
      b.write('о');
      i += 2;
      continue;
    }
    if ((startsAt(i, 'ain') || startsAt(i, 'ein') || startsAt(i, 'aim')) &&
        nasalAt(i + 2)) {
      b.write('ен');
      i += 3;
      continue;
    }
    if (startsAt(i, 'ai') || startsAt(i, 'aî') || startsAt(i, 'ei') ||
        (startsAt(i, 'ey') && !_isVowel(at(i + 2)))) {
      b.write(i == 0 ? 'э' : 'е');
      i += 2;
      continue;
    }
    if (startsAt(i, 'eu') || startsAt(i, 'œu')) {
      b.write(i == 0 ? 'э' : 'ё');
      i += 2;
      continue;
    }
    if (startsAt(i, 'ien') && nasalAt(i + 2)) {
      b.write('ьен');
      i += 3;
      continue;
    }

    switch (c) {
      case 'a':
      case 'à':
      case 'â':
        if (nasalAt(i + 1)) {
          b.write(at(i + 1) == 'm' ? 'ам' : 'ан');
          i += 2;
        } else {
          b.write('а');
          i++;
        }
        continue;
      case 'e':
        if (i > 0 && 'gcj'.contains(w[i - 1]) && 'aou'.contains(at(i + 1)) &&
            at(i + 1).isNotEmpty) {
          i++;
          continue;
        }
        if (i > 1 && 'qg'.contains(w[i - 2]) && w[i - 1] == 'u' &&
            !_isVowel(at(i + 1)) && at(i + 1).isNotEmpty) {
          i++;
          continue;
        }
        if (nasalAt(i + 1) && i > 0) {
          b.write('ан');
          i += 2;
          continue;
        }
        if (i == n - 1 && n > 2) {
          i++;
          continue;
        }
        if (i == n - 2 && at(i + 1) == 's' && n > 3) {
          i = n;
          continue;
        }
        if (i == n - 2 && (at(i + 1) == 'r' || at(i + 1) == 't' ||
            at(i + 1) == 'z') && n > 3) {
          b.write('е');
          i = n;
          continue;
        }
        if (i == n - 3 && startsAt(i, 'ent') && n > 4) {
          i = n;
          continue;
        }
        emitE(i);
        i++;
        continue;
      case 'é':
      case 'è':
      case 'ê':
      case 'ë':
        emitE(i);
        i++;
        continue;
      case 'i':
      case 'î':
      case 'ï':
      case 'y':
        if (nasalAt(i + 1)) {
          b.write('ен');
          i += 2;
          continue;
        }
        if (at(i + 1) == 'e' && endAfter(i + 1)) {
          b.write('и');
          i = n;
          continue;
        }
        if (_isVowel(at(i + 1)) && i > 0 && !prevVowel) {
          b.write('ь');
        } else if (_isVowel(at(i + 1)) || (c == 'y' && prevVowel)) {
          b.write('й');
        } else {
          b.write('и');
        }
        i++;
        continue;
      case 'o':
      case 'ô':
        if (nasalAt(i + 1)) {
          b.write(at(i + 1) == 'm' ? 'ом' : 'он');
          i += 2;
        } else {
          b.write('о');
          i++;
        }
        continue;
      case 'u':
      case 'û':
      case 'ù':
        if (nasalAt(i + 1)) {
          b.write('ен');
          i += 2;
        } else {
          b.write('ю');
          i++;
        }
        continue;
    }

    if (startsAt(i, 'sch') || startsAt(i, 'ch')) {
      b.write('ш');
      i += startsAt(i, 'sch') ? 3 : 2;
      continue;
    }
    if (startsAt(i, 'gn')) {
      b.write('нь');
      i += 2;
      continue;
    }
    if (startsAt(i, 'ph')) {
      b.write('ф');
      i += 2;
      continue;
    }
    if (startsAt(i, 'th')) {
      b.write('т');
      i += 2;
      continue;
    }
    if (startsAt(i, 'qu')) {
      b.write('к');
      i += 2;
      continue;
    }
    if (startsAt(i, 'gu') && _front.contains(at(i + 2))) {
      b.write('г');
      i += 2;
      continue;
    }
    if (startsAt(i, 'ck')) {
      b.write('к');
      i += 2;
      continue;
    }

    final last = endAfter(i + 1) && i + 1 < n || i == n - 1;
    final silentFinal = i == n - 1 || (i == n - 2 && at(i + 1) == 's');
    if (silentFinal && i > 0 && 'dtsxzp'.contains(c)) {
      i = n;
      continue;
    }
    if (c == at(i + 1) && c != 's') {
      i++;
      continue;
    }
    switch (c) {
      case 'b':
        b.write('б');
      case 'c':
        b.write(front(i + 1) ? 'с' : 'к');
      case 'ç':
        b.write('с');
      case 'd':
        b.write('д');
      case 'f':
        b.write('ф');
      case 'g':
        b.write(front(i + 1) ? 'ж' : 'г');
      case 'h':
        break;
      case 'j':
        b.write('ж');
      case 'k':
        b.write('к');
      case 'l':
        b.write(last || (!_isVowel(at(i + 1)) && at(i + 1).isNotEmpty) ? 'ль' : 'л');
      case 'm':
        b.write('м');
      case 'n':
        b.write('н');
      case 'p':
        b.write('п');
      case 'r':
        b.write('р');
      case 's':
        if (at(i + 1) == 's') {
          b.write('сс');
          i++;
        } else {
          b.write(prevVowel && _isVowel(at(i + 1)) ? 'з' : 'с');
        }
      case 't':
        b.write('т');
      case 'v':
      case 'w':
        b.write('в');
      case 'x':
        b.write(i == n - 1 ? '' : 'кс');
      case 'z':
        b.write('з');
      default:
        b.write(c);
    }
    i++;
  }
  return b
      .toString()
      .replaceAll('йа', 'я')
      .replaceAll('ьа', 'ья')
      .replaceAll('йу', 'ю')
      .replaceAll('ьу', 'ью')
      .replaceAll('ьь', 'ь')
      .replaceAll(RegExp(r'ь$'), 'ь');
}
