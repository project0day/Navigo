/// Place-card wording in the five app languages: categories, weekdays,
/// opening status and amenities.
library;

import '../core/strings.dart';

const _langs = ['ru', 'en', 'fr', 'es', 'de'];

const Map<String, List<String>> _t = {
  // Categories.
  'bar': ['Бар', 'Bar', 'Bar', 'Bar', 'Bar'],
  'fast_food': ['Фастфуд', 'Fast food', 'Restauration rapide', 'Comida rápida', 'Schnellimbiss'],
  'restaurant': ['Ресторан', 'Restaurant', 'Restaurant', 'Restaurante', 'Restaurant'],
  'cafe': ['Кафе', 'Café', 'Café', 'Cafetería', 'Café'],
  'bakery': ['Пекарня', 'Bakery', 'Boulangerie', 'Panadería', 'Bäckerei'],
  'ice_cream': ['Мороженое', 'Ice cream', 'Glacier', 'Heladería', 'Eisdiele'],
  'supermarket': ['Супермаркет', 'Supermarket', 'Supermarché', 'Supermercado', 'Supermarkt'],
  'mall': ['Торговый центр', 'Shopping centre', 'Centre commercial', 'Centro comercial', 'Einkaufszentrum'],
  'shop': ['Магазин', 'Shop', 'Magasin', 'Tienda', 'Geschäft'],
  'fuel': ['АЗС', 'Fuel station', 'Station-service', 'Gasolinera', 'Tankstelle'],
  'charging': ['Электрозаправка', 'EV charging', 'Borne de recharge', 'Punto de recarga', 'Ladestation'],
  'parking': ['Парковка', 'Parking', 'Parking', 'Aparcamiento', 'Parkplatz'],
  'bus': ['Остановка', 'Bus stop', 'Arrêt de bus', 'Parada de autobús', 'Bushaltestelle'],
  'tram': ['Трамвай', 'Tram stop', 'Arrêt de tram', 'Parada de tranvía', 'Straßenbahnhaltestelle'],
  'subway': ['Метро', 'Metro', 'Métro', 'Metro', 'U-Bahn'],
  'station': ['Вокзал', 'Station', 'Gare', 'Estación', 'Bahnhof'],
  'airport': ['Аэропорт', 'Airport', 'Aéroport', 'Aeropuerto', 'Flughafen'],
  'pharmacy': ['Аптека', 'Pharmacy', 'Pharmacie', 'Farmacia', 'Apotheke'],
  'hospital': ['Больница', 'Hospital', 'Hôpital', 'Hospital', 'Krankenhaus'],
  'doctors': ['Врач', 'Doctor', 'Médecin', 'Médico', 'Arzt'],
  'dentist': ['Стоматология', 'Dentist', 'Dentiste', 'Dentista', 'Zahnarzt'],
  'hotel': ['Отель', 'Hotel', 'Hôtel', 'Hotel', 'Hotel'],
  'bank': ['Банк', 'Bank', 'Banque', 'Banco', 'Bank'],
  'post': ['Почта', 'Post office', 'Bureau de poste', 'Correos', 'Post'],
  'police': ['Полиция', 'Police', 'Police', 'Policía', 'Polizei'],
  'library': ['Библиотека', 'Library', 'Bibliothèque', 'Biblioteca', 'Bibliothek'],
  'school': ['Школа', 'School', 'École', 'Escuela', 'Schule'],
  'university': ['Университет', 'University', 'Université', 'Universidad', 'Universität'],
  'sport': ['Спорт', 'Sports', 'Sport', 'Deporte', 'Sport'],
  'stadium': ['Стадион', 'Stadium', 'Stade', 'Estadio', 'Stadion'],
  'beauty': ['Салон красоты', 'Beauty salon', 'Salon de beauté', 'Salón de belleza', 'Schönheitssalon'],
  'car_repair': ['Автосервис', 'Car repair', 'Garage', 'Taller', 'Autowerkstatt'],
  'veterinary': ['Ветклиника', 'Vet', 'Vétérinaire', 'Veterinario', 'Tierarzt'],
  'museum': ['Музей', 'Museum', 'Musée', 'Museo', 'Museum'],
  'castle': ['Замок', 'Castle', 'Château', 'Castillo', 'Burg'],
  'theatre': ['Театр', 'Theatre', 'Théâtre', 'Teatro', 'Theater'],
  'cinema': ['Кинотеатр', 'Cinema', 'Cinéma', 'Cine', 'Kino'],
  'attraction': ['Достопримечательность', 'Attraction', 'Site touristique', 'Atracción', 'Sehenswürdigkeit'],
  'worship': ['Храм', 'Place of worship', 'Lieu de culte', 'Templo', 'Gotteshaus'],
  'park': ['Парк', 'Park', 'Parc', 'Parque', 'Park'],
  'place': ['Место', 'Place', 'Lieu', 'Lugar', 'Ort'],
  // Weekdays, Monday first.
  'd0': ['Понедельник', 'Monday', 'Lundi', 'Lunes', 'Montag'],
  'd1': ['Вторник', 'Tuesday', 'Mardi', 'Martes', 'Dienstag'],
  'd2': ['Среда', 'Wednesday', 'Mercredi', 'Miércoles', 'Mittwoch'],
  'd3': ['Четверг', 'Thursday', 'Jeudi', 'Jueves', 'Donnerstag'],
  'd4': ['Пятница', 'Friday', 'Vendredi', 'Viernes', 'Freitag'],
  'd5': ['Суббота', 'Saturday', 'Samedi', 'Sábado', 'Samstag'],
  'd6': ['Воскресенье', 'Sunday', 'Dimanche', 'Domingo', 'Sonntag'],
  // Status.
  'open': ['Открыто', 'Open', 'Ouvert', 'Abierto', 'Geöffnet'],
  'closed': ['Закрыто', 'Closed', 'Fermé', 'Cerrado', 'Geschlossen'],
  'open24': ['Открыто круглосуточно', 'Open 24 hours', 'Ouvert 24 h/24', 'Abierto 24 horas', 'Rund um die Uhr geöffnet'],
  'until': ['до {t}', 'until {t}', "jusqu'à {t}", 'hasta las {t}', 'bis {t}'],
  'opensAt': ['откроется в {t}', 'opens at {t}', 'ouvre à {t}', 'abre a las {t}', 'öffnet um {t}'],
  'opensDay': ['откроется: {d}, {t}', 'opens {d} {t}', 'ouvre {d} à {t}', 'abre el {d} a las {t}', 'öffnet {d} um {t}'],
  'dayOff': ['Выходной', 'Closed', 'Fermé', 'Cerrado', 'Geschlossen'],
  'hours': ['Часы работы', 'Opening hours', "Horaires d'ouverture", 'Horario', 'Öffnungszeiten'],
  'walk': ['{n} мин пешком', '{n} min walk', '{n} min à pied', '{n} min a pie', '{n} Min. zu Fuß'],
  // Actions.
  'route': ['Маршрут', 'Directions', 'Itinéraire', 'Cómo llegar', 'Route'],
  'call': ['Позвонить', 'Call', 'Appeler', 'Llamar', 'Anrufen'],
  'site': ['Сайт', 'Website', 'Site web', 'Sitio web', 'Website'],
  'save': ['Сохранить', 'Save', 'Enregistrer', 'Guardar', 'Speichern'],
  'saved': ['Сохранено', 'Saved', 'Enregistré', 'Guardado', 'Gespeichert'],
  'share': ['Поделиться', 'Share', 'Partager', 'Compartir', 'Teilen'],
  'plan': ['Варианты', 'Options', 'Options', 'Opciones', 'Optionen'],
  'copy': ['Копировать', 'Copy', 'Copier', 'Copiar', 'Kopieren'],
  'copied': ['Скопировано', 'Copied', 'Copié', 'Copiado', 'Kopiert'],
  // Details.
  'address': ['Адрес', 'Address', 'Adresse', 'Dirección', 'Adresse'],
  'phone': ['Телефон', 'Phone', 'Téléphone', 'Teléfono', 'Telefon'],
  'menu': ['Меню', 'Menu', 'Menu', 'Menú', 'Speisekarte'],
  'email': ['Почта', 'Email', 'E-mail', 'Correo', 'E-Mail'],
  'cuisine': ['Кухня', 'Cuisine', 'Cuisine', 'Cocina', 'Küche'],
  'amenities': ['Удобства', 'Amenities', 'Services', 'Servicios', 'Ausstattung'],
  'sources': ['Данные: OpenStreetMap', 'Data: OpenStreetMap', 'Données : OpenStreetMap', 'Datos: OpenStreetMap', 'Daten: OpenStreetMap'],
  'street': ['Вид с улицы', 'Street view', 'Vue de la rue', 'Vista de calle', 'Straßenansicht'],
  'retry': ['Повторить', 'Retry', 'Réessayer', 'Reintentar', 'Erneut versuchen'],
  'fix': ['Исправить', 'Suggest an edit', 'Corriger', 'Corregir', 'Bearbeiten'],
  // Amenities.
  'terrace': ['Терраса', 'Outdoor seating', 'Terrasse', 'Terraza', 'Außenbereich'],
  'wifi': ['Wi‑Fi', 'Wi‑Fi', 'Wi‑Fi', 'Wi‑Fi', 'WLAN'],
  'cards': ['Оплата картой', 'Cards accepted', 'Carte bancaire', 'Acepta tarjetas', 'Kartenzahlung'],
  'wheelchair': ['Доступно для колясок', 'Wheelchair accessible', 'Accessible PMR', 'Accesible en silla de ruedas', 'Rollstuhlgerecht'],
  'wheelchairPart': ['Частично доступно для колясок', 'Partly wheelchair accessible', 'Partiellement accessible', 'Parcialmente accesible', 'Teilweise rollstuhlgerecht'],
  'dogs': ['Можно с собакой', 'Dogs allowed', 'Chiens acceptés', 'Se admiten perros', 'Hunde erlaubt'],
  'takeaway': ['Еда навынос', 'Takeaway', 'À emporter', 'Para llevar', 'Zum Mitnehmen'],
  'delivery': ['Доставка', 'Delivery', 'Livraison', 'A domicilio', 'Lieferung'],
  'vegetarian': ['Вегетарианское меню', 'Vegetarian options', 'Options végétariennes', 'Opciones vegetarianas', 'Vegetarische Gerichte'],
  'vegan': ['Веганское меню', 'Vegan options', 'Options véganes', 'Opciones veganas', 'Vegane Gerichte'],
  'aircon': ['Кондиционер', 'Air conditioning', 'Climatisation', 'Aire acondicionado', 'Klimaanlage'],
  'nosmoking': ['Не курят', 'No smoking', 'Non-fumeur', 'Sin humo', 'Rauchfrei'],
  'toilets': ['Туалет', 'Toilets', 'Toilettes', 'Aseos', 'Toiletten'],
};

