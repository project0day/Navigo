/// Names of chains and streets typed in Russian, as the signs abroad have
/// them. Kept on the phone: no server knows them all, and none has to.
library;

import 'search_text.dart';

const Map<String, String> _chains = {
  // Furniture, building, home
  'икеа|икея': 'IKEA', 'леруа мерлен|леруа|лерой мерлен': 'Leroy Merlin',
  'касторама': 'Castorama', 'брико депо': 'Brico Dépôt',
  'брикомарше': 'Bricomarché', 'конфорама': 'Conforama', 'бют': 'BUT',
  'мезон дю монд|мэзон дю монд': 'Maisons du Monde', 'гифи': 'GiFi',
  'экшен|экшн': 'Action', 'юск|йиск|джиск': 'JYSK',
  'обби|оби': 'OBI', 'баухаус': 'Bauhaus', 'хорнбах': 'Hornbach',
  'жарденленд': 'Jardiland', 'трюффо': 'Truffaut',
  // Food shops
  'карфур|каррефур|карефур': 'Carrefour', 'ашан|ошан|аушан': 'Auchan',
  'лидл|лидел': 'Lidl', 'алди|альди': 'Aldi', 'леклерк|еклерк': 'E.Leclerc',
  'интермарше': 'Intermarché', 'супер ю|суперю|систем ю': 'Super U',
  'гипер ю': 'Hyper U', 'монопри': 'Monoprix', 'франпри': 'Franprix',
  'казино супермаркет': 'Casino', 'гран фре': 'Grand Frais',
  'пикар': 'Picard', 'биокооп': 'Biocoop', 'нетто': 'Netto',
  'реве': 'REWE', 'эдека': 'Edeka', 'кауфланд': 'Kaufland',
  'пенни': 'Penny', 'меркадона': 'Mercadona', 'спар': 'Spar',
  'костко': 'Costco', 'метро кэш энд керри': 'Metro',
  // Eating out
  'макдоналдс|макдональдс|макдак|мак дональдс|макдональс': "McDonald's",
  'бургер кинг|бургеркинг': 'Burger King', 'кфс|кфц|кейэфси': 'KFC',
  'квик': 'Quick', 'сабвей|субвей': 'Subway', 'старбакс|старбаксе': 'Starbucks',
  'домино|доминос|домино пицца': "Domino's Pizza", 'пицца хат': 'Pizza Hut',
  'о такос|отакос': "O'Tacos", 'файв гайз': 'Five Guys',
  'поль пекарня': 'Paul', 'мари блашер': 'Marie Blachère',
  'буффало гриль|буфало гриль': 'Buffalo Grill', 'гиппопотамус': 'Hippopotamus',
  'флунч': 'Flunch', 'кортпай|куртпай|курте пай': 'Courtepaille',
  'коста кофе': 'Costa Coffee', 'вапиано': 'Vapiano', 'нандос': "Nando's",
  // Clothes and sport
  'декатлон|декатлоне': 'Decathlon', 'интерспорт': 'Intersport',
  'го спорт': 'Go Sport', 'зара': 'Zara', 'праймарк|примарк': 'Primark',
  'юникло': 'Uniqlo', 'киаби': 'Kiabi', 'эйч энд эм|эйчэндэм|хм магазин': 'H&M',
  'адидас': 'Adidas', 'найк|найки': 'Nike', 'ларедут': 'La Redoute',
  'фут локер|футлокер': 'Foot Locker', 'бершка': 'Bershka',
  'манго магазин': 'Mango', 'пул энд бир': 'Pull&Bear', 'левайс': "Levi's",
  'лакост': 'Lacoste', 'луи виттон': 'Louis Vuitton', 'шанель': 'Chanel',
  'гермес': 'Hermès', 'диор': 'Dior', 'тезенис': 'Tezenis',
  'галери лафайет|галерея лафайет': 'Galeries Lafayette', 'прентан': 'Printemps',
  // Electronics, books, beauty
  'фнак': 'Fnac', 'дарти': 'Darty', 'буланже': 'Boulanger',
  'медиа маркт|медиамаркт': 'MediaMarkt', 'сатурн магазин': 'Saturn',
  'эпл стор|апл стор|эппл стор': 'Apple Store', 'сефора': 'Sephora',
  'марионно': 'Marionnaud', 'ив роше': 'Yves Rocher', 'ноцибе': 'Nocibé',
  'дуглас': 'Douglas', 'россманн|россман': 'Rossmann', 'дм магазин': 'dm',
  'лего': 'LEGO', 'культура магазин': 'Cultura', 'микромания': 'Micromania',
  // Cars and fuel
  'норауто': 'Norauto', 'фё вер|фе вер': 'Feu Vert', 'мидас': 'Midas',
  'спиди': 'Speedy', 'тоталь|тотал|тоталэнерджис': 'TotalEnergies',
  'эссо': 'Esso', 'шелл|шел': 'Shell', 'бипи': 'BP', 'арал': 'Aral',
  'авиа заправка': 'Avia', 'тесла|тесла зарядка': 'Tesla',
  'рено': 'Renault', 'пежо': 'Peugeot', 'ситроен': 'Citroën',
  'мерседес': 'Mercedes-Benz', 'бмв': 'BMW', 'ауди': 'Audi',
  'фольксваген': 'Volkswagen', 'тойота': 'Toyota', 'форд': 'Ford',
  'опель': 'Opel', 'дачия|дачиа': 'Dacia', 'фиат': 'Fiat', 'вольво': 'Volvo',
  'хёндай|хендай|хундай': 'Hyundai', 'киа': 'Kia', 'ниссан': 'Nissan',
  'герц|хертц': 'Hertz', 'авис': 'Avis', 'сикст': 'Sixt', 'европкар': 'Europcar',
  // Banks, post, phone
  'бнп|бнп париба': 'BNP Paribas', 'сосьете женераль': 'Société Générale',
  'креди агриколь|креди агрикол': 'Crédit Agricole', 'лкл': 'LCL',
  'креди мютюэль': 'Crédit Mutuel', 'кэс депарнь|кес дэпарнь': "Caisse d'Épargne",
  'банк попюлер': 'Banque Populaire', 'ля пост|ла пост': 'La Poste',
  'мондиаль релей|мондиал релей|мондиал реле': 'Mondial Relay',
  'дхл': 'DHL', 'юпс': 'UPS', 'фри бутик': 'Free', 'оранж': 'Orange',
  'буиг|буиг телеком': 'Bouygues Telecom', 'сфр': 'SFR',
  // Hotels and leisure
  'ибис': 'Ibis', 'новотель': 'Novotel', 'меркюр': 'Mercure',
  'кампаниль': 'Campanile', 'кириад': 'Kyriad', 'хилтон': 'Hilton',
  'марриотт|мариотт': 'Marriott', 'б энд б|би энд би': 'B&B Hotel',
  'диснейленд': 'Disneyland', 'пате кино|кино пате': 'Pathé',
  'юсиджи|юджиси': 'UGC', 'мегарама': 'Megarama', 'бейзик фит|бэйсик фит': 'Basic-Fit',
  'фитнес парк': 'Fitness Park', 'префектура': 'Préfecture',
  'каф': 'CAF', 'сефам|сипиэм|сипам': 'CPAM', 'полэмплуа|франс травай': 'France Travail',
  'офпра': 'OFPRA', 'мэрия': 'Mairie',
};

