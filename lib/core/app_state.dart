/// App state: persisted settings + live navigation state (ChangeNotifier).
library;

import '../map/map_glass.dart';
import '../places/traffic.dart';
import '../route/detour.dart';
import '../route/sun_glare.dart';
import '../places/opening_hours.dart';
import '../places/street_photos.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../route/route_service.dart' show Lane, RouteKind;
import 'journal.dart';
import 'trip_log.dart';
import '../route/speed_cameras.dart';
import '../route/transit_model.dart';
import '../voice/piper_tts.dart';
import '../route/transit_session.dart' show RidePhase;
import 'lux_theme.dart';
import 'place_icons.dart';
import 'package:vmap/vmap.dart' show BuildingRise;

import 'car_spot.dart';
import 'geo_math.dart';
import 'dlog.dart';
import 'strings.dart';

/// The ONE version the UI shows. It used to be a literal in the About block,
/// where it froze at 5.6.0 while pubspec had long moved on. Keep it in step
/// with `version:` in pubspec.yaml.
const String kAppVersion = '7.1.35';

/// Transport profile for routing. v5.7 adds [transit] — public transport
/// (bus / metro / RER / tram) via the keyless Transitous router.
enum TravelMode { car, bike, foot, transit }

extension TravelModeX on TravelMode {
  String get osrmProfile => switch (this) {
    TravelMode.car => 'car',
    TravelMode.bike => 'bike',
    TravelMode.foot => 'foot',
    // OSRM is never asked for transit — the guard lives in the caller.
    TravelMode.transit => 'foot',
  };

  String get key => name;
}

/// v5.5: what the user optimises for when several route variants exist.
enum RoutePref { fast, short }

enum PuckPref { auto, arrow, car, dot }

enum BuildingsMode { flat, threeD, off }

/// The RESOLVED marker kind actually drawn on the map.
enum PuckKind { arrow, car, bike, person, dot }

PuckKind resolvePuck(PuckPref pref, TravelMode mode) => switch (pref) {
  PuckPref.arrow => PuckKind.arrow,
  PuckPref.car => PuckKind.car,
  PuckPref.dot => PuckKind.dot,
  PuckPref.auto => switch (mode) {
    TravelMode.car => PuckKind.arrow,
    TravelMode.bike => PuckKind.bike,
    TravelMode.foot => PuckKind.person,
    // Transit rides start and end with a walk — the walker reads best.
    TravelMode.transit => PuckKind.person,
  },
};

/// The basemaps: light and dark cartography, satellite imagery, and a plain
/// white and night-blue pair.
enum MapStyle {
  light,
  dark,
  satellite,
  white,
  black,
  amber;

  bool get isDark => this != light && this != white;
  bool get plain => this == white || this == black;
}

/// Old persisted indices (≤6.9) of the dark themes, migrated to [MapStyle.dark].
const Set<int> _legacyDarkIdx = {2, 6, 7, 8, 9, 10, 18};
const int _legacySatelliteIdx = 4;

class LuxCam {
  const LuxCam({
    required this.lat,
    required this.lon,
    required this.zoom,
    this.bearing = 0,
    this.tilt = 0,
  });

  final double lat, lon, zoom, bearing, tilt;

  Map<String, Object> toJson() => {
    'lat': lat,
    'lon': lon,
    'zoom': zoom,
    'bearing': bearing,
    'tilt': tilt,
  };

  factory LuxCam.fromJson(Map<String, dynamic> j) => LuxCam(
    lat: (j['lat'] as num).toDouble(),
    lon: (j['lon'] as num).toDouble(),
    zoom: (j['zoom'] as num?)?.toDouble() ?? 14,
    bearing: (j['bearing'] as num?)?.toDouble() ?? 0,
    tilt: (j['tilt'] as num?)?.toDouble() ?? 0,
  );
}

const List<Color> kFavPinColors = [
  Color(0xFFF2A93B), // amber (classic favorite)
  Color(0xFF22A35F), // green
  Color(0xFFE2452F), // red
  Color(0xFF3D8BFF), // blue
  Color(0xFF7C5CE0), // violet
  Color(0xFFE36BA0), // rose
];

/// A saved / selected place.
class LuxPlace {
  const LuxPlace({
    required this.name,
    required this.lat,
    required this.lon,
    this.subtitle = '',
    this.kind = 'place',
    this.colorIdx = 0,
    this.icon = kDefaultPlaceIcon,
    this.distanceKm,
    this.category,
    this.lists = const [],
  });

  /// Ids of the [PlaceList]s a saved place is in.
  final List<String> lists;

  /// OSM class of a geocoded place (pharmacy, theatre, street…).
  final String? category;

  /// The class of the place; one tapped on the map has it for a subtitle.
  String? get cls => category ?? (kind == 'poi' ? subtitle : null);

  final String name;
  final String subtitle;
  final double lat, lon;
  final String kind; // place | home | work | favorite | poi

  /// v5.8: pin color index for favorites (kFavPinColors).
  final int colorIdx;

  /// Key of [kPlaceIcons], saved places only.
  final String icon;

  /// v6.7: straight-line distance to the search anchor, set only by
  /// geocoding. Transient — saving a place must not freeze a distance.
  final double? distanceKm;

  Map<String, Object> toJson() => {
    'name': name,
    'subtitle': subtitle,
    'lat': lat,
    'lon': lon,
    'kind': kind,
    if (colorIdx != 0) 'color': colorIdx,
    if (icon != kDefaultPlaceIcon) 'icon': icon,
    if (category != null) 'cat': category!,
    if (lists.isNotEmpty) 'lists': lists,
  };

  factory LuxPlace.fromJson(Map<String, dynamic> j) => LuxPlace(
    name: (j['name'] ?? '') as String,
    subtitle: (j['subtitle'] ?? '') as String,
    lat: (j['lat'] as num).toDouble(),
    lon: (j['lon'] as num).toDouble(),
    kind: (j['kind'] ?? 'place') as String,
    colorIdx: (j['color'] as num?)?.toInt() ?? 0,
    icon: (j['icon'] ?? kDefaultPlaceIcon) as String,
    category: j['cat'] as String?,
    lists: [
      for (final l in (j['lists'] is List ? j['lists'] as List : const []))
        if (l is String) l,
    ],
  );

  LuxPlace copyWith({
    String? name,
    String? subtitle,
    String? kind,
    int? colorIdx,
    List<String>? lists,
  }) => LuxPlace(
    name: name ?? this.name,
    subtitle: subtitle ?? this.subtitle,
    lat: lat,
    lon: lon,
    kind: kind ?? this.kind,
    colorIdx: colorIdx ?? this.colorIdx,
    icon: icon,
    category: category,
    lists: lists ?? this.lists,
  );
}

/// A named set of saved places.
class PlaceList {
  const PlaceList({
    required this.id,
    this.name = '',
    this.icon = kDefaultPlaceIcon,
    this.colorIdx = 0,
  });

  final String id;

  /// Empty for the ready-made lists, they are named in the app's language.
  final String name;
  final String icon;
  final int colorIdx;

  static const ready = [
    PlaceList(id: 'want', icon: 'travel', colorIdx: 3),
    PlaceList(id: 'food', icon: 'food', colorIdx: 2),
  ];

  Map<String, Object> toJson() =>
      {'id': id, 'name': name, 'icon': icon, 'color': colorIdx};

