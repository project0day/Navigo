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
  'reviews': ['Отзывы', 'Reviews', 'Avis', 'Opiniones', 'Bewertungen'],
  'reviewCount': ['Отзывов: {n}', 'Reviews: {n}', 'Avis : {n}', 'Opiniones: {n}', 'Bewertungen: {n}'],
  'allReviews': ['Показать все: {n}', 'Show all: {n}', 'Tout afficher : {n}', 'Mostrar todas: {n}', 'Alle anzeigen: {n}'],
  'reviewSource': ['Открытые отзывы Mangrove, CC BY 4.0', 'Open reviews by Mangrove, CC BY 4.0', 'Avis ouverts Mangrove, CC BY 4.0', 'Opiniones abiertas de Mangrove, CC BY 4.0', 'Offene Bewertungen von Mangrove, CC BY 4.0'],
  'guest': ['Гость', 'Guest', 'Anonyme', 'Anónimo', 'Gast'],
  'hyg_excellent': ['Гигиена: отлично', 'Hygiene: very good', 'Hygiène : très satisfaisant', 'Higiene: muy satisfactoria', 'Hygiene: sehr gut'],
  'hyg_good': ['Гигиена: хорошо', 'Hygiene: good', 'Hygiène : satisfaisant', 'Higiene: satisfactoria', 'Hygiene: gut'],
  'hyg_improve': ['Гигиена: есть замечания', 'Hygiene: to improve', 'Hygiène : à améliorer', 'Higiene: mejorable', 'Hygiene: verbesserungsbedürftig'],
  'hyg_urgent': ['Гигиена: серьёзные нарушения', 'Hygiene: urgent issues', 'Hygiène : à corriger de manière urgente', 'Higiene: problemas graves', 'Hygiene: dringende Mängel'],
  'hygSource': ["Проверка государства от {d}, Alim'confiance", "State inspection of {d}, Alim'confiance", "Contrôle officiel du {d}, Alim'confiance", "Inspección oficial del {d}, Alim'confiance", "Amtliche Kontrolle vom {d}, Alim'confiance"],
  'secApp': ['Приложение', 'App', 'Application', 'Aplicación', 'App'],
  'abLead': ['Спокойная карта с собственным стилем и навигатор без рекламы и регистрации.', 'A calm map with its own style and a navigator without ads or sign-up.', 'Une carte apaisée au style original et un navigateur sans publicité ni compte.', 'Un mapa sereno con estilo propio y un navegador sin anuncios ni registro.', 'Eine ruhige Karte mit eigenem Stil und Navigation ohne Werbung und Anmeldung.'],
  'abVersion': ['Версия {v}', 'Version {v}', 'Version {v}', 'Versión {v}', 'Version {v}'],
  'abCan': ['Что умеет', 'What it does', 'Fonctions', 'Qué hace', 'Funktionen'],
  'abMap': ['Свой стиль карты', 'Own map style', 'Style de carte original', 'Estilo de mapa propio', 'Eigener Kartenstil'],
  'abMapSub': ['Светлая Atlas и тёмная Onyx: свои дороги, подписи и значки, чёткие на любом масштабе.', 'Light Atlas and dark Onyx: own roads, labels and icons, clear at every zoom.', 'Atlas clair et Onyx sombre : routes, noms et icônes propres, nets à tous les zooms.', 'Atlas claro y Onyx oscuro: carreteras, nombres e iconos propios, nítidos en todo zoom.', 'Helles Atlas und dunkles Onyx: eigene Straßen, Namen und Symbole, klar in jedem Zoom.'],
  'abDrive': ['Ведение голосом', 'Voice guidance', 'Guidage vocal', 'Guía por voz', 'Sprachführung'],
  'abDriveSub': ['Полосы, ограничения скорости, предупреждения о радарах, работа в тоннеле и на экране блокировки.', 'Lanes, speed limits, camera warnings, tunnels and the lock screen.', 'Voies, limitations, alertes radars, tunnels et écran verrouillé.', 'Carriles, límites, avisos de radares, túneles y pantalla bloqueada.', 'Fahrspuren, Tempolimits, Blitzerwarnungen, Tunnel und Sperrbildschirm.'],
  'abRoads': ['Платно, бесплатно, коротко', 'Tolls, free or short', 'Péage, gratuit ou court', 'Con peaje, gratis o corta', 'Maut, mautfrei oder kurz'],
  'abRoadsSub': ['Варианты рядом с километрами платных дорог. Остановки по пути с ценой топлива.', 'Routes side by side with toll distance. Stops on the way with fuel prices.', 'Itinéraires comparés avec la distance à péage. Arrêts en route et prix du carburant.', 'Rutas comparadas con los kilómetros de peaje. Paradas en ruta y precios de combustible.', 'Routen im Vergleich mit Mautstrecke. Stopps unterwegs mit Kraftstoffpreisen.'],
  'abTransit': ['Транспорт, велосипед, пешком', 'Transit, bike, on foot', 'Transports, vélo, à pied', 'Transporte, bici, a pie', 'Bus und Bahn, Rad, zu Fuß'],
  'abTransitSub': ['Пересадки, опоздания, напоминание о выходе и высоты маршрута.', 'Changes, delays, a reminder to leave and route heights.', 'Correspondances, retards, rappel de départ et relief.', 'Transbordos, retrasos, aviso de salida y desniveles.', 'Umstiege, Verspätungen, Abfahrtserinnerung und Höhenprofil.'],
  'abPlaces': ['Места и вид с улицы', 'Places and street view', 'Lieux et vue de la rue', 'Lugares y vista de calle', 'Orte und Straßenansicht'],
  'abPlacesSub': ['Часы работы, фото, отзывы, свежий спутник и панорамы улиц.', 'Opening hours, photos, reviews, fresh aerial imagery and street panoramas.', 'Horaires, photos, avis, vues aériennes récentes et panoramas.', 'Horarios, fotos, reseñas, imágenes aéreas recientes y panorámicas.', 'Öffnungszeiten, Fotos, Bewertungen, aktuelle Luftbilder und Panoramen.'],
  'abOffline': ['Без интернета', 'Offline', 'Hors ligne', 'Sin conexión', 'Offline'],
  'abOfflineSub': ['Скачанные области, маршруты по ним и голос на телефоне.', 'Downloaded areas, routes inside them and on-device voices.', 'Zones téléchargées, itinéraires et voix sur le téléphone.', 'Zonas descargadas, sus rutas y voces en el teléfono.', 'Geladene Gebiete, Routen darin und Stimmen auf dem Telefon.'],
  'abPrivacy': ['Личные данные', 'Privacy', 'Vie privée', 'Privacidad', 'Datenschutz'],
  'abLocal': ['Всё своё на телефоне', 'Your data stays on the phone', 'Vos données restent sur le téléphone', 'Tus datos se quedan en el teléfono', 'Deine Daten bleiben auf dem Telefon'],
  'abLocalSub': ['Дом, работа, списки мест и история поездок. Без аккаунта, рекламы и слежки.', 'Home, work, place lists and trip history. No account, ads or tracking.', 'Domicile, travail, listes et trajets. Sans compte, publicité ni pistage.', 'Casa, trabajo, listas y viajes. Sin cuenta, anuncios ni rastreo.', 'Zuhause, Arbeit, Listen und Fahrten. Kein Konto, keine Werbung, kein Tracking.'],
  'abOnline': ['Что уходит в сеть', 'What goes online', 'Ce qui passe en ligne', 'Qué se envía', 'Was online geht'],
  'abOnlineSub': ['Точки маршрута, текст поиска и область карты отправляются открытым службам, чтобы получить ответ.', 'Route points, search text and the map area are sent to open services to get an answer.', "Points d'itinéraire, recherches et zone affichée sont envoyés à des services ouverts pour obtenir une réponse.", 'Los puntos de ruta, las búsquedas y la zona del mapa se envían a servicios abiertos para obtener respuesta.', 'Routenpunkte, Suchtext und Kartenausschnitt gehen an offene Dienste, um eine Antwort zu erhalten.'],
  'abLegal': ['Код и лицензии', 'Code and licences', 'Code et licences', 'Código y licencias', 'Code und Lizenzen'],
  'linesLayer': ['Линии транспорта', 'Transit lines', 'Lignes de transport', 'Líneas de transporte', 'Nahverkehrslinien'],
  'linesSub': ['Трамвай и метро, ближе — автобусы', 'Trams and metro, buses when closer', 'Tram et métro, bus de plus près', 'Tranvía y metro, autobuses de cerca', 'Tram und U-Bahn, Busse aus der Nähe'],
  'airLayer': ['Качество воздуха', 'Air quality', 'Qualité de l’air', 'Calidad del aire', 'Luftqualität'],
  'airSub': ['Европейский индекс, обновляется каждый час', 'European index, updated hourly', 'Indice européen, mis à jour chaque heure', 'Índice europeo, se actualiza cada hora', 'Europäischer Index, stündlich aktualisiert'],
  'airGood': ['хороший', 'good', 'bon', 'buena', 'gut'],
  'airFair': ['неплохой', 'fair', 'correct', 'razonable', 'ordentlich'],
  'airModerate': ['средний', 'moderate', 'moyen', 'moderada', 'mäßig'],
  'airPoor': ['плохой', 'poor', 'mauvais', 'mala', 'schlecht'],
  'airBad': ['очень плохой', 'very poor', 'très mauvais', 'muy mala', 'sehr schlecht'],
  'airAwful': ['опасный', 'extremely poor', 'extrêmement mauvais', 'extremadamente mala', 'extrem schlecht'],
  'airNow': ['Воздух: {b}', 'Air: {b}', 'Air : {b}', 'Aire: {b}', 'Luft: {b}'],
  'fireLayer': ['Пожары', 'Wildfires', 'Incendies', 'Incendios', 'Brände'],
  'fireSub': ['Очаги со спутников NASA за сутки', 'NASA satellite hot spots, last 24 hours', 'Foyers vus par les satellites NASA, 24 h', 'Focos vistos por satélites NASA, 24 h', 'Brandherde von NASA-Satelliten, 24 Std.'],
  'fireDay': ['Очаги за 24 часа', 'Hot spots, last 24 h', 'Foyers des 24 h', 'Focos en 24 h', 'Brandherde, 24 Std.'],
  'fireSpot': ['Очаг огня', 'Hot spot', 'Foyer détecté', 'Foco detectado', 'Brandherd'],
  'fireHour': ['меньше часа назад', 'less than an hour ago', 'il y a moins d’une heure', 'hace menos de una hora', 'vor weniger als einer Stunde'],
  'fireAgo': ['{h} ч назад', '{h} h ago', 'il y a {h} h', 'hace {h} h', 'vor {h} Std.'],
  'firePower': ['Мощность излучения {p} МВт', 'Radiated power {p} MW', 'Puissance rayonnée {p} MW', 'Potencia radiada {p} MW', 'Strahlungsleistung {p} MW'],
  'fireNote': ['Спутник видит тепло, а не сам пожар: это может быть и завод, и сжигание травы. Снимки приходят с задержкой до нескольких часов. При опасности слушайте местные службы.', 'The satellite sees heat, not the fire itself: it can also be a factory or a field burn. Images arrive up to several hours late. In danger, follow the local services.', 'Le satellite voit la chaleur, pas le feu : il peut s’agir d’une usine ou d’un brûlage. Les images arrivent avec quelques heures de retard. En cas de danger, suivez les services locaux.', 'El satélite ve calor, no el fuego: puede ser una fábrica o una quema. Las imágenes llegan con horas de retraso. En caso de peligro, siga a los servicios locales.', 'Der Satellit sieht Wärme, nicht das Feuer: Es kann auch eine Fabrik oder ein Feldbrand sein. Bilder kommen Stunden später. Bei Gefahr den örtlichen Diensten folgen.'],
  'dataSky': ['Погода, воздух, пожары', 'Weather, air, fires', 'Météo, air, incendies', 'Tiempo, aire, incendios', 'Wetter, Luft, Brände'],
  'abSource': ['Исходный код', 'Source code', 'Code source', 'Código fuente', 'Quellcode'],
  'abData': ['Источники данных', 'Data sources', 'Sources des données', 'Fuentes de datos', 'Datenquellen'],
  'abDataSub': ['Карта, снимки, маршруты, места', 'Map, imagery, routes, places', 'Carte, images, itinéraires, lieux', 'Mapa, imágenes, rutas, lugares', 'Karte, Bilder, Routen, Orte'],
  'abLicenses': ['Лицензии', 'Licences', 'Licences', 'Licencias', 'Lizenzen'],
  'abLicensesSub': ['Navigo: GPL-3.0. Библиотеки: свои лицензии', 'Navigo: GPL-3.0. Libraries: their own', 'Navigo : GPL-3.0. Bibliothèques : les leurs', 'Navigo: GPL-3.0. Bibliotecas: las suyas', 'Navigo: GPL-3.0. Bibliotheken: eigene'],
  'abSafety': ['Данные карты могут быть неполными. Знаки и обстановка на дороге всегда важнее подсказок.', 'Map data can be incomplete. Signs and the real road always come first.', 'Les données peuvent être incomplètes. La signalisation et la route réelle priment toujours.', 'Los datos pueden estar incompletos. Las señales y la vía real siempre mandan.', 'Kartendaten können unvollständig sein. Schilder und Verkehrslage gehen immer vor.'],
  'dataLead': ['Приложение работает на открытых данных. Спасибо всем, кто их собирает.', 'The app runs on open data. Thanks to everyone who collects it.', "L'application utilise des données ouvertes. Merci à tous les contributeurs.", 'La aplicación usa datos abiertos. Gracias a quienes los recopilan.', 'Die App nutzt offene Daten. Danke an alle, die sie sammeln.'],
  'dataMap': ['Карта', 'Map', 'Carte', 'Mapa', 'Karte'],
  'dataAir': ['Снимки', 'Imagery', 'Images aériennes', 'Imágenes', 'Luftbilder'],
  'dataRoute': ['Маршруты', 'Routing', 'Itinéraires', 'Rutas', 'Routen'],
  'dataTransit': ['Транспорт', 'Public transport', 'Transports', 'Transporte', 'Nahverkehr'],
  'dataPlaces': ['Адреса и места', 'Addresses and places', 'Adresses et lieux', 'Direcciones y lugares', 'Adressen und Orte'],
  'dataStreet': ['Вид с улицы', 'Street view', 'Vue de la rue', 'Vista de calle', 'Straßenansicht'],
  'dataTraffic': ['Пробки и перекрытия', 'Traffic and closures', 'Trafic et fermetures', 'Tráfico y cortes', 'Verkehr und Sperrungen'],
  'dataSpace': ['Небо и Земля', 'Sky and Earth', 'Ciel et Terre', 'Cielo y Tierra', 'Himmel und Erde'],
  'dataFuel': ['Цены на топливо', 'Fuel prices', 'Prix des carburants', 'Precios de combustible', 'Kraftstoffpreise'],
  'dataVoice': ['Голос', 'Voice', 'Voix', 'Voz', 'Stimme'],
  'donate': ['Поддержать проект', 'Support the project', 'Soutenir le projet', 'Apoyar el proyecto', 'Projekt unterstützen'],
  'donateRow': ['Кофе или криптовалюта', 'A coffee or crypto', 'Un café ou des cryptos', 'Un café o criptomonedas', 'Ein Kaffee oder Krypto'],
  'donateLead': ['Navigo делает один человек, без рекламы и платных функций. Любая сумма помогает развивать приложение.', 'Navigo is made by one person, without ads or paid features. Any amount helps it grow.', "Navigo est créé par une seule personne, sans publicité ni options payantes. Chaque don aide à l'améliorer.", 'Navigo lo hace una sola persona, sin anuncios ni funciones de pago. Cualquier cantidad ayuda a mejorarlo.', 'Navigo wird von einer Person entwickelt, ohne Werbung und Bezahlfunktionen. Jeder Betrag hilft.'],
  'donateCoffee': ['Угостить кофе', 'Buy me a coffee', 'Offrir un café', 'Invitar a un café', 'Einen Kaffee spendieren'],
  'donateKofi': ['Через Ko-fi, без криптовалюты', 'On Ko-fi, no crypto needed', 'Sur Ko-fi, sans cryptomonnaie', 'En Ko-fi, sin criptomonedas', 'Über Ko-fi, ohne Krypto'],
  'donateCrypto': ['Криптовалюта', 'Crypto', 'Cryptomonnaies', 'Criptomonedas', 'Krypto'],
  'donateComment': ['Комментарий: {n}', 'Comment: {n}', 'Commentaire : {n}', 'Comentario: {n}', 'Kommentar: {n}'],
  'donateMust': ['Обязательно укажите, иначе перевод не дойдёт', 'Required, the transfer will not arrive without it', "Obligatoire, sinon le virement n'arrivera pas", 'Obligatorio, sin él la transferencia no llegará', 'Pflicht, sonst kommt die Überweisung nicht an'],
  'donateCopy': ['Скопировать адрес', 'Copy address', "Copier l'adresse", 'Copiar dirección', 'Adresse kopieren'],
  'donateCopied': ['Адрес {c} скопирован', '{c} address copied', 'Adresse {c} copiée', 'Dirección de {c} copiada', '{c}-Adresse kopiert'],
  'donateCommentCopied': ['Комментарий скопирован', 'Comment copied', 'Commentaire copié', 'Comentario copiado', 'Kommentar kopiert'],
  'donateWallet': ['Открыть в кошельке', 'Open in a wallet', 'Ouvrir dans un portefeuille', 'Abrir en un monedero', 'In Wallet öffnen'],
  'donateNoWallet': ['Подходящего кошелька на телефоне нет', 'No matching wallet on this phone', 'Aucun portefeuille compatible sur ce téléphone', 'No hay un monedero compatible en este teléfono', 'Keine passende Wallet auf diesem Telefon'],
  'donateNote': ['Спасибо! Все функции остаются бесплатными, с поддержкой и без неё.', 'Thank you! Every feature stays free, with support or without.', 'Merci ! Toutes les fonctions restent gratuites, avec ou sans soutien.', '¡Gracias! Todas las funciones siguen siendo gratuitas, con o sin apoyo.', 'Danke! Alle Funktionen bleiben kostenlos, mit oder ohne Unterstützung.'],
  'flatWay': ['Ровнее', 'Flatter', 'Plus plat', 'Más llano', 'Flacher'],
  'climbUp': ['Подъём', 'Climb', 'Montée', 'Subida', 'Aufstieg'],
  'climbDown': ['Спуск', 'Descent', 'Descente', 'Bajada', 'Abstieg'],
  'climbFlat': ['почти без подъёмов', 'almost flat', 'presque plat', 'casi llano', 'fast flach'],
  'myTrips': ['Мои поездки', 'My trips', 'Mes trajets', 'Mis viajes', 'Meine Fahrten'],
  'myTripsSub': ['Поездки с навигатором. Хранятся только на этом телефоне.', 'Trips with guidance. Kept on this phone only.', 'Trajets avec guidage. Conservés uniquement sur ce téléphone.', 'Viajes con guía. Solo se guardan en este teléfono.', 'Fahrten mit Navigation. Nur auf diesem Telefon gespeichert.'],
  'myTripsRow': ['Километры, время и топливо за месяц', 'Distance, time and fuel by month', 'Distance, temps et carburant par mois', 'Distancia, tiempo y combustible al mes', 'Strecke, Zeit und Kraftstoff im Monat'],
  'months': ['янв фев мар апр май июн июл авг сен окт ноя дек', 'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec', 'janv févr mars avr mai juin juil août sept oct nov déc', 'ene feb mar abr may jun jul ago sep oct nov dic', 'Jan Feb Mär Apr Mai Jun Jul Aug Sep Okt Nov Dez'],
  'tripDist': ['Расстояние', 'Distance', 'Distance', 'Distancia', 'Strecke'],
  'tripTime': ['В пути', 'Time', 'Temps', 'Tiempo', 'Zeit'],
  'tripCount': ['Поездок', 'Trips', 'Trajets', 'Viajes', 'Fahrten'],
  'tripOne': ['Поездка', 'Trip', 'Trajet', 'Viaje', 'Fahrt'],
  'tripsNone': ['В этом месяце поездок ещё нет', 'No trips this month yet', 'Aucun trajet ce mois-ci', 'Aún no hay viajes este mes', 'Noch keine Fahrten in diesem Monat'],
  'litre': ['л', 'l', 'l', 'l', 'l'],
  'per100': ['{n} л на 100 км', '{n} l per 100 km', '{n} l aux 100 km', '{n} l a los 100 km', '{n} l auf 100 km'],
  'deskNear': ['рядом', 'nearby', 'à côté', 'cerca', 'hier'],
  'deskEmpty': ['Добавьте дом и работу в Navigo', 'Set home and work in Navigo', 'Ajoutez domicile et travail dans Navigo', 'Añade casa y trabajo en Navigo', 'Zuhause und Arbeit in Navigo festlegen'],
  'remind': ['Напомнить в {t}', 'Remind me at {t}', 'Me rappeler à {t}', 'Avisarme a las {t}', 'Um {t} erinnern'],
  'remindOn': ['Напомню в {t}', 'Reminder set for {t}', 'Rappel prévu à {t}', 'Aviso a las {t}', 'Erinnerung um {t}'],
  'leaveTitle': ['Пора выезжать', 'Time to leave', "C'est l'heure de partir", 'Hora de salir', 'Zeit zum Losgehen'],
  'leaveText': ['Выйти в {t} · {l} от «{s}» в {b}', 'Leave at {t} · {l} from {s} at {b}', 'Partir à {t} · {l} depuis {s} à {b}', 'Salir a las {t} · {l} desde {s} a las {b}', 'Los um {t} · {l} ab {s} um {b}'],
  'leaveRide': ['рейс', 'ride', 'départ', 'salida', 'Abfahrt'],
  'leaveLate': ['опаздывает на {d} мин', '{d} min late', '{d} min de retard', '{d} min de retraso', '{d} Min. Verspätung'],
  'leaveGone': ['Рейс {l} отменён, выберите другой', '{l} is cancelled, pick another', '{l} est supprimé, choisissez-en un autre', '{l} cancelado, elige otro', '{l} fällt aus, bitte andere Fahrt wählen'],
  'leaveChannel': ['Пора выезжать', 'Time to leave', 'Heure de départ', 'Hora de salir', 'Losgehen'],
  'stopBy': ['Заехать по пути', 'Add a stop', 'Ajouter un arrêt', 'Añadir una parada', 'Zwischenstopp'],
  'stopSet': ['Остановка на маршруте', 'Stop on the route', "Arrêt sur l'itinéraire", 'Parada en la ruta', 'Stopp auf der Route'],
  'stopDrop': ['Убрать остановку', 'Remove the stop', "Supprimer l'arrêt", 'Quitar la parada', 'Stopp entfernen'],
  'stopIn': ['через {d}', 'in {d}', 'dans {d}', 'a {d}', 'in {d}'],
  'stopFree': ['по пути', 'on the way', 'sur la route', 'de camino', 'auf dem Weg'],
  'stopNone': ['По пути ничего не нашлось', 'Nothing found along the way', 'Rien trouvé sur la route', 'Nada en el camino', 'Nichts auf dem Weg gefunden'],
  'stopAdded': ['Заедем: {p}', 'Stop added: {p}', 'Arrêt ajouté : {p}', 'Parada añadida: {p}', 'Stopp hinzugefügt: {p}'],
  'stopGone': ['Остановка убрана', 'Stop removed', 'Arrêt supprimé', 'Parada quitada', 'Stopp entfernt'],
  'lessToll': ['Меньше платных', 'Fewer tolls', 'Moins de péages', 'Menos peajes', 'Weniger Maut'],
  'otherWay': ['Другой путь', 'Another way', 'Autre route', 'Otra ruta', 'Andere Route'],
  'tollKm': ['Платно {d}', 'Tolls {d}', 'Péage {d}', 'Peaje {d}', 'Maut {d}'],
  'tollNone': ['Бесплатно', 'No tolls', 'Sans péage', 'Sin peajes', 'Mautfrei'],
  'diesel': ['Дизель', 'Diesel', 'Gazole', 'Diésel', 'Diesel'],
  'cheapest': ['Дешевле', 'Cheapest', 'Moins cher', 'Más barato', 'Günstigste'],
  'outOfStock': ['Нет в наличии', 'Out of stock', 'En rupture', 'Agotado', 'Ausverkauft'],
  'pumpAllDay': ['Оплата картой 24/7', 'Card payment 24/7', 'Automate CB 24h/24', 'Pago con tarjeta 24 h', 'Kartenzahlung rund um die Uhr'],
  'fuelPrices': ['Цены за литр', 'Prices per litre', 'Prix au litre', 'Precios por litro', 'Preise pro Liter'],
  'power': ['До {n} кВт', 'Up to {n} kW', "Jusqu'à {n} kW", 'Hasta {n} kW', 'Bis {n} kW'],
  'spots': ['Мест: {n}', 'Spaces: {n}', 'Places : {n}', 'Plazas: {n}', 'Plätze: {n}'],
  'feeYes': ['Платно', 'Paid', 'Payant', 'De pago', 'Kostenpflichtig'],
  'feeNo': ['Бесплатно', 'Free', 'Gratuit', 'Gratis', 'Kostenlos'],
  'underground': ['Подземная', 'Underground', 'Souterrain', 'Subterráneo', 'Tiefgarage'],
  'multistorey': ['Многоуровневая', 'Multi-storey', 'À étages', 'De varias plantas', 'Parkhaus'],
  'parkNear': ['Парковки у цели', 'Parking at destination', "Parkings à l'arrivée", 'Aparcar en el destino', 'Parken am Ziel'],
  'myCar': ['Моя машина', 'My car', 'Ma voiture', 'Mi coche', 'Mein Auto'],
  'carKept': ['Место машины отмечено на карте', 'Your car is marked on the map', 'Voiture marquée sur la carte', 'Coche marcado en el mapa', 'Auto auf der Karte markiert'],
  'carHere': ['Машина здесь', 'Car is here', 'Voiture ici', 'Coche aquí', 'Auto steht hier'],
  'carGone': ['Убрать метку машины', 'Remove the car marker', 'Retirer la voiture', 'Quitar el coche', 'Auto entfernen'],
  'tripNote': ['Еду: {p}. Буду примерно в {t}', 'On my way to {p}. I should arrive around {t}', 'En route vers {p}. Arrivée vers {t}', 'Voy a {p}. Llego sobre las {t}', 'Unterwegs nach {p}. Ankunft gegen {t}'],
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
  // Sky.
  'skyTitle': ['Небо сегодня', 'Sky today', 'Le ciel ce soir', 'El cielo hoy', 'Himmel heute'],
  'skySub': ['Луна, закат, МКС и звёзды', 'Moon, sunset, station and stars', 'Lune, coucher du soleil, ISS et étoiles', 'Luna, atardecer, EEI y estrellas', 'Mond, Sonnenuntergang, ISS und Sterne'],
  'skyLit': ['освещена на {p}%', '{p}% lit', 'éclairée à {p} %', 'iluminada al {p} %', 'zu {p} % beleuchtet'],
  'moonNew': ['Новолуние', 'New Moon', 'Nouvelle Lune', 'Luna nueva', 'Neumond'],
  'moonWaxCrescent': ['Молодая Луна', 'Waxing crescent', 'Premier croissant', 'Luna creciente', 'Zunehmende Sichel'],
  'moonFirst': ['Первая четверть', 'First quarter', 'Premier quartier', 'Cuarto creciente', 'Erstes Viertel'],
  'moonWaxGibbous': ['Растущая Луна', 'Waxing gibbous', 'Gibbeuse croissante', 'Gibosa creciente', 'Zunehmender Mond'],
  'moonFull': ['Полнолуние', 'Full Moon', 'Pleine Lune', 'Luna llena', 'Vollmond'],
  'moonWaneGibbous': ['Убывающая Луна', 'Waning gibbous', 'Gibbeuse décroissante', 'Gibosa menguante', 'Abnehmender Mond'],
  'moonLast': ['Последняя четверть', 'Last quarter', 'Dernier quartier', 'Cuarto menguante', 'Letztes Viertel'],
  'moonWaneCrescent': ['Старая Луна', 'Waning crescent', 'Dernier croissant', 'Luna menguante', 'Abnehmende Sichel'],
  'moonrise': ['Восход Луны', 'Moonrise', 'Lever de Lune', 'Salida de la Luna', 'Mondaufgang'],
  'moonset': ['Заход Луны', 'Moonset', 'Coucher de Lune', 'Puesta de la Luna', 'Monduntergang'],
  'nextFull': ['полнолуние {d}', 'full Moon on {d}', 'pleine Lune le {d}', 'luna llena el {d}', 'Vollmond am {d}'],
  'sunsetRow': ['Закат', 'Sunset', 'Coucher du soleil', 'Atardecer', 'Sonnenuntergang'],
  'sunriseRow': ['Рассвет', 'Sunrise', 'Lever du soleil', 'Amanecer', 'Sonnenaufgang'],
  'goldFrom': ['золотой свет с {t}', 'golden light from {t}', 'lumière dorée dès {t}', 'luz dorada desde las {t}', 'goldenes Licht ab {t}'],
  'goldTill': ['золотой свет до {t}', 'golden light until {t}', 'lumière dorée jusqu’à {t}', 'luz dorada hasta las {t}', 'goldenes Licht bis {t}'],
  'sunNever': ['сегодня Солнце не меняет горизонт', 'no sunset or sunrise today', 'ni lever ni coucher aujourd’hui', 'hoy no hay amanecer ni atardecer', 'heute kein Auf- oder Untergang'],
  'issRow': ['Пролёт МКС', 'Station flyby', 'Passage de l’ISS', 'Paso de la EEI', 'ISS-Überflug'],
  'issWay': ['{a} → {b}, {m} мин', '{a} → {b}, {m} min', '{a} → {b}, {m} min', '{a} → {b}, {m} min', '{a} → {b}, {m} Min.'],
  'issNone': ['в ближайшие двое суток не видно', 'not visible in the next two days', 'pas visible dans les deux jours', 'no visible en los próximos dos días', 'in den nächsten zwei Tagen nicht sichtbar'],
  'issNoData': ['нет данных об орбите', 'no orbit data', 'pas de données d’orbite', 'sin datos de órbita', 'keine Bahndaten'],
  'auroraRow': ['Северное сияние', 'Aurora', 'Aurore boréale', 'Aurora', 'Polarlicht'],
  'auroraNo': ['здесь не видно', 'not visible here', 'pas visible ici', 'aquí no se ve', 'hier nicht sichtbar'],
  'auroraLow': ['может мелькнуть низко на севере', 'may glow low in the north', 'peut-être bas au nord', 'quizá baja al norte', 'vielleicht tief im Norden'],
  'auroraYes': ['можно увидеть этой ночью', 'can be seen tonight', 'visible cette nuit', 'visible esta noche', 'heute Nacht sichtbar'],
  'dirs': ['С,СВ,В,ЮВ,Ю,ЮЗ,З,СЗ', 'N,NE,E,SE,S,SW,W,NW', 'N,NE,E,SE,S,SO,O,NO', 'N,NE,E,SE,S,SO,O,NO', 'N,NO,O,SO,S,SW,W,NW'],
  'earthTitle': ['Земля сейчас', 'Earth now', 'La Terre maintenant', 'La Tierra ahora', 'Die Erde jetzt'],
  'earthSub': ['День, ночь и МКС на глобусе', 'Day, night and the station on a globe', 'Jour, nuit et ISS sur un globe', 'Día, noche y la EEI en un globo', 'Tag, Nacht und ISS auf dem Globus'],
  'earthLights': ['Огни', 'Lights', 'Lumières', 'Luces', 'Lichter'],
  'earthClouds': ['Облака', 'Clouds', 'Nuages', 'Nubes', 'Wolken'],
  'earthFires': ['Пожары', 'Fires', 'Feux', 'Incendios', 'Brände'],
  'earthStarlink': ['Starlink', 'Starlink', 'Starlink', 'Starlink', 'Starlink'],
  'earthRockets': ['Пуски SpaceX', 'SpaceX launches', 'Tirs SpaceX', 'Lanzamientos SpaceX', 'SpaceX-Starts'],
  'padWhen': ['{d}, {t}', '{d}, {t}', '{d}, {t}', '{d}, {t}', '{d}, {t}'],
  'padSoon': ['примерно {d}', 'around {d}', 'vers le {d}', 'hacia el {d}', 'etwa {d}'],
  'satTag': ['{n}, высота {h} км', '{n}, {h} km up', '{n}, à {h} km', '{n}, a {h} km', '{n}, {h} km hoch'],
  'roadLeft': ['Ещё {d}', '{d} left', 'Encore {d}', 'Quedan {d}', 'Noch {d}'],
  'roadLong': ['длина {d}', '{d} long', 'sur {d}', 'de {d}', '{d} lang'],
  'roadLost': ['+{m} мин', '+{m} min', '+{m} min', '+{m} min', '+{m} Min.'],
  'dayShort': ['д', 'd', 'j', 'd', 'T.'],
  'overTitle': ['Что увижу в небе', 'What I can see', 'Ce que je verrai', 'Qué podré ver', 'Was ich sehen kann'],
  'spotGps': ['Где я', 'My place', 'Ma position', 'Mi posición', 'Mein Ort'],
  'spotLast': [
    'Последнее место',
    'Last place',
    'Dernière position',
    'Última posición',
    'Letzter Ort'
  ],
  'spotMap': [
    'Центр карты',
    'Map centre',
    'Centre de la carte',
    'Centro del mapa',
    'Kartenmitte'
  ],
  'byGps': ['по GPS', 'by GPS', 'par GPS', 'por GPS', 'per GPS'],
  'byLast': [
    'GPS пока нет, взято последнее место',
    'no GPS yet, last known place',
    'pas encore de GPS, dernière position',
    'aún sin GPS, última posición',
    'noch kein GPS, letzter Ort'
  ],
  'byHome': [
    'по отметке «Дом»',
    'by your Home pin',
    'selon votre Maison',
    'según tu Casa',
    'nach deinem Zuhause'
  ],
  'byMap': [
    'по центру карты',
    'by the map centre',
    'selon le centre de la carte',
    'según el centro del mapa',
    'nach der Kartenmitte'
  ],
  'overOpen': ['Что я увижу в небе', 'What I can see in the sky', 'Ce que je verrai dans le ciel', 'Qué veré en el cielo', 'Was ich am Himmel sehe'],
  'overSub': ['Только то, что видно глазом', 'Only what the eye can see', 'Seulement à l’œil nu', 'Solo a simple vista', 'Nur mit bloßem Auge'],
  'overIss': ['МКС', 'Space station', 'Station spatiale', 'Estación espacial', 'Raumstation ISS'],
  'overCss': ['Китайская станция', 'Chinese station', 'Station chinoise', 'Estación china', 'Chinesische Station'],
  'overTrain': ['Цепочка Starlink', 'Starlink train', 'Train de Starlink', 'Tren de Starlink', 'Starlink-Kette'],
  'overIn': ['через {t}', 'in {t}', 'dans {t}', 'en {t}', 'in {t}'],
  'overLive': ['Летит прямо сейчас!', 'Flying right now!', 'Elle passe maintenant !', '¡Pasa ahora mismo!', 'Fliegt gerade jetzt!'],
  'overToday': ['Сегодня', 'Today', 'Aujourd’hui', 'Hoy', 'Heute'],
  'overTomorrow': ['Завтра', 'Tomorrow', 'Demain', 'Mañana', 'Morgen'],
  'overLook': ['Смотри на {a}. Полетит на {b}.', 'Look {a}. It flies {b}.', 'Regardez vers {a}. Direction : {b}.', 'Mira hacia {a}. Irá hacia {b}.', 'Schau nach {a}. Flug nach {b}.'],
  'overSame': ['Смотри на {a}.', 'Look {a}.', 'Regardez vers {a}.', 'Mira hacia {a}.', 'Schau nach {a}.'],
  'overLow': ['Низко, над крышами', 'Low, above the roofs', 'Bas, au-dessus des toits', 'Bajo, sobre los tejados', 'Tief, über den Dächern'],
  'overMid': ['На середине неба', 'Halfway up the sky', 'À mi-hauteur', 'A media altura', 'Auf halber Höhe'],
  'overHigh': ['Почти над головой', 'Almost straight up', 'Presque au zénith', 'Casi encima de ti', 'Fast senkrecht oben'],
  'overLasts': ['видно {m} мин', 'visible for {m} min', 'visible {m} min', 'visible {m} min', '{m} Min. sichtbar'],
  'overLike': ['Выглядит как яркая звезда, которая ровно плывёт и не мигает.', 'It looks like a bright star that glides steadily and does not blink.', 'Comme une étoile brillante qui glisse sans clignoter.', 'Parece una estrella brillante que avanza sin parpadear.', 'Wie ein heller Stern, der ruhig zieht und nicht blinkt.'],
  'overLikeTrain': ['Выглядит как ряд огоньков, которые летят друг за другом.', 'It looks like a row of lights following each other.', 'Une rangée de lumières qui se suivent.', 'Una fila de luces, una tras otra.', 'Eine Reihe von Lichtern hintereinander.'],
  'overClear': ['Небо ясное, увидишь', 'Clear sky, you will see it', 'Ciel dégagé, visible', 'Cielo despejado, se verá', 'Klarer Himmel, gut zu sehen'],
  'overPart': ['Местами облака, может повезти', 'Some clouds, with luck', 'Quelques nuages, avec de la chance', 'Algunas nubes, con suerte', 'Einige Wolken, mit Glück'],
  'overShut': ['Скорее всего закроют облака', 'Clouds will probably hide it', 'Probablement caché par les nuages', 'Probablemente lo tapen las nubes', 'Wohl von Wolken verdeckt'],
  'overThere': ['Стрелка показывает, куда повернуться', 'The arrow shows where to turn', 'La flèche indique où se tourner', 'La flecha indica hacia dónde girar', 'Der Pfeil zeigt, wohin du dich drehst'],
  'overMore': ['Потом', 'Later', 'Ensuite', 'Después', 'Danach'],
  'overNone': ['В ближайшие пять дней отсюда ничего яркого не видно. Загляни позже.', 'Nothing bright can be seen from here in the next five days. Look again later.', 'Rien de brillant visible d’ici dans les cinq jours. Revenez plus tard.', 'Nada brillante visible desde aquí en cinco días. Vuelve más tarde.', 'In den nächsten fünf Tagen ist von hier nichts Helles zu sehen. Schau später wieder.'],
  'overRocket': ['Ракеты SpaceX взлетают в США, отсюда их взлёт не увидеть. Их даты есть на глобусе.', 'SpaceX rockets lift off in the USA, far below the horizon in Europe. Their dates are on the globe.', 'Les fusées SpaceX décollent aux États-Unis, invisibles depuis l’Europe. Leurs dates sont sur le globe.', 'Los cohetes de SpaceX despegan en EE. UU. y no se ven desde Europa. Sus fechas están en el globo.', 'SpaceX-Raketen starten in den USA und sind von Europa nicht zu sehen. Die Termine stehen auf dem Globus.'],
  'dirsTo': ['север,северо-восток,восток,юго-восток,юг,юго-запад,запад,северо-запад', 'north,north-east,east,south-east,south,south-west,west,north-west', 'le nord,le nord-est,l’est,le sud-est,le sud,le sud-ouest,l’ouest,le nord-ouest', 'el norte,el noreste,el este,el sureste,el sur,el suroeste,el oeste,el noroeste', 'Norden,Nordosten,Osten,Südosten,Süden,Südwesten,Westen,Nordwesten'],
  'satDate': ['Орбиты на {d}', 'Orbits of {d}', 'Orbites du {d}', 'Órbitas del {d}', 'Bahnen vom {d}'],
  'issName': ['МКС', 'ISS', 'ISS', 'EEI', 'ISS'],
  'cssName': ['Тяньгун', 'Tiangong', 'Tiangong', 'Tiangong', 'Tiangong'],
  'craftTag': [
    '{n}, {v} км/ч',
    '{n}, {v} km/h',
    '{n}, {v} km/h',
    '{n}, {v} km/h',
    '{n}, {v} km/h'
  ],
  'craftUp': [
    '{t}, высота {h} км',
    '{t}, {h} km up',
    '{t}, à {h} km',
    '{t}, a {h} km',
    '{t}, {h} km hoch'
  ],
  'plusMin': ['+{m} мин', '+{m} min', '+{m} min', '+{m} min', '+{m} Min.'],
  'earthNoData': [
    'Нет данных, попробуй позже',
    'No data, try again later',
    'Pas de données, réessayez plus tard',
    'Sin datos, inténtalo más tarde',
    'Keine Daten, später noch einmal'
  ],
  'earthLive': [
    'Сейчас {t}',
    'Now {t}',
    'Maintenant {t}',
    'Ahora {t}',
    'Jetzt {t}'
  ],
  'earthAt': [
    'Сегодня в {t}',
    'Today at {t}',
    "Aujourd'hui à {t}",
    'Hoy a las {t}',
    'Heute um {t}'
  ],
  'earthNow': ['Сейчас', 'Now', 'Maintenant', 'Ahora', 'Jetzt'],
  'earthDate': ['Снимок за {d}', 'Picture of {d}', 'Image du {d}', 'Imagen del {d}', 'Aufnahme vom {d}'],
  'moonOff': ['не мешает', 'not in the way', 'ne gêne pas', 'no molesta', 'stört nicht'],
  'moonAt': ['с {t}', 'from {t}', 'dès {t}', 'desde {t}', 'ab {t}'],
  'sunSoon': ['Солнце в глаза через {t}', 'Sun in your eyes in {t}', 'Soleil de face dans {t}', 'Sol de frente en {t}', 'Tiefe Sonne in {t}'],
  'sunNow': ['Солнце в глаза', 'Sun in your eyes', 'Soleil de face', 'Sol de frente', 'Tiefe Sonne'],
  'sunLen': ['{d}, до {t}. Опусти козырёк', '{d}, until {t}. Lower the visor', '{d}, jusqu’à {t}. Baissez le pare-soleil', '{d}, hasta {t}. Baja el parasol', '{d}, bis {t}. Blende runter'],
  'sunSay': ['Скоро солнце будет светить в глаза', 'Low sun ahead', 'Attention, soleil de face', 'Atención, sol de frente', 'Achtung, tiefstehende Sonne'],
  'sunWarn': ['Предупреждать о солнце в глаза', 'Warn of low sun', 'Alerte soleil de face', 'Avisar del sol de frente', 'Vor tiefer Sonne warnen'],
  'sunWarnSub': ['Когда низкое солнце слепит на маршруте', 'When a low sun dazzles on the route', 'Quand le soleil bas éblouit sur la route', 'Cuando el sol bajo deslumbra en la ruta', 'Wenn tiefe Sonne auf der Route blendet'],
  'mapKind': ['Тип карты', 'Map type', 'Type de carte', 'Tipo de mapa', 'Kartentyp'],
  'mapDay': ['Светлая', 'Light', 'Claire', 'Clara', 'Hell'],
  'mapNight': ['Тёмная', 'Dark', 'Sombre', 'Oscura', 'Dunkel'],
  'mapOn': ['На карте', 'On the map', 'Sur la carte', 'En el mapa', 'Auf der Karte'],
  'mapAbove': ['Небо и Земля', 'Sky and Earth', 'Ciel et Terre', 'Cielo y Tierra', 'Himmel und Erde'],
  'traffic': ['Пробки', 'Traffic', 'Trafic', 'Tráfico', 'Verkehr'],
  'shortLines': ['Транспорт', 'Transit', 'Transports', 'Transporte', 'Nahverkehr'],
  'shortAir': ['Воздух', 'Air', 'Air', 'Aire', 'Luft'],
  'shortStreet': ['Панорамы', 'Street view', 'Panoramas', 'Panoramas', 'Panoramen'],
  'trafficWhere': ['Живые данные дорожных служб: трассы Франции, Бордо, Нант, Ренн, Страсбург и автобаны Германии.', 'Live data of road authorities: state roads of France, Bordeaux, Nantes, Rennes, Strasbourg and German motorways.', 'Données en direct : routes nationales, Bordeaux, Nantes, Rennes, Strasbourg et autoroutes allemandes.', 'Datos en directo: carreteras estatales de Francia, Burdeos, Nantes, Rennes, Estrasburgo y autopistas alemanas.', 'Live-Daten der Behörden: Nationalstraßen in Frankreich, Bordeaux, Nantes, Rennes, Straßburg und deutsche Autobahnen.'],
  'ev_accident': ['Авария', 'Accident', 'Accident', 'Accidente', 'Unfall'],
  'ev_jam': ['Затор', 'Congestion', 'Bouchon', 'Atasco', 'Stau'],
  'ev_closed': ['Дорога закрыта', 'Road closed', 'Route fermée', 'Carretera cortada', 'Straße gesperrt'],
  'ev_hazard': ['Опасность на дороге', 'Hazard on the road', 'Danger sur la route', 'Peligro en la vía', 'Gefahr auf der Straße'],
  'ev_works': ['Дорожные работы', 'Roadworks', 'Travaux', 'Obras', 'Bauarbeiten'],
  'evUntil': ['До {t}', 'Until {t}', 'Jusqu’au {t}', 'Hasta {t}', 'Bis {t}'],
  'evSource': ['Сообщение дорожной службы', 'Reported by the road authority', 'Signalé par le gestionnaire de la route', 'Aviso del servicio de carreteras', 'Meldung der Straßenbehörde'],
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