final Map<String, String> _byWord = {
  for (final e in _chains.entries)
    for (final w in e.key.split('|'))
      fold(w): e.value,
};

/// The name on the sign for a chain typed in Russian, null for anything else.
/// Half a word and one slip are enough when they leave no doubt.
String? brandOf(String q) {
  final s = fold(q);
  if (s.length < 3 || !cyrillic.hasMatch(s)) return null;
  final exact = _byWord[s];
  if (exact != null) return exact;
  if (s.length < 4) return null;
  final begun = {
    for (final e in _byWord.entries)
      if (e.key.startsWith(s)) e.value,
  };
  if (begun.length == 1) return begun.first;
  if (begun.isNotEmpty || s.length < 5) return null;
  final close = {
    for (final e in _byWord.entries)
      if (e.key.length >= 5 &&
          (e.key.length - s.length).abs() <= 1 &&
          typos(s, e.key) <= 1)
        e.value,
  };
  return close.length == 1 ? close.first : null;
}

/// The language of the signs around a point, as far as the search needs it.
String signLanguage(double lat, double lon) {
  bool box(double s, double n, double w, double e) =>
      lat > s && lat < n && lon > w && lon < e;
  if (box(47.3, 55.1, 8.3, 15.1) || box(49.1, 53.6, 6.4, 8.3)) return 'de';
  if (box(42.4, 51.2, -5.3, 8.2)) return 'fr';
  if (box(35.9, 43.8, -9.4, 3.4)) return 'es';
  if (box(36.6, 47.1, 6.6, 18.6)) return 'it';
  return 'en';
}

const _roads = {
  'fr': {
    'улица': 'rue', 'ул': 'rue', 'площадь': 'place', 'пл': 'place',
    'проспект': 'avenue', 'авеню': 'avenue', 'пр': 'avenue',
    'бульвар': 'boulevard', 'набережная': 'quai', 'мост': 'pont',
    'дорога': 'route', 'переулок': 'impasse', 'аллея': 'allée',
  },
  'de': {
    'улица': 'straße', 'ул': 'straße', 'площадь': 'platz',
    'проспект': 'allee', 'аллея': 'allee', 'мост': 'brücke',
  },
  'es': {
    'улица': 'calle', 'ул': 'calle', 'площадь': 'plaza',
    'проспект': 'avenida', 'авеню': 'avenida', 'мост': 'puente',
  },
  'it': {
    'улица': 'via', 'ул': 'via', 'площадь': 'piazza',
    'проспект': 'corso', 'авеню': 'viale', 'мост': 'ponte',
  },
  'en': {
    'улица': 'street', 'ул': 'street', 'площадь': 'square',
    'авеню': 'avenue', 'проспект': 'avenue', 'мост': 'bridge',
  },
};

/// "улица гамбетта 5" as it may stand on the house: "rue gambetta 5".
String signGuess(String q, String lang) {
  final roads = _roads[lang] ?? _roads['en']!;
  return [
    for (final w in fold(q).split(' ')) roads[w] ?? toLatin(w),
  ].join(' ');
}