  static PlaceList? read(Object? j) => j is Map && j['id'] is String
      ? PlaceList(
          id: j['id'] as String,
          name: (j['name'] ?? '') as String,
          icon: (j['icon'] ?? kDefaultPlaceIcon) as String,
          colorIdx: (j['color'] as num?)?.toInt() ?? 0,
        )
      : null;
}

/// A trip that was started once and can be repeated.
class PastTrip {
  const PastTrip({
    required this.to,
    required this.mode,
    required this.at,
    this.from,
    this.stops = const [],
  });

  /// Null when it began at the device.
  final LuxPlace? from;
  final LuxPlace to;
  final List<LuxPlace> stops;
  final TravelMode mode;
  final DateTime at;

  List<LuxPlace> get points => [?from, ...stops, to];

  bool sameWay(PastTrip o) {
    bool near(LuxPlace a, LuxPlace b) =>
        (a.lat - b.lat).abs() < 3e-4 && (a.lon - b.lon).abs() < 5e-4;
    final a = points, b = o.points;
    return mode == o.mode &&
        (from == null) == (o.from == null) &&
        a.length == b.length &&
        [for (var i = 0; i < a.length; i++) near(a[i], b[i])].every((v) => v);
  }

  PastTrip renamed(LuxPlace Function(LuxPlace) f) => PastTrip(
        from: from == null ? null : f(from!),
        to: f(to),
        stops: [for (final s in stops) f(s)],
        mode: mode,
        at: at,
      );

  Map<String, Object> toJson() => {
        if (from != null) 'from': from!.toJson(),
        'to': to.toJson(),
        'stops': [for (final s in stops) s.toJson()],
        'mode': mode.name,
        't': at.millisecondsSinceEpoch,
      };

  factory PastTrip.fromJson(Map<String, dynamic> j) {
    LuxPlace one(Object? v) => LuxPlace.fromJson(v as Map<String, dynamic>);
    return PastTrip(
      from: j['from'] == null ? null : one(j['from']),
      to: one(j['to']),
      stops: [for (final s in (j['stops'] ?? const []) as List) one(s)],
      mode: TravelMode.values.byName(j['mode'] as String),
      at: DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt()),
    );
  }
}

/// Kind of the entry that stands for wherever the device is.
const String kDevicePlace = 'device';

LuxPlace devicePlace(AppState s) => LuxPlace(
      name: S.of('myLocation'),
      lat: s.lastGps?.lat ?? s.lastCamera?.lat ?? 0,
      lon: s.lastGps?.lon ?? s.lastCamera?.lon ?? 0,
      kind: kDevicePlace,
    );

/// Navigation state machine: idle → routing → preview → navigating → arrived.
enum NavPhase { idle, routing, preview, navigating, rerouting, arrived }

class AppState extends ChangeNotifier {
  AppState() {
    _load();
  }

  late SharedPreferences _prefs;

  /// v5.4: true once persisted settings are in memory. The root widget
  /// gates the UI behind a splash until this flips, so the map is created
  /// with the RESTORED camera — no Paris flash on every start.
  bool loaded = false;

  // ── Settings ──────────────────────────────────────────────────────────
  LuxTheme theme = kLuxThemes.first;
  // v6.2: English is the default first-launch language.
  Locale locale = kEn;
  bool metric = true;
  MapStyle mapStyle = MapStyle.amber;

  BuildingsMode buildingsMode = BuildingsMode.flat;
  bool voiceOn = true;

  /// v6.8: which speaker reads the prompts. `auto` = the downloaded offline
  /// voice when this language has one, else the phone's own TTS; `system` and
  /// `offline` force a speaker. Offline is what makes guidance work on a
  /// device with no Google speech services (microG).
  String voiceEngine = 'auto';

  /// Who speaks in the offline voice of many.
  int speaker = 5;
  TravelMode mode = TravelMode.car;

  RoutePref routePref = RoutePref.fast;
  bool avoidTolls = false;
  bool avoidMotorways = false;
  bool avoidFerries = false;

  PuckPref puckPref = PuckPref.auto;

  /// The marker kind for the CURRENT settings (drives the map layer).
  PuckKind get puckKind => resolvePuck(puckPref, mode);

  // ── v5.8: driving-assist settings ────────────────────────────────────
  /// Haptic feedback on maneuvers / camera alerts.
  bool hapticsOn = true;

  /// Speed camera warnings (OSM data, keyless).
  bool camWarnOn = true;
  bool sunWarnOn = true;

  /// The parked car lies on the map by itself; out of it one is a dot.
  bool carApartOn = false;

  /// Buttons of clear glass over the map; costs some smoothness.
  bool get glassOn => MapGlass.on.value;

  /// A reminder before a space station flies over.
  bool flybyOn = false;

  /// A reminder before a rocket climbs past in view.
  bool rocketsOn = false;

  /// Small icons in parks and dashed footpaths.
  bool smallIcons = true;

  /// Guidance seen low over a town of 3D houses, with the sky at the top.
  bool city3d = false;

  /// Profile: picture path, chosen icon, name; the first screen seen.
  String face = '';
  int avatar = 0;
  String nick = '';
  bool welcomed = true;

  /// The map dims itself after sunset and returns after dawn.
  bool autoNightOn = true;

  bool nightShade = false;

  /// The theme the basemap must draw right now.
  MapStyle get renderedStyle =>
      nightShade || inTunnel && !mapStyle.isDark
          ? (mapStyle.plain ? MapStyle.black : MapStyle.dark)
          : mapStyle;

  /// Driving under ground: everything turns dark until the exit.
  bool inTunnel = false;

  void setTunnel(bool on) {
    if (inTunnel == on) return;
    inTunnel = on;
    notifyListeners();
  }

  bool onlineInfoOn = true;

  // ── Places ────────────────────────────────────────────────────────────
  LuxPlace? home, work;
  final List<LuxPlace> favorites = [];
  final List<PlaceList> lists = [...PlaceList.ready];

  final List<LuxPlace> recents = [];

  /// Adds a destination to the history (deduped by name+coords, max 12).
  Future<void> addRecent(LuxPlace p) async {
    recents.removeWhere(
      (r) => r.name == p.name && (r.lat - p.lat).abs() < 1e-5,
    );
    recents.insert(0, p.copyWith(kind: 'place'));
    if (recents.length > 12) recents.removeRange(12, recents.length);
    await _prefs.setString(
      'lux.recents',
      jsonEncode(recents.map((r) => r.toJson()).toList()),
    );
    notifyListeners();
  }

  /// Opening hours of the destination.
  OpeningHours? destHours;

  void setDestHours(OpeningHours? h) {
    destHours = h;
    notifyListeners();
  }

  /// Trips that were started, the last one first.
  final List<PastTrip> trips = [];

  void addTrip(PastTrip t) {
    trips.removeWhere(t.sameWay);
    trips.insert(0, t);
    if (trips.length > 20) trips.removeRange(20, trips.length);
    _storeTrips();
    notifyListeners();
  }

  void removeTrip(PastTrip t) {
    trips.remove(t);
    _storeTrips();
    notifyListeners();
  }

  void _storeTrips() => _prefs.setString(
      'lux.trips', jsonEncode([for (final t in trips) t.toJson()]));

  Iterable<LuxPlace> get savedPoints => [
        ...recents,
        ...favorites,
        ?destination,
        for (final t in trips) ...t.points,
      ];