/// Localized place-card text; `{t}`, `{d}`, `{n}` are filled from [args].
String pt(String key, [Map<String, String> args = const {}]) {
  final row = _t[key];
  if (row == null) return key;
  final i = _langs.indexOf(S.current.languageCode);
  var s = row[i < 0 ? 1 : i];
  args.forEach((k, v) => s = s.replaceAll('{$k}', v));
  return s;
}

/// Category key of an OSM / tile class.
String categoryKey(String cls) {
  final c = cls.toLowerCase();
  bool has(List<String> k) => k.any(c.contains);
  if (has(['bar', 'pub', 'wine', 'biergarten'])) return 'bar';
  if (has(['fast_food'])) return 'fast_food';
  if (has(['restaurant', 'food'])) return 'restaurant';
  if (has(['ice_cream'])) return 'ice_cream';
  if (has(['cafe', 'coffee'])) return 'cafe';
  if (has(['bakery', 'pastry'])) return 'bakery';
  if (has(['mall', 'department_store'])) return 'mall';
  if (has(['supermarket', 'grocery', 'convenience', 'greengrocer'])) {
    return 'supermarket';
  }
  if (has(['fuel'])) return 'fuel';
  if (has(['charging'])) return 'charging';
  if (has(['parking'])) return 'parking';
  if (has(['bus'])) return 'bus';
  if (has(['tram'])) return 'tram';
  if (has(['subway', 'metro'])) return 'subway';
  if (has(['railway', 'train', 'station'])) return 'station';
  if (has(['airport', 'aerodrome'])) return 'airport';
  if (has(['pharmacy', 'chemist'])) return 'pharmacy';
  if (has(['hospital', 'clinic'])) return 'hospital';
  if (has(['dentist'])) return 'dentist';
  if (has(['doctors', 'medical'])) return 'doctors';
  if (has(['hotel', 'hostel', 'motel', 'lodging', 'guest_house'])) {
    return 'hotel';
  }
  if (has(['bank', 'atm'])) return 'bank';
  if (has(['post'])) return 'post';
  if (has(['police'])) return 'police';
  if (has(['library'])) return 'library';
  if (has(['university', 'college'])) return 'university';
  if (has(['school', 'kindergarten'])) return 'school';
  if (has(['stadium'])) return 'stadium';
  if (has(['gym', 'fitness', 'sport', 'pitch', 'golf'])) return 'sport';
  if (has(['hairdresser', 'beauty', 'cosmetics'])) return 'beauty';
  if (has(['car_repair', 'car_wash'])) return 'car_repair';
  if (has(['veterinary'])) return 'veterinary';
  if (has(['museum', 'gallery', 'arts_centre'])) return 'museum';
  if (has(['castle', 'fort'])) return 'castle';
  if (has(['theatre', 'theater'])) return 'theatre';
  if (has(['cinema'])) return 'cinema';
  if (has(['attraction', 'tourist', 'monument', 'memorial', 'viewpoint'])) {
    return 'attraction';
  }
  if (has(['worship', 'church', 'mosque', 'synagogue', 'temple'])) {
    return 'worship';
  }
  if (has(['park', 'garden', 'playground', 'nature'])) return 'park';
  if (has(['shop', 'clothes', 'shoes', 'books', 'gift', 'store'])) {
    return 'shop';
  }
  return 'place';
}

/// Amenity keys present in the OSM tags.
List<String> amenitiesOf(Map<String, String> tags) {
  bool yes(String k) =>
      const ['yes', 'designated', 'only'].contains(tags[k]?.toLowerCase());
  return [
    if (yes('outdoor_seating')) 'terrace',
    if (const ['wlan', 'yes', 'wifi'].contains(tags['internet_access']))
      'wifi',
    if (yes('payment:cards') ||
        yes('payment:credit_cards') ||
        yes('payment:debit_cards'))
      'cards',
    if (tags['wheelchair'] == 'yes') 'wheelchair',
    if (tags['wheelchair'] == 'limited') 'wheelchairPart',
    if (yes('dog') || yes('dogs')) 'dogs',
    if (yes('takeaway')) 'takeaway',
    if (yes('delivery')) 'delivery',
    if (yes('diet:vegetarian')) 'vegetarian',
    if (yes('diet:vegan')) 'vegan',
    if (yes('air_conditioning')) 'aircon',
    if (tags['smoking'] == 'no') 'nosmoking',
    if (yes('toilets')) 'toilets',
  ];
}
