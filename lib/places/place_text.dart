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
  // Planning a route.
  'pickFrom': ['Откуда едем?', 'Where from?', 'Départ ?', '¿Desde dónde?', 'Von wo?'],
  'stopsCar': ['Точки по пути учитываются для авто, велосипеда и пешком', 'Stops on the way work for car, bike and walking', 'Les étapes valent pour la voiture, le vélo et la marche', 'Las paradas valen para coche, bici y a pie', 'Zwischenziele gelten für Auto, Rad und zu Fuß'],
  'whenNow': ['Сейчас', 'Now', 'Maintenant', 'Ahora', 'Jetzt'],
  'whenLeave': ['Отправление', 'Leave at', 'Départ', 'Salida', 'Abfahrt'],
  'whenArrive': ['Прибытие', 'Arrive by', 'Arrivée', 'Llegada', 'Ankunft'],
  'leaveAt': ['Отпр. {t}', 'Leave {t}', 'Départ {t}', 'Salida {t}', 'Ab {t}'],
  'arriveBy': ['Прибыть к {t}', 'Arrive by {t}', 'Arrivée à {t}', 'Llegar a las {t}', 'An bis {t}'],
  'farStart': ['Навигация включится, когда вы будете в начале маршрута', 'Guidance starts once you are at the start of the route', 'Le guidage démarre quand vous êtes au départ', 'La navegación empieza cuando estés en el inicio', 'Die Navigation startet, sobald du am Start bist'],
  'laterTrip': ['До отправления больше трёх часов. Навигация станет доступна позже', 'More than three hours to departure. Guidance opens later', 'Départ dans plus de trois heures. Le guidage sera disponible plus tard', 'Faltan más de tres horas. La navegación estará disponible más tarde', 'Noch über drei Stunden bis zur Abfahrt. Die Navigation gibt es später'],
  'streetTile': ['Улица', 'Street', 'Rue', 'Calle', 'Straße'],
  'pause': ['Перерыв', 'On a break', 'En pause', 'Descanso', 'Pause'],
  'closesSoon': ['Скоро закроется', 'Closes soon', 'Ferme bientôt', 'Cierra pronto', 'Schließt bald'],
  'inMin': ['через {n} мин', 'in {n} min', 'dans {n} min', 'en {n} min', 'in {n} Min.'],
  'holidayHours': ['Сегодня праздник, часы праздничные', 'Public holiday, special hours', 'Jour férié, horaires adaptés', 'Hoy es festivo, horario especial', 'Feiertag, besondere Zeiten'],
  'holidayMaybe': ['Сегодня праздник, часы могут отличаться', 'Public holiday, hours may differ', 'Jour férié, horaires à vérifier', 'Hoy es festivo, el horario puede variar', 'Feiertag, Zeiten können abweichen'],
  'arriveLate': ['Закроется в {t}, вы приедете в {a}', 'Closes at {t}, you arrive at {a}', 'Ferme à {t}, arrivée à {a}', 'Cierra a las {t}, llegas a las {a}', 'Schließt um {t}, Ankunft um {a}'],
  'arriveTight': ['Приедете в {a}, закроется в {t}', 'You arrive at {a}, closes at {t}', 'Arrivée à {a}, ferme à {t}', 'Llegas a las {a}, cierra a las {t}', 'Ankunft um {a}, schließt um {t}'],
  'arriveShut': ['В {a} будет закрыто', 'Closed at {a}', 'Fermé à {a}', 'Cerrado a las {a}', 'Um {a} geschlossen'],
  'arriveOpens': ['Откроется к вашему приезду, в {t}', 'Opens before you arrive, at {t}', 'Ouvre avant votre arrivée, à {t}', 'Abre antes de que llegues, a las {t}', 'Öffnet vor deiner Ankunft, um {t}'],
  'pastTrips': ['Недавние поездки', 'Recent trips', 'Trajets récents', 'Viajes recientes', 'Letzte Fahrten'],
  'tripFrom': ['Откуда: {p}', 'From: {p}', 'De : {p}', 'Desde: {p}', 'Von: {p}'],
  'allTrips': ['Показать все: {n}', 'Show all: {n}', 'Tout afficher : {n}', 'Mostrar todos: {n}', 'Alle anzeigen: {n}'],
  'yesterday': ['Вчера', 'Yesterday', 'Hier', 'Ayer', 'Gestern'],
  'today': ['Сегодня', 'Today', "Aujourd'hui", 'Hoy', 'Heute'],
  'tomorrow': ['Завтра', 'Tomorrow', 'Demain', 'Mañana', 'Morgen'],
  'sortFast': ['Быстрее', 'Fastest', 'Plus rapide', 'Más rápido', 'Schneller'],
  'sortChanges': ['Меньше пересадок', 'Fewer changes', 'Moins de changements', 'Menos transbordos', 'Weniger Umstiege'],
  'sortWalk': ['Меньше пешком', 'Less walking', 'Moins de marche', 'Menos a pie', 'Weniger Fußweg'],
  'goHere': ['Сюда', 'Go here', 'Y aller', 'Ir aquí', 'Hierher'],
  'goFrom': ['Отсюда', 'From here', "D'ici", 'Desde aquí', 'Von hier'],
  'startAt': ['Начало: {p}', 'Start: {p}', 'Départ : {p}', 'Inicio: {p}', 'Start: {p}'],
  'pickEnd': ['Нажмите на карте, куда ехать, или найдите место', 'Tap the destination on the map or search for it', 'Touchez la destination sur la carte ou cherchez-la', 'Toca el destino en el mapa o búscalo', 'Ziel auf der Karte antippen oder suchen'],
  'fromMe': ['от меня', 'from me', 'depuis ma position', 'desde mi posición', 'von mir'],
  'chooseTo': ['выбрать куда', 'choose where', 'choisir où', 'elegir adónde', 'Ziel wählen'],
  'noTrips': ['На это время транспорта здесь нет. Попробуйте другое время, пешком или на машине', 'No transport here at this time. Try another time, walking or driving', 'Aucun transport ici à cette heure. Essayez une autre heure, à pied ou en voiture', 'No hay transporte aquí a esta hora. Prueba otra hora, a pie o en coche', 'Zu dieser Zeit fährt hier nichts. Andere Zeit, zu Fuß oder mit dem Auto versuchen'],
  // Search.
  'kindNear': ['{k} рядом', '{k} nearby', '{k} à proximité', '{k} cerca', '{k} in der Nähe'],
  // A copy of the places.
  'copySave': ['Сохранить копию мест', 'Save a copy of places', 'Sauvegarder les lieux', 'Guardar copia de lugares', 'Orte sichern'],
  'copySaveSub': ['Дом, работа, избранное и история в файл', 'Home, work, favourites and history to a file', 'Domicile, travail, favoris et historique', 'Casa, trabajo, favoritos e historial', 'Zuhause, Arbeit, Favoriten und Verlauf'],
  'copyLoad': ['Восстановить из копии', 'Restore from a copy', 'Restaurer une sauvegarde', 'Restaurar una copia', 'Sicherung laden'],
  'copySaved': ['Копия сохранена', 'Copy saved', 'Sauvegarde créée', 'Copia guardada', 'Gesichert'],
  'copyLoaded': ['Восстановлено мест: {n}', 'Places restored: {n}', 'Lieux restaurés : {n}', 'Lugares restaurados: {n}', 'Orte wiederhergestellt: {n}'],
  'copyBad': ['Это не копия мест Navigo', 'This is not a copy of Navigo places', "Ce fichier n'est pas une sauvegarde Navigo", 'No es una copia de lugares de Navigo', 'Das ist keine Navigo-Sicherung'],
  'copyFail': ['Не удалось сохранить файл', 'The file could not be saved', "Impossible d'enregistrer le fichier", 'No se pudo guardar el archivo', 'Datei konnte nicht gespeichert werden'],
  // Eight directions, clockwise from north.
  'compass8': ['С|СВ|В|ЮВ|Ю|ЮЗ|З|СЗ', 'N|NE|E|SE|S|SW|W|NW', 'N|NE|E|SE|S|SO|O|NO', 'N|NE|E|SE|S|SO|O|NO', 'N|NO|O|SO|S|SW|W|NW'],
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
  'allDay': ['Весь день', '24 hours', '24 h/24', '24 horas', '24 Std.'],
  'lateBy': ['+{n} мин', '+{n} min', '+{n} min', '+{n} min', '+{n} Min.'],
  'runLate': ['{l} опаздывает на {n} мин', '{l} is {n} min late', '{l} a {n} min de retard', '{l} lleva {n} min de retraso', '{l} hat {n} Min. Verspätung'],
  'runCancelled': ['Рейс {l} отменён, маршрут изменён', '{l} is cancelled, new route', '{l} est supprimé, nouvel itinéraire', '{l} cancelado, nueva ruta', '{l} fällt aus, neue Route'],
  'list_want': ['Хочу посетить', 'Want to go', 'À visiter', 'Quiero ir', 'Möchte hin'],
  'list_food': ['Кафе и рестораны', 'Food and drink', 'Cafés et restaurants', 'Comer y beber', 'Essen und Trinken'],
  'lists': ['Списки', 'Lists', 'Listes', 'Listas', 'Listen'],
  'listAll': ['Все', 'All', 'Tout', 'Todos', 'Alle'],
  'listNew': ['Новый список', 'New list', 'Nouvelle liste', 'Nueva lista', 'Neue Liste'],
  'listEdit': ['Изменить список', 'Edit list', 'Modifier la liste', 'Editar lista', 'Liste bearbeiten'],
  'listName': ['Название списка', 'List name', 'Nom de la liste', 'Nombre de la lista', 'Name der Liste'],
  'listDrop': ['Удалить список', 'Delete list', 'Supprimer la liste', 'Eliminar lista', 'Liste löschen'],
  'listDropAsk': ['Места останутся в избранном.', 'The places stay saved.', 'Les lieux restent enregistrés.', 'Los lugares seguirán guardados.', 'Die Orte bleiben gespeichert.'],
  'listEmpty': ['Здесь пока пусто', 'Nothing here yet', "Rien ici pour l'instant", 'Aún no hay nada', 'Noch nichts hier'],
  'listHint': ['Откройте место, нажмите «Сохранить» и отметьте список', 'Open a place, tap Save and pick the list', 'Ouvrez un lieu, touchez Enregistrer et choisissez la liste', 'Abre un lugar, toca Guardar y elige la lista', 'Ort öffnen, auf Speichern tippen und Liste wählen'],
  'addrTitle': ['Адреса без интернета', 'Addresses offline', 'Adresses hors ligne', 'Direcciones sin conexión', 'Adressen offline'],
  'addrAdd': ['Добавить департамент Франции', 'Add a French département', 'Ajouter un département', 'Añadir un departamento francés', 'Französisches Département hinzufügen'],
  'addrHint': ['Поиск улиц и домов будет работать без сети', 'Streets and house numbers can be found with no network', 'Rues et numéros trouvables sans réseau', 'Calles y números disponibles sin red', 'Straßen und Hausnummern ohne Netz finden'],
  'addrPack': ['Подготовка…', 'Preparing…', 'Préparation…', 'Preparando…', 'Wird vorbereitet …'],
  'addrFind': ['Название или номер', 'Name or number', 'Nom ou numéro', 'Nombre o número', 'Name oder Nummer'],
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