  /// Replaces the name of a saved map point everywhere it is kept.
  Future<void> renamePoint(LuxPlace p, String name, String subtitle) async {
    bool same(LuxPlace o) =>
        o.name == p.name && o.lat == p.lat && o.lon == p.lon;
    LuxPlace named(LuxPlace o) =>
        same(o) ? o.copyWith(name: name, subtitle: subtitle) : o;
    final d = destination;
    if (d != null) destination = named(d);
    if (trips.any((t) => t.points.any(same))) {
      trips.setAll(0, [for (final t in trips) t.renamed(named)]);
      _storeTrips();
    }
    if (recents.any(same)) {
      final all = recents.map(named).toList();
      recents.clear();
      for (final r in all) {
        if (!recents.any((o) =>
            o.name == r.name &&
            (o.lat - r.lat).abs() < 3e-4 &&
            (o.lon - r.lon).abs() < 5e-4)) {
          recents.add(r);
        }
      }
      await _prefs.setString('lux.recents',
          jsonEncode(recents.map((r) => r.toJson()).toList()));
    }
    if (favorites.any(same)) {
      final all = favorites.map(named).toList();
      favorites
        ..clear()
        ..addAll(all);
      await _prefs.setString('lux.favs',
          jsonEncode(favorites.map((f) => f.toJson()).toList()));
    }
    notifyListeners();
  }

  // ── A copy of the places in a file ────────────────────────────────────
  Future<String> exportPlaces() async => const JsonEncoder.withIndent(' ').convert({
        'journal': await Journal.I.dump(),
        'app': 'navigo',
        'version': 1,
        'home': home?.toJson(),
        'work': work?.toJson(),
        'favorites': [for (final f in favorites) f.toJson()],
        'lists': [for (final l in lists) l.toJson()],
        'recents': [for (final r in recents) r.toJson()],
        'car': car?.toJson(),
        'spot': spot?.copyWith(photo: '').toJson(),
        'settings': {
          for (final k in _prefs.getKeys())
            if (_kept.contains(k)) k: _prefs.get(k),
        },
      });

  /// Settings that go into a copy.
  static const _kept = {
    'lux.theme', 'lux.lang', 'lux.metric', 'lux.mapStyle3', 'lux.preVector3',
    'lux.buildings', 'lux.small', 'lux.city3d', 'lux.avatar', 'lux.nick', 'lux.rise', 'lux.street', 'lux.voice', 'lux.voiceEngine',
    'lux.speaker', 'lux.puck', 'lux.pref', 'lux.noToll', 'lux.noMw',
    'lux.noFerry', 'lux.haptics', 'lux.cams', 'lux.chips', 'lux.sights',
    'lux.lines', 'lux.bits', 'lux.air', 'lux.fire', 'lux.traffic', 'lux.sun',
    'lux.glass', 'lux.autoNight', 'lux.onlineInfo', 'lux.mode', 'lux.fuel',
    'lux.per100', 'lux.journal',
  };

  /// Adds the places of a copy to what is here already and returns how many
  /// it held. Throws a [FormatException] when the file is something else.
  Future<int> importPlaces(String text) async {
    final j = jsonDecode(text);
    if (j is! Map<String, dynamic> || j['app'] != 'navigo') {
      throw const FormatException('not a copy of places');
    }
    LuxPlace? one(Object? v) {
      if (v is! Map<String, dynamic>) return null;
      if (v['lat'] is! num || v['lon'] is! num) return null;
      final p = LuxPlace.fromJson(v);
      return p.lat.abs() > 90 || p.lon.abs() > 180 ? null : p;
    }

    List<LuxPlace> many(Object? v) =>
        [for (final e in (v is List ? v : const [])) ?one(e)];

    final h = one(j['home']), w = one(j['work']);
    final favs = many(j['favorites']), seen = many(j['recents']);
    if (h != null) await _savePlace('lux.home', home = h);
    if (w != null) await _savePlace('lux.work', work = w);
    for (final l in (j['lists'] is List ? j['lists'] as List : const [])) {
      final list = PlaceList.read(l);
      if (list != null && !lists.any((o) => o.id == list.id)) lists.add(list);
    }
    _storeLists();
    favorites.addAll([for (final f in favs) if (!isFavorite(f)) f]);
    await _storeFavorites();
    for (final r in seen) {
      if (recents.length >= 12) break;
      if (!recents.any((o) => _samePlace(o, r))) recents.add(r);
    }
    await _prefs.setString('lux.recents',
        jsonEncode(recents.map((r) => r.toJson()).toList()));
    if (car == null) {
      if (one(j['car']) case final c?) {
        car = c;
        spot = CarSpot.read(j['spot']) ?? CarSpot(at: DateTime.now());
        await _savePlace('lux.car', c);
        await _storeSpot();
      }
    }
    if (j['journal'] case final Map t) {
      try {
        await Journal.I.take(t);
      } catch (e) {
        DLog.w('trips', 'take $e');
      }
    }
    if (j['settings'] case final Map s) {
      for (final MapEntry(:key, :value) in s.entries) {
        if (!_kept.contains(key)) continue;
        final k = '$key';
        final now = _prefs.get(k);
        if (now != null && now.runtimeType != value.runtimeType) continue;
        switch (value) {
          case final bool v:
            await _prefs.setBool(k, v);
          case final int v:
            await _prefs.setInt(k, v);
          case final double v:
            await _prefs.setDouble(k, v);
          case final String v:
            await _prefs.setString(k, v);
        }
      }
      tripLog.clear();
      await _load();
    }
    notifyListeners();
    return favs.length + (h == null ? 0 : 1) + (w == null ? 0 : 1);
  }

  Future<void> clearRecents() async {
    recents.clear();
    trips.clear();
    await _prefs.remove('lux.recents');
    await _prefs.remove('lux.trips');
    notifyListeners();
  }

  // ── v5.4: last known camera / GPS fix (persisted) ────────────────────
  LuxCam? lastCamera;
  LuxCam? lastGps;

  /// The vector theme to return to when satellite is switched off.
  MapStyle _preVector = MapStyle.light;
  MapStyle get lastVectorStyle => _preVector;

  /// v5.4: layers sheet toggles for the two raster basemap types. Turning
  /// one on switches the map style to it; turning it off restores the last
  /// vector theme (themes themselves live in Settings).
  bool streetLayer = false;

  /// Chips of places and round photos of sights.
  bool chipsOn = true, sightsOn = true;

  bool linesOn = true, streetOn = true, airOn = false, fireOn = false, trafficOn = false;

  /// Traffic on the chosen or driven route.
  RouteTraffic traffic = RouteTraffic.none;

  void setTraffic(RouteTraffic v) {
    if (identical(v, traffic)) return;
    traffic = v;
    notifyListeners();
  }

  /// The time a shown route takes in the traffic of now.
  void setLiveTime(List<List<double>> line, double seconds) {
    if (navPhase != NavPhase.preview || !identical(line, routeLine)) return;
    routeSeconds = remainingSeconds = seconds;
    routeAlts = [
      for (final a in routeAlts)
        identical(a.line, line) ? a.lasting(seconds) : a,
    ];
    notifyListeners();
  }

  Future<void> setExtra(
      {bool? chips,
      bool? sights,
      bool? lines,
      bool? air,
      bool? fire,
      bool? traffic,
      bool? street}) async {
    chipsOn = chips ?? chipsOn;
    sightsOn = sights ?? sightsOn;
    streetOn = street ?? streetOn;
    trafficOn = traffic ?? trafficOn;
    linesOn = lines ?? linesOn;
    airOn = air ?? airOn;
    fireOn = fire ?? fireOn;
    notifyListeners();
    await _prefs.setBool('lux.chips', chipsOn);
    await _prefs.setBool('lux.sights', sightsOn);
    await _prefs.setBool('lux.lines', linesOn);
    await _prefs.setBool('lux.bits', streetOn);
    await _prefs.setBool('lux.air', airOn);
    await _prefs.setBool('lux.fire', fireOn);
    await _prefs.setBool('lux.traffic', trafficOn);
  }

  void toggleStreetLayer() {
    streetLayer = !streetLayer;
    notifyListeners();
  }

  Future<void> toggleBasemap(MapStyle type) async {
    if (mapStyle == type) {
      await setMapStyle(_preVector);
    } else {
      if (type != MapStyle.satellite) _preVector = type;
      await setMapStyle(type);
    }
    // Remember the vector theme across restarts (see the v5.6 fix above).
    await _prefs.setString('lux.preVector3', _preVector.name);
  }

  // ── Selection / routing ───────────────────────────────────────────────
  LuxPlace? destination;

  /// v5.3: explicit route START (from the planner). null → start from the
  /// device location. A non-null origin that is NOT the device location
  /// allows previewing the route but not turn-by-turn guidance.
  LuxPlace? routeOrigin;

  List<LuxPlace> routeStops = const [];
  NavPhase navPhase = NavPhase.idle;
  String? routeError;
  double routeMeters = 0;
  double routeSeconds = 0;
  List<List<double>> routeLine = [];
  List<List<double>> traveledLine = [];
  String? arrivalTitle;
  double remainingMeters = 0;
  double remainingSeconds = 0;

  /// What the driver's screen shows right now.
  NavView navView = const NavView();

  // ── v5.5: route variants + road incidents ──────────────────────────────
  /// Alternative routes returned by the router (fastest / shorter, with and
  /// without tolls…). [showPreview] fills it; [selectAlt] switches.
  List<RouteAlt> routeAlts = const [];
  int selectedAlt = 0;

  /// Roadworks / closures found along the route (OpenStreetMap, best
  /// effort). 0 → nothing found; -1 → the lookup is still running.
  int incidentsCount = 0;

  /// The itineraries the Transitous router returned (list of departure
  /// options). Filled by the transit flow; cleared in [resetRoute].
  List<TransitItinerary> transitOptions = const [];

  /// The itinerary DRAWN on the map and (during follow) being ridden.
  TransitItinerary? transitPlan;

  TransitWhen transitWhen = const TransitWhen();
  TransitSort transitSort = TransitSort.fast;

  /// The running ride, null outside of it.
  RideView? ride;

  // ── v5.8: driving-assist live state ───────────────────────────────────
  /// When the guidance started (elapsed time in the HUD + arrival card).
  DateTime? navStartedAt;

  /// Arrival-card stats (frozen by [arrive]).
  double tripMeters = 0;
  double tripSeconds = 0;

  /// Live speed of the last GPS fix, km/h (HUD speedometer).
  double speedKmh = 0;

  // ── v5.9: navigation HUD compact top strip + sheet ────────────────────
  double? deviceHeading;

  /// Limit of the road under the car, null when unknown.
  int? speedLimitKmh;

  /// Active camera warning (null → none).
  CamAlert? camAlert;

  /// Low sun ahead: the stretch worth a warning now and all known ones.
  Glare? sunAlert;

  /// The next trouble on the route.
  RoadAhead? roadAhead;

  /// A faster way that waits for an answer.
  Detour? detour;
  List<Glare> glares = const [];

  /// True when the transport profile is active.
  /// What the chosen car route was picked for; reroutes keep to it.
  RouteKind tripKind = RouteKind.fast;

  bool get isTransit => mode == TravelMode.transit;

  /// True when the current road limit is exceeded (Google-Maps tolerance:
  /// +4 km/h so GPS jitter never turns the badge red at the legal speed).
  bool get isOverspeed {
    final lim = speedLimitKmh;
    if (lim == null) return false;
    return speedKmh > lim + 4;
  }

  void setShowAlternatives(List<RouteAlt> alts, int preferred) {
    routeAlts = alts;
    selectedAlt = preferred.clamp(0, alts.isEmpty ? 0 : alts.length - 1);
    if (alts.isNotEmpty) {
      final a = alts[selectedAlt];
      routeMeters = a.meters;
      routeSeconds = a.seconds;
      routeLine = a.line;
    }
    notifyListeners();
  }

  /// Switches the displayed variant; returns the selected one (or null when
  /// nothing changed).
  RouteAlt? selectAlt(int i) {
    if (i < 0 || i >= routeAlts.length || i == selectedAlt) return null;
    selectedAlt = i;
    final a = routeAlts[i];
    tripKind = a.kind;
    routeMeters = a.meters;
    routeSeconds = a.seconds;
    routeLine = a.line;
    traveledLine = [];
    notifyListeners();
    return a;
  }

  /// v5.5: incidents lookup lifecycle (kept here so the UI never touches
  /// the protected notifyListeners).
  void setIncidentsChecking() {
    incidentsCount = -1;
    notifyListeners();
  }

  void setIncidentsFound(int n) {
    incidentsCount = n;
    notifyListeners();
  }

  /// v5.1: exactly two app looks (light / dark) — no system-follow option.
  LuxTheme get effectiveTheme =>
      inTunnel && !theme.isDark ? luxThemeById('night') : theme;

  // ── Persistence ───────────────────────────────────────────────────────
  Future<void> _load() async {
    _prefs = await SharedPreferences.getInstance();
    final id = _prefs.getString('lux.theme');
    // luxThemeById maps any pre-5.1 palette id (graphite/noir/…) onto the
    // matching LIGHT or DARK app look.
    theme = luxThemeById(id ?? 'night');
    final lang = _prefs.getString('lux.lang');
    if (lang != null) S.current = Locale(lang);
    locale = S.current;
    metric = _prefs.getBool('lux.metric') ?? true;
    MapStyle? byName(String? n) =>
        MapStyle.values.where((v) => v.name == n).firstOrNull;
    MapStyle fromLegacy(int? i) => i == null
        ? MapStyle.amber
        : i == _legacySatelliteIdx
        ? MapStyle.satellite
        : _legacyDarkIdx.contains(i)
        ? MapStyle.dark
        : MapStyle.light;
    mapStyle = byName(_prefs.getString('lux.mapStyle3')) ??
        fromLegacy(_prefs.getInt('lux.mapStyle'));
    _preVector = byName(_prefs.getString('lux.preVector3')) ??
        fromLegacy(_prefs.getInt('lux.preVector'));
    if (_preVector == MapStyle.satellite) _preVector = MapStyle.light;
    // v5.9: buildings mode with legacy migration (the old 3D bool).
    buildingsMode = switch (_prefs.getString('lux.buildings')) {
      'flat' => BuildingsMode.flat,
      'threeD' => BuildingsMode.threeD,
      'off' => BuildingsMode.off,
      // ≤5.8 stored only the extrusion toggle; keep the user's choice.
      _ =>
        (_prefs.getBool('lux.3d') ?? false)
            ? BuildingsMode.threeD
            : BuildingsMode.flat,
    };
    streetSource = _prefs.getString('lux.street') ?? 'both';
    StreetPhotos.configure(streetSource);
    voiceOn = _prefs.getBool('lux.voice') ?? true;
    voiceEngine = switch (_prefs.getString('lux.voiceEngine')) {
      'system' => 'system',
      'offline' => 'offline',
      _ => 'auto',
    };
    PiperTts.I.speaker = speaker = (_prefs.getInt('lux.speaker') ?? 5).clamp(0, 9);
    puckPref = switch (_prefs.getString('lux.puck')) {
      'arrow' => PuckPref.arrow,
      'car' => PuckPref.car,
      'dot' => PuckPref.dot,
      _ => PuckPref.auto,
    };
    routePref = (_prefs.getString('lux.pref') == 'short')
        ? RoutePref.short
        : RoutePref.fast;
    avoidTolls = _prefs.getBool('lux.noToll') ?? false;
    avoidMotorways = _prefs.getBool('lux.noMw') ?? false;
    avoidFerries = _prefs.getBool('lux.noFerry') ?? false;
    hapticsOn = _prefs.getBool('lux.haptics') ?? true;
    camWarnOn = _prefs.getBool('lux.cams') ?? true;
    carApartOn = _prefs.getBool('lux.carApart') ?? false;
    chipsOn = _prefs.getBool('lux.chips') ?? true;
    sightsOn = _prefs.getBool('lux.sights') ?? true;
    linesOn = _prefs.getBool('lux.lines') ?? true;
    streetOn = _prefs.getBool('lux.bits') ?? true;
    airOn = _prefs.getBool('lux.air') ?? false;
    fireOn = _prefs.getBool('lux.fire') ?? false;
    trafficOn = _prefs.getBool('lux.traffic') ?? false;
    sunWarnOn = _prefs.getBool('lux.sun') ?? true;
    flybyOn = _prefs.getBool('lux.flyby') ?? false;
    rocketsOn = _prefs.getBool('lux.rockets') ?? flybyOn;
    smallIcons = _prefs.getBool('lux.small') ?? true;
    city3d = _prefs.getBool('lux.city3d') ?? false;
    face = _prefs.getString('lux.face') ?? '';
    avatar = _prefs.getInt('lux.avatar') ?? 0;
    nick = _prefs.getString('lux.nick') ?? '';
    welcomed = _prefs.getBool('lux.welcomed') ?? false;
    MapGlass.on.value = _prefs.getBool('lux.glass') ?? false;
    BuildingRise.on = _prefs.getBool('lux.rise') ?? true;
    autoNightOn = _prefs.getBool('lux.autoNight') ?? true;
    onlineInfoOn = _prefs.getBool('lux.onlineInfo') ?? true;
    mode = TravelMode.values.asNameMap()[_prefs.getString('lux.mode')] ?? mode;
    home = _place('lux.home');
    work = _place('lux.work');
    car = _place('lux.car');
    try {
      spot = CarSpot.read(jsonDecode(_prefs.getString('lux.spot') ?? 'null'));
    } catch (_) {}
    if (car != null) spot ??= CarSpot(at: DateTime.now());
    fuel = _prefs.getString('lux.fuel') ?? fuel;
    favorites
      ..clear()
      ..addAll(
        (jsonDecode(_prefs.getString('lux.favs') ?? '[]') as List)
            .whereType<Map<String, dynamic>>()
            .map(LuxPlace.fromJson),
      );
    recents
      ..clear()
      ..addAll(
        (jsonDecode(_prefs.getString('lux.recents') ?? '[]') as List)
            .whereType<Map<String, dynamic>>()
            .map(LuxPlace.fromJson),
      );
    if (_prefs.getString('lux.lists') case final raw?) {
      try {
        final all = [
          for (final l in jsonDecode(raw) as List) ?PlaceList.read(l),
        ];
        lists
          ..clear()
          ..addAll(all);
      } catch (_) {}
    }
    trips.clear();
    try {
      trips.addAll(
        (jsonDecode(_prefs.getString('lux.trips') ?? '[]') as List)
            .whereType<Map<String, dynamic>>()
            .map(PastTrip.fromJson),
      );
    } catch (_) {}
    per100 = _prefs.getDouble('lux.per100') ?? per100;
    remindKey = _prefs.getString('lux.remind') ?? '';
    try {
      tripLog.addAll(
        (jsonDecode(_prefs.getString('lux.log') ?? '[]') as List)
            .whereType<Map<String, dynamic>>()
            .map(TripRec.fromJson),
      );
    } catch (_) {}
    lastCamera = _cam('lux.cam');
    try {
      final raw = _prefs.getString('lux.trip');
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        final age = DateTime.now().millisecondsSinceEpoch - (j['t'] as num);
        if (age < const Duration(hours: 4).inMilliseconds) pendingTrip = j;
      }
    } catch (_) {}
    lastGps = _cam(
      'lux.gps2',
    ); // v6.4: fresh key — the old one may hold the poisoned stale-cache fix
    unawaited(Journal.I.load(
        old: tripLog, recordOn: _prefs.getBool('lux.journal') ?? true));
    loaded = true;
    notifyListeners();
  }

  LuxCam? _cam(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return null;
    try {
      return LuxCam.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCamera(LuxCam c) async {
    lastCamera = c;
    await _prefs.setString('lux.cam', jsonEncode(c.toJson()));
  }

  /// v5.4: remember the last real GPS fix as a secondary restore point (a
  /// saved camera is always preferred, but the fix helps a fresh install).
  Future<void> saveGpsFix(double lat, double lon, {double zoom = 14.5}) async {
    lastGps = LuxCam(lat: lat, lon: lon, zoom: zoom);
    await _prefs.setString('lux.gps2', jsonEncode(lastGps!.toJson()));
  }

  LuxPlace? _place(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return null;
    try {
      return LuxPlace.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> _savePlace(String key, LuxPlace? p) async {
    if (p == null) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, jsonEncode(p.toJson()));
    }
  }

  // ── Mutators ──────────────────────────────────────────────────────────
  Future<void> setTheme(LuxTheme t) async {
    theme = t;
    await _prefs.setString('lux.theme', t.id);
    notifyListeners();
  }

  Future<void> setLocale(Locale l) async {
    locale = l;
    S.current = l;
    await _prefs.setString('lux.lang', l.languageCode);
    notifyListeners();
  }

  Future<void> setMetric(bool v) async {
    metric = v;
    await _prefs.setBool('lux.metric', v);
    notifyListeners();
  }

  Future<void> setMapStyle(MapStyle s) async {
    mapStyle = s;
    nightShade = false;
    if (s != MapStyle.satellite) _preVector = s;
    await _prefs.setString('lux.mapStyle3', s.name);
    await _prefs.setString('lux.preVector3', _preVector.name);
    notifyListeners();
  }

  /// v6.7: AUTO-NIGHT's transient dark drawing. Deliberately NOT persisted:
  /// [mapStyle] stays the user's own theme.
  void setNightShade(bool v) {
    if (nightShade == v) return;
    nightShade = v;
    notifyListeners();
  }

  String streetSource = 'both';

  Future<void> setStreetSource(String v) async {
    streetSource = v;
    StreetPhotos.configure(v);
    await _prefs.setString('lux.street', v);
    notifyListeners();
  }

  Future<void> setBuildingsMode(BuildingsMode m) async {
    buildingsMode = m;
    await _prefs.setString('lux.buildings', m.name);
    notifyListeners();
  }

  Future<void> setVoice(bool v) async {
    voiceOn = v;
    await _prefs.setBool('lux.voice', v);
    notifyListeners();
  }

  /// v6.8: system TTS vs. the downloaded offline voice.
  Future<void> setVoiceEngine(String e) async {
    voiceEngine = e;
    await _prefs.setString('lux.voiceEngine', e);
    notifyListeners();
  }

  void touchVoice() => notifyListeners();

  Future<void> setSpeaker(int n) async {
    PiperTts.I.speaker = speaker = n;
    notifyListeners();
    await _prefs.setInt('lux.speaker', n);
  }

  // ── v5.5 route options mutators ────────────────────────────────────────
  Future<void> setRoutePref(RoutePref p) async {
    routePref = p;
    await _prefs.setString('lux.pref', p.name);
    notifyListeners();
  }

  Future<void> setAvoidTolls(bool v) async {
    avoidTolls = v;
    await _prefs.setBool('lux.noToll', v);
    notifyListeners();
  }

  Future<void> setAvoidMotorways(bool v) async {
    avoidMotorways = v;
    await _prefs.setBool('lux.noMw', v);
    notifyListeners();
  }

  Future<void> setAvoidFerries(bool v) async {
    avoidFerries = v;
    await _prefs.setBool('lux.noFerry', v);
    notifyListeners();
  }

  // ── v5.8 driving-assist mutators ───────────────────────────────────────
  Future<void> setHaptics(bool v) async {
    hapticsOn = v;
    await _prefs.setBool('lux.haptics', v);
    notifyListeners();
  }

  bool get riseOn => BuildingRise.on;

  Future<void> setRise(bool v) async {
    BuildingRise.on = v;
    notifyListeners();
    await _prefs.setBool('lux.rise', v);
  }

  Future<void> setGlass(bool v) async {
    MapGlass.on.value = v;
    notifyListeners();
    await _prefs.setBool('lux.glass', v);
  }

  Future<void> setFlyby(bool v) async {
    flybyOn = v;
    notifyListeners();
    await _prefs.setBool('lux.flyby', v);
  }

  Future<void> setJournal(bool v) async {
    await Journal.I.setOn(v);
    await _prefs.setBool('lux.journal', v);
  }

  Future<void> setProfile({String? face, int? avatar, String? nick}) async {
    if (face != null) this.face = face;
    if (avatar != null) this.avatar = avatar;
    if (nick != null) this.nick = nick.trim();
    notifyListeners();
    await _prefs.setString('lux.face', this.face);
    await _prefs.setInt('lux.avatar', this.avatar);
    await _prefs.setString('lux.nick', this.nick);
  }

  Future<void> setWelcomed() async {
    welcomed = true;
    notifyListeners();
    await _prefs.setBool('lux.welcomed', true);
  }

  /// Buildings as drawn now: in 3D under guidance when the town is.
  /// The map tilted by hand into the guidance look, off the guidance.
  bool viewTilted = false;

  void setViewTilted(bool v) {
    if (viewTilted == v) return;
    viewTilted = v;
    notifyListeners();
  }

  BuildingsMode get shownBuildings => city3d &&
          buildingsMode != BuildingsMode.off &&
          (viewTilted ||
              navPhase == NavPhase.navigating ||
              navPhase == NavPhase.rerouting)
      ? BuildingsMode.threeD
      : buildingsMode;

  Future<void> setCity3d(bool v) async {
    city3d = v;
    notifyListeners();
    await _prefs.setBool('lux.city3d', v);
  }

  Future<void> setSmallIcons(bool v) async {
    smallIcons = v;
    notifyListeners();
    await _prefs.setBool('lux.small', v);
  }

  Future<void> setRockets(bool v) async {
    rocketsOn = v;
    notifyListeners();
    await _prefs.setBool('lux.rockets', v);
  }

  Future<void> setSunWarn(bool v) async {
    sunWarnOn = v;
    if (!v) {
      sunAlert = null;
    roadAhead = null;
      glares = const [];
    }
    await _prefs.setBool('lux.sun', v);
    notifyListeners();
  }

  Future<void> setCarApart(bool v) async {
    carApartOn = v;
    await _prefs.setBool('lux.carApart', v);
    notifyListeners();
  }

  Future<void> setCamWarn(bool v) async {
    camWarnOn = v;
    if (!v) camAlert = null;
    await _prefs.setBool('lux.cams', v);
    notifyListeners();
  }

  Future<void> setAutoNight(bool v) async {
    autoNightOn = v;
    await _prefs.setBool('lux.autoNight', v);
    notifyListeners();
  }

  /// v6: master switch for the online place-card enrichment.
  Future<void> setOnlineInfo(bool v) async {
    onlineInfoOn = v;
    await _prefs.setBool('lux.onlineInfo', v);
    notifyListeners();
  }

  Future<void> setMode(TravelMode m) async {
    mode = m;
    notifyListeners();
    await _prefs.setString('lux.mode', m.name);
  }

  // ── v5.6: the moving marker ─────────────────────────────────────────────
  Future<void> setPuckPref(PuckPref p) async {
    puckPref = p;
    await _prefs.setString('lux.puck', p.name);
    notifyListeners();
  }

  Future<void> setHome(LuxPlace? p) async {
    DLog.w('fav', 'setHome ${p?.lat},${p?.lon} "${p?.name}" "${p?.subtitle}"');
    home = p;
    await _savePlace('lux.home', p);
    notifyListeners();
  }

  Future<void> setWork(LuxPlace? p) async {
    DLog.w('fav', 'setWork ${p?.lat},${p?.lon} "${p?.name}" "${p?.subtitle}"');
    work = p;
    await _savePlace('lux.work', p);
    notifyListeners();
  }

  final List<TripRec> tripLog = [];

  /// Litres the own car burns on 100 km.
  double per100 = 6.5;

  Future<void> setPer100(double v) async {
    per100 = v.clamp(2.0, 25.0);
    notifyListeners();
    await _prefs.setDouble('lux.per100', per100);
  }

  void logTrip(double meters, double seconds) {
    if (meters < 300 || seconds < 30 || isTransit) return;
    tripLog.add(TripRec(
        DateTime.now(), meters, seconds, mode, destination?.name ?? ''));
    if (tripLog.length > 1500) tripLog.removeRange(0, tripLog.length - 1500);
    _prefs.setString(
        'lux.log', jsonEncode([for (final t in tripLog) t.toJson()]));
  }

  /// The departure the reminder is set for, see Desk.keyOf.
  String remindKey = '';

  Future<void> setRemind(String key) async {
    remindKey = key;
    notifyListeners();
    await _prefs.setString('lux.remind', key);
  }

  /// Where the car was left.
  LuxPlace? car;

  /// Its floor, number and picture; there whenever [car] is.
  CarSpot? spot;

  Future<void> setCar(LuxPlace? p,
      {DateTime? at, bool rough = false, double? heading}) async {
    final was = car, old = spot;
    if (p == null && was == null) return;
    if (p == null) {
      await _prefs.setString('lux.carWas',
          jsonEncode({'car': was!.toJson(), 'spot': old?.toJson()}));
      spot = null;
    } else {
      final now = at ?? DateTime.now();
      // Marked twice in a row, by hand and by itself: one and the same stop.
      final same = was != null &&
          old != null &&
          now.difference(old.at).inMinutes.abs() < 30 &&
          _metres(was, p) < 200;
      if (same && rough && !old.rough) return;
      spot = same && !old.blank
          ? CarSpot(
              at: old.at,
              floor: old.floor,
              place: old.place,
              note: old.note,
              photo: old.photo,
              rough: rough,
              heading: heading ?? old.heading)
          : CarSpot(at: now, rough: rough, heading: heading);
    }
    car = p;
    await _savePlace('lux.car', p);
    await _storeSpot();
  }

  static double _metres(LuxPlace a, LuxPlace b) =>
      distanceM(a.lat, a.lon, b.lat, b.lon);

  Future<void> setSpot(CarSpot s) async {
    if (car == null) return;
    spot = s;
    await _storeSpot();
  }

  Future<void> _storeSpot() async {
    final s = spot;
    if (s == null) {
      await _prefs.remove('lux.spot');
    } else {
      await _prefs.setString('lux.spot', jsonEncode(s.toJson()));
    }
    notifyListeners();
  }

  /// The mark taken away last, for a slip of the finger.
  bool get carBefore => _prefs.containsKey('lux.carWas');

  Future<void> bringCarBack() async {
    try {
      final j = jsonDecode(_prefs.getString('lux.carWas') ?? '') as Map;
      car = LuxPlace.fromJson((j['car'] as Map).cast());
      spot = CarSpot.read(j['spot']) ?? CarSpot(at: DateTime.now());
      await _savePlace('lux.car', car);
      await _storeSpot();
    } catch (_) {}
  }

  bool isCar(LuxPlace p) => car != null && _samePlace(car!, p);

  /// The fuel this driver buys, a key of kFuels.
  String fuel = 'e10';

  Future<void> setFuel(String key) async {
    fuel = key;
    notifyListeners();
    await _prefs.setString('lux.fuel', key);
  }

  static bool _samePlace(LuxPlace a, LuxPlace b) =>
      (a.lat - b.lat).abs() < 1e-5 && (a.lon - b.lon).abs() < 1e-5;

  LuxPlace? favoriteAt(LuxPlace p) =>
      favorites.where((f) => _samePlace(f, p)).firstOrNull;

  bool isFavorite(LuxPlace p) => favoriteAt(p) != null;

  Future<void> _storeFavorites() async {
    notifyListeners();
    await _prefs.setString(
      'lux.favs',
      jsonEncode(favorites.map((f) => f.toJson()).toList()),
    );
  }

  /// Adds the place or replaces the one saved at the same spot; the history
  /// takes over its name.
  Future<void> saveFavorite(LuxPlace p) async {
    final i = favorites.indexWhere((f) => _samePlace(f, p));
    if (i >= 0) {
      favorites[i] = p;
    } else {
      favorites.insert(0, p);
    }
    await _storeFavorites();
    for (final r in recents.where((r) => _samePlace(r, p)).toList()) {
      await renamePoint(r, p.name, p.subtitle);
    }
  }

  Iterable<LuxPlace> inList(String id) =>
      favorites.where((f) => f.lists.contains(id));

  void _storeLists() => _prefs.setString(
      'lux.lists', jsonEncode([for (final l in lists) l.toJson()]));

  void saveList(PlaceList l) {
    final i = lists.indexWhere((o) => o.id == l.id);
    i < 0 ? lists.add(l) : lists[i] = l;
    _storeLists();
    notifyListeners();
  }

  /// The places stay saved.
  Future<void> dropList(String id) async {
    lists.removeWhere((l) => l.id == id);
    _storeLists();
    for (final (i, f) in favorites.indexed.toList()) {
      if (f.lists.contains(id)) {
        favorites[i] = f.copyWith(
            lists: [for (final l in f.lists) if (l != id) l]);
      }
    }
    await _storeFavorites();
  }

  Future<void> dropFavorite(LuxPlace p) async {
    favorites.removeWhere((f) => _samePlace(f, p));
    await _storeFavorites();
  }

  Future<bool> removeSaved(LuxPlace p) async {
    if (home != null &&
        (home!.lat - p.lat).abs() < 1e-6 &&
        home!.kind == p.kind) {
      await setHome(null);
      return true;
    }
    if (work != null &&
        (work!.lat - p.lat).abs() < 1e-6 &&
        work!.kind == p.kind) {
      await setWork(null);
      return true;
    }
    final i = favorites.indexWhere(
      (f) => (f.lat - p.lat).abs() < 1e-6 && (f.lon - p.lon).abs() < 1e-6,
    );
    if (i >= 0) {
      favorites.removeAt(i);
      await _prefs.setString(
        'lux.favs',
        jsonEncode(favorites.map((f) => f.toJson()).toList()),
      );
      notifyListeners();
      return true;
    }
    return false;
  }

  // ── Navigation state ──────────────────────────────────────────────────
  /// The trip that was active when the process died (restored on boot).
  Map<String, dynamic>? pendingTrip;

  void _saveTrip(bool navigating) {
    final d = destination;
    if (d == null) return;
    // ignore: discarded_futures
    _prefs.setString('lux.trip', jsonEncode({
      'dest': d.toJson(),
      if (routeOrigin != null) 'from': routeOrigin!.toJson(),
      'stops': [for (final s in routeStops) s.toJson()],
      'mode': mode.name,
      'nav': navigating,
      'kind': tripKind.name,
      't': DateTime.now().millisecondsSinceEpoch,
    }));
  }

  void _clearTrip() {
    pendingTrip = null;
    // ignore: discarded_futures
    _prefs.remove('lux.trip');
  }

  void beginRouting({LuxPlace? from, List<LuxPlace> stops = const []}) {
    routeOrigin = from;
    routeStops = stops;
    navPhase = NavPhase.routing;
    routeError = null;
    notifyListeners();
  }

  void showPreview({
    required double meters,
    required double seconds,
    required List<List<double>> line,
    LuxPlace? origin,
    List<RouteAlt> alts = const [],
    int preferredAlt = 0,
  }) {
    navPhase = NavPhase.preview;
    routeMeters = meters;
    routeSeconds = seconds;
    remainingMeters = meters;
    remainingSeconds = seconds;
    routeLine = line;
    traveledLine = [];
    routeOrigin = origin;
    routeError = null;
    routeAlts = alts;
    selectedAlt = preferredAlt.clamp(0, alts.isEmpty ? 0 : alts.length - 1);
    tripKind = alts.isEmpty ? RouteKind.fast : alts[selectedAlt].kind;
    incidentsCount = 0; // re-probed after the line is drawn
    _saveTrip(false);
    notifyListeners();
  }

  void failRouting(String msg) {
    navPhase = NavPhase.idle;
    routeError = msg;
    routeLine = [];
    traveledLine = [];
    notifyListeners();
  }

  void startNavigating() {
    navPhase = NavPhase.navigating;
    _drivenBefore = 0;
    navStartedAt = DateTime.now();
    _saveTrip(true);
    notifyListeners();
  }

  void rerouting() {
    if (navPhase == NavPhase.navigating) navPhase = NavPhase.rerouting;
    notifyListeners();
  }

  void updateProgress(
    double remainM,
    double remainS,
    List<List<double>> traveled,
  ) {
    remainingMeters = remainM;
    remainingSeconds = remainS;
    traveledLine = traveled;
    notifyListeners();
  }

  /// Puts a new line under a running trip.
  void replaceRoute({
    required double meters,
    required double seconds,
    required List<List<double>> line,
    required List<LuxPlace> stops,
    double driven = 0,
  }) {
    _drivenBefore += driven;
    routeMeters = meters;
    routeSeconds = seconds;
    remainingMeters = meters;
    remainingSeconds = seconds;
    routeLine = line;
    traveledLine = [];
    routeStops = stops;
    routeOrigin = null;
    routeAlts = const [];
    selectedAlt = 0;
    incidentsCount = 0;
    navPhase = NavPhase.navigating;
    _saveTrip(true);
    notifyListeners();
  }

  double _drivenBefore = 0;

  /// Driven since the start, over all reroutes.
  double get drivenMeters =>
      _drivenBefore + math.max(0, routeMeters - remainingMeters);

  double get tripProgress {
    final all = drivenMeters + remainingMeters;
    return all <= 0 ? 0 : (drivenMeters / all).clamp(0.0, 1.0);
  }

  /// The reroute attempt is over, guidance goes on.
  void resumeGuidance() {
    if (navPhase == NavPhase.rerouting) navPhase = NavPhase.navigating;
    notifyListeners();
  }

  void arrive() {
    navPhase = NavPhase.arrived;
    _clearTrip();
    // v5.8: premium arrival summary — freeze the trip stats.
    tripMeters = _drivenBefore +
        (routeMeters - remainingMeters).clamp(0, routeMeters);
    tripSeconds = navStartedAt == null
        ? 0
        : DateTime.now().difference(navStartedAt!).inSeconds.toDouble();
    logTrip(tripMeters, tripSeconds);
    notifyListeners();
  }

  void resetRoute() {
    navPhase = NavPhase.idle;
    _clearTrip();
    destination = null;
    destHours = null;
    routeOrigin = null;
    routeStops = const [];
    routeError = null;
    routeLine = [];
    traveledLine = [];
    routeAlts = const [];
    selectedAlt = 0;
    incidentsCount = 0;
    arrivalTitle = null;
    navView = const NavView();
    _drivenBefore = 0;
    transitOptions = const [];
    transitPlan = null;
    transitWhen = const TransitWhen();
    ride = null;
    // v5.8: driving-assist live state lives and dies with the route.
    navStartedAt = null;
    tripMeters = 0;
    tripSeconds = 0;
    speedKmh = 0;
    speedLimitKmh = null;
    camAlert = null;
    sunAlert = null;
    roadAhead = null;
    detour = null;
    glares = const [];
    traffic = RouteTraffic.none;
    notifyListeners();
  }

  void setDestination(LuxPlace? p) {
    if (p?.lat != destination?.lat || p?.lon != destination?.lon) {
      destHours = null;
    }
    destination = p;
    notifyListeners();
  }

  // ── v5.7: transit state machine ────────────────────────────────────
  /// Shows the fetched itineraries and draws the preferred one.
  void showTransitOptions(List<TransitItinerary> list, {int preferred = 0}) {
    list = sortTrips(list, transitSort, transitWhen);
    transitOptions = list;
    transitPlan = list.isEmpty
        ? null
        : list[preferred.clamp(0, list.length - 1)];
    if (transitPlan != null) {
      navPhase = NavPhase.preview;
      routeError = null;
      // Keep routeLine in sync so the map-restore path works for transit too.
      routeLine = [for (final l in transitPlan!.legs) ...l.points];
      routeMeters = transitPlan!.meters;
      routeSeconds = transitPlan!.durationSec.toDouble();
      remainingMeters = routeMeters;
      remainingSeconds = routeSeconds;
    }
    notifyListeners();
  }

  void setTransitWhen(TransitWhen w) {
    transitWhen = w;
    notifyListeners();
  }

  void sortTransit(TransitSort by) {
    transitSort = by;
    transitOptions = sortTrips(transitOptions, by, transitWhen);
    notifyListeners();
  }

  /// Switches the itinerary drawn on the map; returns the selected one.
  TransitItinerary? selectTransitPlan(int i) {
    if (i < 0 ||
        i >= transitOptions.length ||
        transitPlan == transitOptions[i]) {
      return null;
    }
    transitPlan = transitOptions[i];
    routeLine = [for (final l in transitPlan!.legs) ...l.points];
    routeMeters = transitPlan!.meters;
    routeSeconds = transitPlan!.durationSec.toDouble();
    notifyListeners();
    return transitPlan;
  }

  void startTransit(TransitItinerary plan) {
    transitPlan = plan;
    routeLine = [for (final l in plan.legs) ...l.points];
    routeMeters = remainingMeters = plan.meters;
    if (navPhase != NavPhase.navigating) navStartedAt = DateTime.now();
    navPhase = NavPhase.navigating;
    notifyListeners();
  }

  void updateRide(RideView v) {
    ride = v;
    remainingSeconds = math.max(
        0, v.eta.difference(DateTime.now()).inSeconds.toDouble());
    notifyListeners();
  }

  // ── Formatting helpers ────────────────────────────────────────────────
  String formatDistance(double meters) {
    if (metric) {
      if (meters >= 1000) {
        return '${(meters / 1000).toStringAsFixed(meters >= 10000 ? 0 : 1)} ${S.of('km')}';
      }
      return '${meters.round()} ${S.of('m')}';
    }
    final feet = meters * 3.28084;
    if (feet >= 5280) {
      return '${(feet / 5280).toStringAsFixed(feet >= 52800 ? 0 : 1)} mi';
    }
    return '${feet.round()} ft';
  }

  String formatDuration(double seconds) {
    final m = (seconds / 60).round();
    if (m < 60) return '$m ${S.of('min')}';
    final h = m ~/ 60;
    final mm = m % 60;
    return '$h ${S.of('h')} $mm ${S.of('min')}';
  }
}

/// The moment of a public transport trip as the screen needs it.
class RideView {
  const RideView({
    required this.index,
    required this.phase,
    required this.departs,
    required this.eta,
    required this.stopsLeft,
    required this.legProgress,
    required this.guided,
    this.lateMin = 0,
  });

  /// The current leg.
  final int index;
  final RidePhase phase;
  final DateTime departs, eta;
  final int stopsLeft;
  final double legProgress;

  /// Delay of the vehicle to wait for.
  final int lateMin;

  /// Walking with turn-by-turn directions.
  final bool guided;
}

/// The next maneuver as the screen needs it.
class NavView {
  const NavView({
    this.key = 'continue|straight',
    this.road = '',
    this.exit = '',
    this.distance = 0,
    this.lanes = const [],
    this.then,
    this.offRoute = false,
    this.offline = false,
    this.photo,
  });
  final String key, road, exit;

  /// The way into the next turn, seen from the street.
  final String? photo;
  final double distance;
  final List<Lane> lanes;

  /// Key of a maneuver that follows right after.
  final String? then;
  final bool offRoute;

  /// Off the route with no way to ask for a new one.
  final bool offline;
}

/// v5.5: one route variant (geometry + totals only — steps are refetched
/// when guidance actually starts).
class RouteAlt {
  const RouteAlt({
    required this.meters,
    required this.seconds,
    required this.line,
    this.kind = RouteKind.fast,
    this.tollM = 0,
    this.hasToll = false,
    this.hasHighway = false,
    this.hasFerry = false,
  });
  final double meters, seconds;
  final List<List<double>> line;

  RouteAlt lasting(double seconds) => RouteAlt(
        meters: meters,
        seconds: seconds,
        line: line,
        kind: kind,
        tollM: tollM,
        hasToll: hasToll,
        hasHighway: hasHighway,
        hasFerry: hasFerry,
      );

  final RouteKind kind;

  /// Metres on toll roads.
  final double tollM;

  /// Badges (from the Valhalla summary; OSRM leaves them false).
  final bool hasToll, hasHighway, hasFerry;
}
